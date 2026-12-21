import Foundation

let moduleName = directory + "module.dll"
let kernel = "kernel32.dll"
let libraries: [String: Set<WinAPI>] = [
    kernel: Set(WinAPI.allCases).subtracting([
        .FindWindowA, .ProcessPrng, .BCryptGenRandom, .SystemFunction036, .NtReadFile, .NtWriteFile, .RtlNtStatusToDosError
    ]),
    // Static Winsock imports may be unused. Dispatch still rejects every call.
    "ws2_32.dll": [], "user32.dll": [.FindWindowA], "bcryptprimitives.dll": [.ProcessPrng],
    "bcrypt.dll": [.BCryptGenRandom], "advapi32.dll": [.SystemFunction036],
    "api-ms-win-core-synch-l1-2-0.dll": [.WakeByAddressSingle, .WakeByAddressAll],
    "ntdll.dll": [.NtReadFile, .NtWriteFile, .RtlNtStatusToDosError]
]

func check(_ status: Int32) throws {
    if status == -1 {
        throw HostError("guest execution limit exceeded")
    }
    guard status == 0 else { throw HostError("guest execution failed: " + String(cString: cpu_error(status))) }
}

final class VM {
    let wide: Bool
    let base: Word
    let size: Word
    let entry: Word
    let exports: [String: Word]
    let callbacks: [Word]
    var word: Word {
        wide ? 8 : 4
    }

    private var cpu: OpaquePointer?
    private var failure: Error?
    private var deadline: Word = 0
    private var pages: [UInt32]
    private var free = [Word(0x1000000) ..< Word(0x5000000)]
    private(set) var memory: [Word: Word] = [:]
    private var imports: [Word: (String, WinAPI?)] = [:]
    private var thunks: [String: Word] = [:]
    private var localeStub: Range<Word> = 0 ..< 0
    private var locale: Word = 0
    var command: Word = 0
    var commandW: Word = 0
    var tls: [Word: Word] = [:]
    var lastError: Word = 0
    var exceptionFilter: Word = 0
    let started = DispatchTime.now().uptimeNanoseconds
    var files = VirtualFiles()
    let modules = Dictionary(uniqueKeysWithValues: libraries.filter { !$0.value.isEmpty }.keys.sorted().enumerated().map { ($1, Word(0x10001 + $0)) })

    init(_ data: Data) throws {
        var pe = try PEImage(data)
        base = pe.base
        wide = pe.wide
        entry = pe.entry
        size = aligned(Word(pe.image.count))
        exports = pe.exports
        callbacks = pe.callbacks
        pages = Array(repeating: 1, count: Int(size / page))
        #if arch(arm64)
            // Unicorn's AArch64 fallback reads CTR_EL0, unavailable to macOS user processes.
            var lineSize = 0
            var length = MemoryLayout<Int>.size
            guard sysctlbyname("hw.cachelinesize", &lineSize, &length, nil, 0) == 0, lineSize > 0 else {
                throw HostError("CPU cache information unavailable for Windows DLL emulation")
            }
        #endif
        try check(cpu_open(&cpu, wide, Unmanaged.passUnretained(self).toOpaque()) { context, address in
            guard let context else { return }
            let vm = Unmanaged<VM>.fromOpaque(context).takeUnretainedValue()
            do { try vm.dispatch(address) }
            catch {
                vm.failure = error
                guest_stop(vm.cpu)
            }
        })
        try check(cpu_map(cpu, 0x1000000, Int(maxImage), 3))
        locale = try copy(Data("00000411\0".utf8))
        try pe.bind(thunk)
        try check(cpu_map(cpu, base, Int(size), 1))
        try write(base, pe.image)
        for (range, access) in pe.sections {
            try protect(range, access)
        }
        if let template = pe.template {
            let vector = try copy(bytes(copy(template), word))
            try write(Word(CPU_TEB) + (wide ? 0x58 : 0x2C), bytes(vector, word))
        }
        command = try copy(Data((moduleName + "\0").utf8))
        commandW = try copy(utf16(moduleName + "\0"))
    }

    deinit { cpu_close(cpu) }

    private func protect(_ range: Range<Word>, _ access: UInt32) throws {
        try check(cpu_protect(cpu, base + range.lowerBound, range.count, access))
        for i in Int(range.lowerBound / page) ..< Int(range.upperBound / page) {
            pages[i] = access
        }
    }

    func virtualProtect(_ a: [Word]) throws -> Word {
        guard a[0] >= base, a[0] < base + size, a[1] > 0, a[1] <= base + size - a[0],
              a[2] == 2 || a[2] == 4 else { return 0 }
        let start = (a[0] - base) / page
        let end = aligned(a[0] - base + a[1]) / page
        let old = pages[Int(start)]
        guard old != 5, pages[Int(start) ..< Int(end)].allSatisfy({ $0 == old }) else { return 0 }
        try put32(a[3], old == 3 ? 4 : 2)
        try protect(start * page ..< end * page, a[2] == 4 ? 3 : 1)
        return 1
    }

    func read(_ address: Word, _ count: Word) throws -> Data {
        guard count <= maxImage, address <= Word.max - count else { throw HostError("invalid guest read") }
        var data = Data(count: Int(count))
        if count > 0 {
            try check(data.withUnsafeMutableBytes { cpu_read(cpu, address, $0.baseAddress, $0.count) })
        }
        return data
    }

    func write(_ address: Word, _ data: Data) throws {
        guard !data.isEmpty else { return }
        guard address <= Word.max - Word(data.count) else { throw HostError("invalid guest write") }
        let range = address ..< address + Word(data.count)
        // Unicorn's host writes bypass page permissions. Only the loader may initialize code.
        if deadline != 0 {
            guard !range.overlaps(Word(CPU_THUNKS) ..< Word(CPU_RETURN) + page),
                  !range.overlaps(Word(CPU_GDT) ..< Word(CPU_TEB)) else { throw HostError("protected guest write") }
            let part = range.clamped(to: base ..< base + size)
            if !part.isEmpty {
                let first = Int((part.lowerBound - base) / page)
                let end = Int(aligned(part.upperBound - base) / page)
                guard pages[first ..< end].allSatisfy({ $0 == 3 }) else { throw HostError("read-only guest section") }
            }
        }
        try check(data.withUnsafeBytes { cpu_write(cpu, address, $0.baseAddress, $0.count) })
    }

    func number(_ address: Word, _ width: Word = 4) throws -> Word {
        try read(address, width).number(0, width)
    }

    func put32(_ address: Word, _ value: Word) throws {
        try write(address, bytes(value, 4))
    }

    func stringBytes(_ address: Word, unit: Word = 1, limit: Word = maxFrame) throws -> Data {
        guard address <= Word.max - limit else { throw HostError("invalid string address") }
        var result = Data()
        var pos = address
        while pos < address + limit {
            let remaining = min(address + limit - pos, page - pos % page, 256)
            let data = try read(pos, max(unit, remaining - remaining % unit))
            for i in stride(from: 0, to: data.count, by: Int(unit)) where data[i] == 0 && (unit == 1 || data[i + 1] == 0) {
                result.append(data.prefix(i))
                return result
            }
            result.append(data)
            pos += Word(data.count)
        }
        throw HostError("unterminated Windows string")
    }

    func string(_ address: Word, wide: Bool) throws -> String {
        let data = try stringBytes(address, unit: wide ? 2 : 1, limit: wide ? 65536 : 260)
        guard let value = String(data: data, encoding: wide ? .utf16LittleEndian : .ascii) else { throw HostError("invalid guest name") }
        return value
    }

    /// Small CRT objects share pages. Keep the requested size for HeapSize and response validation.
    private func heapSpan(_ count: Word) -> Word {
        (max(1, count) + 15) & ~15
    }

    func allocate(_ count: Word, virtual: Bool = false) throws -> Word {
        guard count <= maxImage, memory.count < 65536 else { return 0 }
        let capacity = virtual ? aligned(max(1, count)) : count
        let length = heapSpan(capacity)
        func startAddress(_ range: Range<Word>) -> Word {
            virtual ? (range.lowerBound + 0xFFFF) & ~0xFFFF : range.lowerBound
        }
        guard let i = free.firstIndex(where: { startAddress($0) + length <= $0.upperBound }) else { return 0 }
        let range = free[i]
        let start = startAddress(range)
        if start + length == range.upperBound {
            free.remove(at: i)
        } else {
            free[i] = start + length ..< range.upperBound
        }
        if start > range.lowerBound {
            free.insert(range.lowerBound ..< start, at: i)
        }
        memory[start] = capacity
        try write(start, Data(count: Int(length)))
        return start
    }

    @discardableResult func release(_ address: Word) -> Word {
        guard let length = memory.removeValue(forKey: address) else { return address }
        var begin = address
        var end = address + heapSpan(length)
        var i = free.firstIndex(where: { $0.lowerBound > address }) ?? free.count
        if i < free.count, free[i].lowerBound == end {
            end = free.remove(at: i).upperBound
        }
        if i > 0, free[i - 1].upperBound == begin {
            i -= 1
            begin = free.remove(at: i).lowerBound
        }
        free.insert(begin ..< end, at: i)
        return 0
    }

    func copy(_ data: Data) throws -> Word {
        let address = try allocate(Word(data.count))
        guard address != 0 else { throw HostError("guest heap exhausted") }
        try write(address, data)
        return address
    }

    func thunk(_ library: String, _ name: String) throws -> Word {
        let key = library + "!" + name
        if let existing = thunks[key] {
            return existing
        }
        let label = key.prefix(192).map { $0.isLetter || $0.isNumber || "_.!@?#-".contains($0) ? $0 : "?" }
        guard let allowed = libraries[library] else { throw HostError("unsupported Windows dependency: " + String(label)) }
        let api = WinAPI(rawValue: name).flatMap { allowed.contains($0) ? $0 : nil }
        let address = Word(CPU_THUNKS) + Word(thunks.count) * 32
        guard address < CPU_RETURN else { throw HostError("too many Windows imports") }
        let code: Data
        if api == .EnumSystemLocalesA {
            // Invoke the guest callback once for ja-JP, then return TRUE.
            if wide {
                code = Data([0x48, 0x89, 0xC8, 0xB9]) + bytes(locale, 4) + Data([0x48, 0x83, 0xEC, 40, 0xFF, 0xD0, 0x48, 0x83, 0xC4, 40, 0xB8, 1, 0, 0, 0, 0xC3])
            } else {
                code = Data([0x8B, 0x44, 0x24, 4, 0x68]) + bytes(locale, 4) + Data([0xFF, 0xD0, 0xB8, 1, 0, 0, 0, 0xC2, 8, 0])
            }
            localeStub = address ..< address + Word(code.count)
        } else {
            imports[address] = (String(label), api)
            code = wide ? Data([0xC3]) : Data([0xC2, UInt8(4 * (api?.slotCount(wide: wide) ?? 0)), 0])
        }
        try check(code.withUnsafeBytes { cpu_write(cpu, address, $0.baseAddress, $0.count) })
        thunks[key] = address
        return address
    }

    private func dispatch(_ address: Word) throws {
        if localeStub.contains(address) {
            return
        }
        guard DispatchTime.now().uptimeNanoseconds < deadline else { throw HostError("Windows API execution timed out") }
        guard let (label, api) = imports[address] else { throw HostError("invalid import entry") }
        guard let api else { throw HostError("unsupported Windows API: " + label) }
        var args = [Word](repeating: 0, count: api.slotCount(wide: wide))
        // LARGE_INTEGER is passed by value in two consecutive x86 stack slots.
        let count = args.count
        try check(cpu_args(cpu, &args, count))
        if !wide, api == .SetFilePointerEx {
            let high = args.remove(at: 2)
            args[1] |= high << 32
        }
        try check(cpu_result(cpu, invoke(api, args)))
    }

    @discardableResult private func call(_ address: Word, _ args: [Word] = []) throws -> Word {
        var result: Word = 0
        deadline = DispatchTime.now().uptimeNanoseconds + Word(CPU_TIMEOUT_US) * 1000
        let status = cpu_call(cpu, address, args, args.count, &result)
        if let failure {
            throw failure
        }
        try check(status)
        return result
    }

    func start() throws {
        for callback in callbacks {
            try call(callback, [base, 1, 0])
        }
        if entry != 0, try call(base + entry, [base, 1, 0]) == 0 {
            throw HostError("DllMain rejected load")
        }
        if let load = exports["loadu"] ?? exports["load"],
           try call(load, [copy(Data((directory + "\0").utf8)), Word(directory.utf8.count)]) == 0
        {
            throw HostError("DLL rejected load")
        }
    }

    func request(_ message: Data) throws -> Data {
        guard let request = exports["request"] else { throw HostError("missing DLL request export") }
        let input = try copy(message + Data([0]))
        let length = try copy(bytes(Word(message.count), 4))
        let result = try call(request, [input, length])
        let count = try number(length)
        release(length)
        if result == 0, count == 0 {
            return Data()
        }
        guard let capacity = memory[result], count <= maxFrame, count <= capacity else { throw HostError("invalid DLL response buffer") }
        defer { release(result) }
        return try read(result, count)
    }

    func close() throws {
        if let unload = exports["unload"] {
            try call(unload)
        }
        if entry != 0 {
            try call(base + entry, [base, 0, 0])
        }
        for callback in callbacks {
            try call(callback, [base, 0, 0])
        }
    }
}
