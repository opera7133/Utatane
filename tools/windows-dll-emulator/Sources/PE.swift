import Foundation

typealias Word = UInt64
let maxFrame: Word = 1 << 20
let maxImage: Word = 64 << 20
let page: Word = 4096

struct HostError: Error, CustomStringConvertible {
    let description: String
    init(_ text: String) {
        description = text
    }
}

func aligned(_ size: Word) -> Word {
    (size + page - 1) & ~(page - 1)
}

func bytes(_ value: Word, _ count: Word) -> Data {
    withUnsafeBytes(of: value.littleEndian) { Data($0.prefix(Int(count))) }
}

extension Data {
    func checked(_ offset: Word, _ size: Word) throws -> Range<Int> {
        guard offset <= count, size <= Word(count) - offset else { throw HostError("PE range outside image") }
        return Int(offset) ..< Int(offset + size)
    }

    func number(_ offset: Word, _ size: Word = 4) throws -> Word {
        let range = try checked(offset, size)
        var value: Word = 0
        Swift.withUnsafeMutableBytes(of: &value) { _ = copyBytes(to: $0, from: range) }
        return Word(littleEndian: value)
    }

    func symbol(_ offset: Word) throws -> String {
        let start = try checked(offset, 1).lowerBound
        let chunk = self[start ..< Swift.min(start + 256, count)]
        guard let end = chunk.firstIndex(of: 0), end > start,
              let name = String(data: chunk[..<end], encoding: .ascii) else { throw HostError("invalid PE name") }
        return name
    }
}

/// PE32 / PE32+. Directory and section offsets follow the Microsoft PE/COFF specification.
/// All parsing, relocation and import binding happens in a bounded, non-executable buffer.
struct PEImage {
    let wide: Bool
    let base: Word
    let entry: Word
    var word: Word {
        wide ? 8 : 4
    }

    private(set) var image: Data
    private(set) var sections: [(Range<Word>, UInt32)] = []
    private var directories: [Int: Range<Word>] = [:]
    private(set) var exports: [String: Word] = [:]
    private(set) var callbacks: [Word] = []
    private(set) var template: Data?

    init(_ file: Data, dependency: Bool = false, extensionSlot: Word? = nil) throws {
        guard try file.number(0, 2) == 0x5A4D else { throw HostError("missing DOS signature") }
        let pe = try file.number(60)
        guard try file.number(pe) == 0x4550, try file.number(pe + 22, 2) & 0x2000 != 0 else {
            throw HostError("expected a PE DLL")
        }
        let opt = pe + 24
        let machine = try file.number(pe + 4, 2)
        let magic = try file.number(opt, 2)
        wide = machine == 0x8664 && magic == 0x20B
        guard wide || (machine == 0x14C && magic == 0x10B) else { throw HostError("expected x86 or x64 DLL") }
        let size = try file.number(opt + 56)
        let headers = try file.number(opt + 60)
        let table = try opt + file.number(pe + 20, 2)
        let count = try file.number(pe + 6, 2)
        let dir = opt + (wide ? 112 : 96)
        let entries = try file.number(dir - 4)
        guard size > 0, size <= (extensionSlot == nil ? maxImage : 4 << 20), headers <= size, entries <= 16, dir + entries * 8 <= table,
              count > 0, count <= 96, table + count * 40 <= headers else { throw HostError("invalid PE headers or image size") }
        let head = try file.checked(0, headers)
        image = Data(count: Int(size))
        image.replaceSubrange(head, with: file[head])
        for i in [0, 1, 5, 9, 13, 14] where i < entries {
            let start = try file.number(dir + Word(i) * 8)
            let length = try file.number(dir + Word(i) * 8 + 4)
            if start == 0 {
                continue
            }
            guard i < 13 else { throw HostError("unsupported delayed imports or CLR") }
            guard length > 0, start + length <= size else { throw HostError("invalid PE directory") }
            directories[i] = start ..< start + length
        }
        let preferred = try file.number(opt + (wide ? 24 : 28), wide ? 8 : 4)
        if directories[5] != nil {
            if let slot = extensionSlot {
                guard slot < 16 else { throw HostError("too many extensions") }
                base = 0x3000_0000 + slot * 0x400000
            } else {
                base = dependency ? 0x5000_0000 : 0x6000_0000
            }
        } else if extensionSlot == nil, (0x1000_0000 ... 0x7000_0000).contains(preferred), preferred % page == 0 {
            base = preferred
        } else {
            throw HostError("PE image cannot be relocated")
        }
        entry = try file.number(opt + 16)
        for index in 0 ..< count {
            let s = table + 40 * index
            guard try file.number(s, 3) != 0x585055 else { throw HostError("unsupported packed PE image: UPX") }
            let raw = try file.number(s + 16)
            let offset = try file.number(s + 20)
            let rva = try file.number(s + 12)
            let length = try aligned(max(raw, file.number(s + 8)))
            if length == 0 {
                continue
            }
            let access = try file.number(s + 36)
            let exec = access & 0x2000_0000 != 0
            let writable = access & 0x8000_0000 != 0
            let range = rva ..< rva + length
            guard !(exec && writable), rva % page == 0, rva >= aligned(headers), rva + length <= aligned(size),
                  !sections.contains(where: { $0.0.overlaps(range) })
            else {
                throw HostError("unsupported PE section layout or permissions")
            }
            sections.append((range, exec ? 5 : writable ? 3 : 1))
            if raw > 0 {
                let dest = try image.checked(rva, raw)
                try image.replaceSubrange(dest, with: file[file.checked(offset, raw)])
            }
        }
        if entry != 0 {
            try checkCode(entry)
        }
        if let reloc = directories[5] {
            try relocate(reloc, base &- preferred)
        }
        try readExports(dependency: dependency)
        if let tls = directories[9] {
            try readTLS(tls, indexValue: extensionSlot.map { $0 + 1 } ?? 0)
        }
    }

    private func checkCode(_ rva: Word) throws {
        guard sections.contains(where: { $0.1 == 5 && $0.0.contains(rva) }) else { throw HostError("invalid PE code address") }
    }

    private mutating func relocate(_ range: Range<Word>, _ delta: Word) throws {
        var block = range.lowerBound
        while block < range.upperBound {
            let start = try image.number(block)
            let length = try image.number(block + 4)
            guard length >= 8, length % 2 == 0, block + length <= range.upperBound else { throw HostError("invalid PE relocation block") }
            var pos = block + 8
            while pos < block + length {
                let item = try image.number(pos, 2)
                pos += 2
                let type = item >> 12
                if type == 0 {
                    continue
                }
                guard type == (wide ? 10 : 3) else { throw HostError("unsupported PE relocation") }
                let target = start + (item & 4095)
                let value = try image.number(target, word) &+ delta
                let dest = try image.checked(target, word)
                image.replaceSubrange(dest, with: bytes(value, word))
            }
            block += length
        }
    }

    private mutating func readExports(dependency: Bool) throws {
        guard let range = directories[0], range.count >= 40 else { throw HostError("missing DLL exports") }
        let table = range.lowerBound
        let functions = try image.number(table + 20)
        let count = try image.number(table + 24)
        let addresses = try image.number(table + 28)
        let names = try image.number(table + 32)
        let ordinals = try image.number(table + 36)
        guard count <= 65536 else { throw HostError("too many PE exports") }
        for i in 0 ..< count {
            let name = try image.symbol(image.number(names + i * 4))
            if !dependency, !["request", "load", "loadu", "unload"].contains(name) {
                continue
            }
            let ordinal = try image.number(ordinals + i * 2, 2)
            guard ordinal < functions else { throw HostError("invalid PE export index") }
            let rva = try image.number(addresses + ordinal * 4)
            if range.contains(rva) {
                continue
            }
            try checkCode(rva)
            exports[name] = base + rva
        }
        guard dependency || exports["request"] != nil else { throw HostError("missing DLL request export") }
    }

    mutating func bind(_ thunk: (String, String) throws -> Word) throws {
        guard let range = directories[1] else { return }
        var descriptor = range.lowerBound
        var slots = 0
        while descriptor + 20 <= range.upperBound {
            let original = try image.number(descriptor)
            let name = try image.number(descriptor + 12)
            let iat = try image.number(descriptor + 16)
            if original == 0, name == 0, iat == 0 {
                return
            }
            guard name != 0, iat != 0 else { throw HostError("invalid import descriptor") }
            let library = try image.symbol(name).lowercased()
            var offset: Word = 0
            while true {
                let item = try image.number((original == 0 ? iat : original) + offset, word)
                if item == 0 {
                    break
                }
                slots += 1
                guard slots <= 8192 else { throw HostError("too many PE imports") }
                let ordinalFlag: Word = 1 << (wide ? 63 : 31)
                let symbol: String
                if item & ordinalFlag != 0 {
                    guard item & ~(ordinalFlag | 0xFFFF) == 0 else { throw HostError("invalid PE import ordinal") }
                    // Keep unresolved imports distinct from callable named APIs.
                    symbol = "#\(item & 0xFFFF)"
                } else {
                    guard item < image.count else { throw HostError("invalid PE import name") }
                    symbol = try image.symbol(item + 2)
                }
                let target = try image.checked(iat + offset, word)
                let binding = try thunk(library, symbol)
                image.replaceSubrange(target, with: bytes(binding, word))
                offset += word
            }
            descriptor += 20
        }
        throw HostError("unterminated PE imports")
    }

    private mutating func readTLS(_ range: Range<Word>, indexValue: Word) throws {
        let t = range.lowerBound
        guard range.count >= word * 4 + 8 else { throw HostError("invalid PE TLS directory") }
        let start = try image.number(t, word)
        let end = try image.number(t + word, word)
        let index = try image.number(t + 2 * word, word)
        let list = try image.number(t + 3 * word, word)
        let zero = try image.number(t + 4 * word)
        guard end >= start, end - start <= maxFrame, end - start + zero <= maxFrame,
              index >= base, start == end || start >= base else { throw HostError("invalid PE TLS template") }
        var block = Data()
        if start != end {
            block = try image.subdata(in: image.checked(start - base, end - start))
        }
        block.append(Data(count: Int(zero)))
        template = block.isEmpty ? Data([0]) : block
        let slot = try image.checked(index - base, 4)
        image.replaceSubrange(slot, with: bytes(indexValue, 4))
        if list == 0 {
            return
        }
        guard list >= base, list - base < image.count else { throw HostError("invalid TLS callback list") }
        for i in 0 ..< 64 {
            let address = try image.number(list - base + Word(i) * word, word)
            if address == 0 {
                return
            }
            guard address >= base else { throw HostError("invalid TLS callback") }
            try checkCode(address - base)
            callbacks.append(address)
        }
        throw HostError("too many PE TLS callbacks")
    }
}
