import Foundation

extension VM {
    /// PE32 cdecl calls use guest addresses and the same limits as Win32 imports.
    func runtimeCall(_ name: String, _ arguments: (Int) throws -> [Word]) throws -> Word {
        switch name {
        case "malloc": return try allocate(arguments(1)[0])
        case "calloc":
            let a = try arguments(2)
            return try allocate(a[0] * a[1])
        case "realloc":
            let a = try arguments(2)
            if a[0] == 0 {
                return try allocate(a[1])
            }
            if a[1] == 0 {
                release(a[0]); return 0
            }
            return try invoke(.HeapReAlloc, [1, 0, a[0], a[1]])
        case "free": return try release(arguments(1)[0])
        case "memcpy", "memmove", "memset", "memcmp":
            let a = try arguments(3)
            guard a[2] <= maxImage else { throw HostError("invalid CRT memory length") }
            if name == "memset" {
                try write(a[0], Data(repeating: UInt8(truncatingIfNeeded: a[1]), count: Int(a[2])))
            } else {
                let data = try read(a[1], a[2])
                if name == "memcmp" {
                    let first = try read(a[0], a[2])
                    return first == data ? 0 : first.lexicographicallyPrecedes(data) ? .max : 1
                }
                try write(a[0], data)
            }
            return a[0]
        case "strlen", "wcslen":
            let unit: Word = name == "strlen" ? 1 : 2
            return try Word(stringBytes(arguments(1)[0], unit: unit).count) / unit
        case "strcmp":
            let a = try arguments(2)
            let first = try stringBytes(a[0]), second = try stringBytes(a[1])
            return first == second ? 0 : first.lexicographicallyPrecedes(second) ? .max : 1
        case "_lock", "_unlock": return 0
        case "setlocale":
            let input = try arguments(2)[1]
            if input != 0, try stringBytes(input) != Data("C".utf8) {
                return 0
            }
            if cLocale == 0 {
                cLocale = try copy(Data([67, 0]))
            }
            return cLocale
        case "___mb_cur_max_func": return 1
        case "memchr":
            let a = try arguments(3)
            guard let i = try read(a[0], a[2]).firstIndex(of: UInt8(truncatingIfNeeded: a[1])) else { return 0 }
            return a[0] + Word(i)
        case "strchr":
            let a = try arguments(2)
            guard let i = try (stringBytes(a[0]) + Data([0])).firstIndex(of: UInt8(truncatingIfNeeded: a[1])) else { return 0 }
            return a[0] + Word(i)
        case "time":
            let result = Word(Date().timeIntervalSince1970)
            let dest = try arguments(1)[0]
            if dest != 0 {
                try put32(dest, result)
            }
            return result
        case "fopen", "_wfopen":
            let a = try arguments(2)
            let wide = name == "_wfopen"
            let mode = try string(a[1], wide: wide)
            guard ["rb", "r", "wb", "w", "ab", "a"].contains(mode) else { return 0 }
            let readOnly = mode.first == "r", append = mode.first == "a"
            let access: Word = readOnly ? 0x8000_0000 : append ? 4 : 0x4000_0000
            let handle = try fileAPI(wide ? .CreateFileW : .CreateFileA, [a[0], access, 0, 0, readOnly ? 3 : append ? 4 : 2, 0, 0])
            return handle == .max ? 0 : handle
        case "fread", "fwrite":
            let a = try arguments(4)
            guard a[1] > 0, a[2] > 0 else { return 0 }
            guard let count = try transfer(a[3], a[0], a[1] * a[2], writeFile: name == "fwrite") else {
                files.handles[a[3]]?.streamError = true
                return 0
            }
            return count / a[1]
        case "fclose": return try fileAPI(.CloseHandle, arguments(1)) == 1 ? 0 : .max
        case "ferror": return try files.handles[arguments(1)[0]]?.streamError == false ? 0 : 1
        case "fflush":
            let stream = try arguments(1)[0]
            return stream == 0 || files.handles[stream] != nil ? 0 : .max
        case "wcstol", "wcstoul", "strtoul", "atoi":
            let a = try arguments(name == "atoi" ? 1 : 3)
            let unit: Word = name.hasPrefix("w") ? 2 : 1
            let data = try stringBytes(a[0], unit: unit)
            let radix = name == "atoi" ? 10 : Int(a[2])
            guard radix == 0 || (2 ... 36).contains(radix) else { return 0 }
            // Windows long is 32-bit. Only ASCII digits participate in the C locale.
            let text: [CChar] = stride(from: 0, to: data.count, by: Int(unit)).map { i in
                data[i] < 128 && (unit == 1 || data[i + 1] == 0) ? CChar(data[i]) : 0
            } + [0]
            let (value, consumed) = text.withUnsafeBufferPointer { buffer in
                var end: UnsafeMutablePointer<CChar>?
                let value = strtoll(buffer.baseAddress!, &end, Int32(radix))
                return (value, end.map { buffer.baseAddress!.distance(to: $0) } ?? 0)
            }
            if name != "atoi", a[1] != 0 {
                try put32(a[1], a[0] + Word(consumed) * unit)
            }
            if name.hasSuffix("ul") {
                return value < -Int64(UInt32.max) || value > UInt32.max ? 0xFFFF_FFFF : Word(UInt32(truncatingIfNeeded: value))
            }
            return Word(UInt32(bitPattern: Int32(clamping: value)))
        default:
            let label = name.prefix(96).map { $0.isLetter || $0.isNumber || "_.@?#-".contains($0) ? $0 : "?" }
            throw HostError("unsupported Windows API: msvcrt.dll!" + String(label))
        }
    }
}
