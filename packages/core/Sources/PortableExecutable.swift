import Foundation

/// Bounded, file-backed PE sections only. No loader or code execution.
public struct PortableExecutable {
    /// Cheap eligibility check for the consent dialog. The helper validates the full image again.
    public static func isRequestDLL(_ data: Data) -> Bool {
        guard let image = PortableExecutable(data), let pe = image.u32(0x3C),
              let flags = image.u16(pe + 22), flags & 0x2000 != 0,
              let machine = image.u16(pe + 4), let magic = image.u16(pe + 24),
              (machine == 0x14C && magic == 0x10B) || (machine == 0x8664 && magic == 0x20B),
              image.directory(13) == nil, image.directory(14) == nil else { return false }
        for index in 0 ..< image.count {
            let offset = image.sections + 40 * index
            if image.bytes[offset ..< offset + 3].elementsEqual("UPX".utf8) {
                return false
            }
        }
        return image.exportNames.contains("request")
    }

    package static func isLua54Extension(_ data: Data) -> Bool {
        guard importsX86Library("lua54.dll", in: data), let image = PortableExecutable(data),
              let pe = image.u32(0x3C), let flags = image.u16(pe + 22), flags & 0x2000 != 0,
              image.directory(13) == nil, image.directory(14) == nil else { return false }
        return image.exportNames.contains { $0.hasPrefix("luaopen_") }
    }

    /// Only static PE32 imports can be paired with an approved x86 runtime.
    package static func importsX86Library(_ library: String, in data: Data) -> Bool {
        guard let image = PortableExecutable(data), let pe = image.u32(0x3C),
              image.u16(pe + 4) == 0x14C, image.u16(pe + 24) == 0x10B,
              let (rva, size) = image.directory(1) else { return false }
        let length = library.utf8.count + 1
        for index in 0 ..< min(size / 20, 1024) {
            guard let descriptor = image.offset(rva + index * 20, length: 20),
                  let name = image.u32(descriptor + 12), name != 0 else { return false }
            if let offset = image.offset(name, length: length),
               image.bytes[offset + length - 1] == 0,
               let value = String(data: image.bytes[offset ..< offset + length - 1], encoding: .ascii),
               value.lowercased() == library.lowercased()
            {
                return true
            }
        }
        return false
    }

    let bytes: Data
    private var sections = 0
    private var count = 0
    private var directories = 0

    init?(_ data: Data) {
        bytes = data.startIndex == 0 ? data : Data(data)
        guard u16(0) == 0x5A4D, let pe = u32(0x3C), u32(pe) == 0x0000_4550,
              let sectionCount = u16(pe + 6), sectionCount > 0, sectionCount <= 96,
              let optionalSize = u16(pe + 20), let magic = u16(pe + 24)
        else { return nil }
        let optional = pe + 24
        let directoryOffset: Int
        switch magic {
        case 0x10B: directoryOffset = 96
        case 0x20B: directoryOffset = 112
        default: return nil
        }
        guard optionalSize >= directoryOffset else { return nil }
        directories = optional + directoryOffset
        sections = optional + optionalSize
        count = sectionCount
        guard sections + count * 40 <= bytes.count else { return nil }
    }

    func u16(_ offset: Int) -> Int? {
        guard offset >= 0, offset <= bytes.count - 2 else { return nil }
        return Int(bytes[offset]) | Int(bytes[offset + 1]) << 8
    }

    func u32(_ offset: Int) -> Int? {
        guard offset >= 0, offset <= bytes.count - 4 else { return nil }
        return Int(bytes[offset]) | Int(bytes[offset + 1]) << 8
            | Int(bytes[offset + 2]) << 16 | Int(bytes[offset + 3]) << 24
    }

    func directory(_ index: Int) -> (Int, Int)? {
        let entry = directories + 8 * index
        guard entry + 8 <= sections, let rva = u32(entry), rva != 0, let size = u32(entry + 4) else { return nil }
        return (rva, size)
    }

    func offset(_ rva: Int, length: Int = 1) -> Int? {
        for index in 0 ..< count {
            let section = sections + index * 40
            guard let base = u32(section + 12), let size = u32(section + 16), let raw = u32(section + 20) else { return nil }
            let delta = rva - base
            if delta >= 0, delta + length <= size, raw + delta + length <= bytes.count {
                return raw + delta
            }
        }
        return nil
    }

    var exportNames: Set<String> {
        guard let (rva, size) = directory(0), size >= 40, let table = offset(rva, length: 40),
              let n = u32(table + 24), (1 ... 4096).contains(n),
              let names = u32(table + 32), let pointers = offset(names, length: n * 4) else { return [] }
        var result = Set<String>()
        for i in 0 ..< n {
            guard let address = u32(pointers + i * 4), let start = offset(address),
                  let end = bytes[start ..< min(start + 128, bytes.count)].firstIndex(of: 0),
                  offset(address, length: end - start + 1) != nil else { return [] }
            let name = String(decoding: bytes[start ..< end], as: UTF8.self).lowercased()
            result.insert(String(name.drop(while: { $0 == "_" }).prefix(while: { $0 != "@" })))
        }
        return result
    }
}
