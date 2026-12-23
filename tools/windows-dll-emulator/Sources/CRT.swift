import Foundation

extension VM {
    static let floatingFunctions: Set<String> = ["strtod", "frexp", "ldexp", "floor", "ceil", "pow", "fmod"]
    static let runtimeLibraries: Set<String> = Set([
        "conio", "convert", "environment", "filesystem", "heap", "locale", "math", "runtime", "stdio", "string", "time"
    ].map { "api-ms-win-crt-" + $0 + "-l1-1-0.dll" }).union(["msvcrt.dll", "vcruntime140.dll"])

    /// MSVC C locale flags for a single unsigned char.
    private func characterType(_ c: Word) -> Word {
        switch c {
        case 9 ... 13: 0x28
        case 0 ... 31, 127: 0x20
        case 32: 0x48
        case 48 ... 57: 0x84
        case 65 ... 70: 0x181
        case 71 ... 90: 0x101
        case 97 ... 102: 0x182
        case 103 ... 122: 0x102
        case 33 ... 126: 0x10
        default: 0
        }
    }

    /// UCRT passes a 64-bit options field, then the destination, length,
    /// format, locale and a guest va_list. Never forward a guest format to libc.
    private func formatBuffer(_ a: [Word]) throws -> Word {
        let input = try stringBytes(a[4], limit: 1024)
        var remaining = input[...]
        var pointer = a[6]
        var output = Data()
        let formats = ["%lld", "%llu", "%I64d", "%I64u", "%d", "%i", "%p", "%s", "%lu", "%u", "%lX", "%X", "%.14g", "%%"]
        while let marker = remaining.firstIndex(of: 37) {
            output += remaining[..<marker]
            remaining = remaining[marker...]
            guard let format = formats.first(where: { remaining.starts(with: $0.utf8) }) else {
                throw HostError("unsupported Windows CRT format")
            }
            remaining = remaining.dropFirst(format.utf8.count)
            if format == "%%" {
                output.append(37); continue
            }
            let width: Word = ["%lld", "%llu", "%I64d", "%I64u", "%.14g"].contains(format) ? 8 : 4
            let value = try number(pointer, width)
            pointer += width
            switch format {
            case "%lld", "%I64d": output += String(Int64(bitPattern: value)).utf8
            case "%d", "%i": output += String(Int32(bitPattern: UInt32(value))).utf8
            case "%p": output += String(format: "%08X", UInt32(value)).utf8
            case "%s": output += try stringBytes(value)
            case "%X", "%lX": output += String(value, radix: 16, uppercase: true).utf8
            case "%.14g": output += String(format: "%.14g", Double(bitPattern: value)).utf8
            default: output += String(value).utf8
            }
            guard output.count <= maxFrame else { throw HostError("CRT format exceeds limit") }
        }
        output += remaining
        return try storeFormatted(output, a)
    }

    private func storeFormatted(_ data: Data, _ a: [Word]) throws -> Word {
        let standard = a[0] & 2 != 0
        if a[3] > 0, a[2] != 0 {
            let room = Int(a[3])
            if room > data.count {
                try write(a[2], data + Data([0]))
            } else if standard {
                try write(a[2], data.prefix(room - 1) + Data([0]))
            } else {
                try write(a[2], data.prefix(room))
                return room == data.count ? Word(room) : .max
            }
        }
        return Word(data.count)
    }

    /// PE32 cdecl calls use guest addresses and the same limits as Win32 imports.
    func runtimeCall(_ library: String, _ name: String, _ arguments: (Int) throws -> [Word]) throws -> Word {
        switch name {
        case "_initialize_narrow_environment", "_configure_narrow_argv", "_cexit", "__std_type_info_destroy_list",
             "_initialize_onexit_table", "_execute_onexit_table", "_register_onexit_function", "_crt_atexit", "__uncaught_exception": return 0
        case "__stdio_common_vsprintf_s", "__stdio_common_vsprintf": return try formatBuffer(arguments(7))
        case "_get_stream_buffer_pointers":
            // Unbuffered standard streams. MSVC asks for addresses of the three FILE fields.
            let a = try arguments(4)
            guard (0x23000 ... 0x23002).contains(a[0]) else { return 22 }
            if streamBuffers == 0 {
                streamBuffers = try copy(Data(count: 36))
            }
            let fields = streamBuffers + (a[0] - 0x23000) * 12
            for i in 1 ... 3 where a[i] != 0 {
                try put32(a[i], fields + Word(i - 1) * 4)
            }
            return 0
        case "__acrt_iob_func":
            let stream = try arguments(1)[0]
            return stream <= 2 ? 0x23000 + stream : 0
        case "_errno":
            if crtErrno == 0 {
                crtErrno = try allocate(4)
            }
            return crtErrno
        case "strerror":
            if crtErrorMessage == 0 {
                crtErrorMessage = try copy(Data("File unavailable\0".utf8))
            }
            return crtErrorMessage
        case "_setjmp3", "longjmp":
            let a = try arguments(name == "longjmp" ? 2 : 1)
            if name == "_setjmp3" {
                var state = [UInt32](repeating: 0, count: 6)
                try check(cpu_save_jump(cpu, &state))
                try write(a[0], state.withUnsafeBytes { Data($0) })
                return 0
            }
            let saved = try read(a[0], 24)
            var state = [UInt32](repeating: 0, count: 6)
            _ = state.withUnsafeMutableBytes { saved.copyBytes(to: $0) }
            try check(cpu_restore_jump(cpu, &state))
            return a[1] == 0 ? 1 : a[1]
        case "___lc_codepage_func": return 0
        case "___lc_locale_name_func":
            if crtLocaleNames == 0 {
                crtLocaleNames = try allocate(24)
            }
            return crtLocaleNames
        case "localeconv":
            if crtLocaleInfo == 0 {
                let dot = try copy(Data([46, 0]))
                crtLocaleInfo = try copy(bytes(dot, 4) + Data(count: 60))
            }
            return crtLocaleInfo
        case "__pctype_func":
            if crtTypes == 0 {
                var table = Data(count: 256)
                for c in 0 ... Word(255) {
                    table += bytes(characterType(c), 2)
                }
                crtTypes = try copy(table) + 256
            }
            return crtTypes
        case "tolower", "toupper", "isupper", "islower", "isgraph", "ispunct", "isalpha", "iscntrl", "isxdigit", "isspace", "isalnum":
            let c = try arguments(1)[0]
            if name == "tolower" {
                return (65 ... 90).contains(c) ? c + 32 : c
            }
            if name == "toupper" {
                return (97 ... 122).contains(c) ? c - 32 : c
            }
            let masks: [String: Word] = ["isupper": 1, "islower": 2, "isgraph": 0x17, "ispunct": 16, "isalpha": 3, "iscntrl": 32, "isxdigit": 128, "isspace": 8, "isalnum": 7]
            return characterType(c) & (masks[name] ?? 0)
        case "frexp", "ldexp":
            let a = try arguments(3)
            let value = Double(bitPattern: a[0] | a[1] << 32)
            var exponent: Int32 = 0
            let result = name == "frexp" ? frexp(value, &exponent) : scalbn(value, Int32(truncatingIfNeeded: a[2]))
            if name == "frexp" {
                try put32(a[2], Word(UInt32(bitPattern: exponent)))
            }
            try write(floatingResult, bytes(result.bitPattern, 8))
            return 0
        // No signal handlers or worker threads on the host.
        case "signal": return .max
        case "_beginthreadex": return try workers.create(arguments(6), in: self)
        case "strtod":
            let a = try arguments(2)
            let input = try stringBytes(a[0]) + Data([0])
            let (value, count) = input.withUnsafeBytes { buffer in
                let start = buffer.bindMemory(to: CChar.self).baseAddress!
                var end: UnsafeMutablePointer<CChar>?
                let number = strtod(start, &end)
                return (number, end.map { start.distance(to: $0) } ?? 0)
            }
            if a[1] != 0 {
                try put32(a[1], a[0] + Word(count))
            }
            try write(floatingResult, bytes(value.bitPattern, 8))
            return 0
        case "floor", "ceil", "pow", "fmod":
            let a = try arguments(name == "floor" || name == "ceil" ? 2 : 4)
            let left = Double(bitPattern: a[0] | a[1] << 32)
            let right = a.count == 4 ? Double(bitPattern: a[2] | a[3] << 32) : 0
            let value = switch name {
            case "floor": floor(left)
            case "ceil": ceil(left)
            case "pow": pow(left, right)
            default: fmod(left, right)
            }
            try write(floatingResult, bytes(value.bitPattern, 8))
            return 0
        case "isblank":
            let c = try arguments(1)[0]
            return c == 9 || c == 32 ? 1 : 0
        case "_strdup", "_wcsdup":
            let unit: Word = name == "_wcsdup" ? 2 : 1
            return try copy(stringBytes(arguments(1)[0], unit: unit) + Data(count: Int(unit)))
        case "getenv": return 0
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
        case "strcpy":
            let a = try arguments(2)
            try write(a[0], stringBytes(a[1]) + Data([0]))
            return a[0]
        case "strstr", "strspn", "strcspn", "strpbrk":
            let a = try arguments(2)
            let first = try stringBytes(a[0]), second = try stringBytes(a[1])
            if name == "strstr" {
                if second.isEmpty {
                    return a[0]
                }
                return first.range(of: second).map { a[0] + Word($0.lowerBound) } ?? 0
            }
            let chars = Set(second)
            if name == "strcspn" {
                return Word(first.prefix { !chars.contains($0) }.count)
            }
            if name == "strspn" {
                return Word(first.prefix(while: chars.contains).count)
            }
            return first.firstIndex(where: chars.contains).map { a[0] + Word($0) } ?? 0
        case "strncmp":
            let a = try arguments(3)
            guard a[2] <= maxFrame else { throw HostError("invalid CRT comparison length") }
            for i in 0 ..< a[2] {
                let x = try number(a[0] + i, 1), y = try number(a[1] + i, 1)
                if x != y {
                    return x < y ? .max : 1
                }
                if x == 0 {
                    break
                }
            }
            return 0
        case "strcmp", "strcoll":
            let a = try arguments(2)
            let first = try stringBytes(a[0]), second = try stringBytes(a[1])
            return first == second ? 0 : first.lexicographicallyPrecedes(second) ? .max : 1
        case "_lock", "_unlock", "_lock_locales", "_unlock_locales", "_lock_file", "_unlock_file": return 0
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
        case "strchr", "strrchr":
            let a = try arguments(2)
            let data = try stringBytes(a[0]) + Data([0])
            let c = UInt8(truncatingIfNeeded: a[1])
            guard let i = name == "strchr" ? data.firstIndex(of: c) : data.lastIndex(of: c) else { return 0 }
            return a[0] + Word(i)
        case "_localtime64", "_gmtime64":
            let seconds = try number(arguments(1)[0], 8)
            guard seconds <= 32_535_215_999 else { return 0 }
            var time = time_t(seconds), timeParts = tm()
            guard (name == "_localtime64" ? localtime_r(&time, &timeParts) : gmtime_r(&time, &timeParts)) != nil else { return 0 }
            let fields = [timeParts.tm_sec, timeParts.tm_min, timeParts.tm_hour, timeParts.tm_mday, timeParts.tm_mon, timeParts.tm_year, timeParts.tm_wday, timeParts.tm_yday, timeParts.tm_isdst]
            if crtTime == 0 {
                crtTime = try copy(Data(count: 36))
            }
            try write(crtTime, Data(fields.flatMap { bytes(Word(UInt32(bitPattern: $0)), 4) }))
            return crtTime
        case "_time64":
            let result = Word(Date().timeIntervalSince1970)
            let dest = try arguments(1)[0]
            if dest != 0 {
                try write(dest, bytes(result, 8))
            }
            try check(cpu_high_result(cpu, UInt32(result >> 32)))
            return result
        case "clock": return (DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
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
            if readOnly, let key = try VirtualFiles.path(string(a[0], wide: wide)), extensions.contains(key) {
                // Lua tests package.cpath entries with fopen before LoadLibraryEx.
                // The probe is readable but never exposes executable bytes.
                guard let handle = (Word(100) ..< 228).first(where: { files.handles[$0] == nil }) else { return 0 }
                files.handles[handle] = .init(.init(bundled: true), append: false, writable: false)
                return handle
            }
            let access: Word = readOnly ? 0x8000_0000 : append ? 4 : 0x4000_0000
            let handle = try fileAPI(wide ? .CreateFileW : .CreateFileA, [a[0], access, 0, 0, readOnly ? 3 : append ? 4 : 2, 0, 0])
            if handle == .max, readOnly, unavailableExtension == nil,
               let key = try VirtualFiles.path(string(a[0], wide: wide)),
               key != "lua54.dll", files.excludedDLLs.contains(key)
            {
                unavailableExtension = String(key.prefix(180))
            }
            return handle == .max ? 0 : handle
        case "fread", "fwrite":
            let a = try arguments(4)
            guard a[1] > 0, a[2] > 0 else { return 0 }
            if name == "fwrite", a[3] == 0x23001 || a[3] == 0x23002 {
                return a[2]
            }
            guard let count = try transfer(a[3], a[0], a[1] * a[2], writeFile: name == "fwrite") else {
                files.handles[a[3]]?.streamError = true
                return 0
            }
            if name == "fread", count < a[1] * a[2] {
                files.handles[a[3]]?.streamEOF = true
            }
            return count / a[1]
        case "fputc":
            let a = try arguments(2)
            if a[1] == 0x23001 || a[1] == 0x23002 {
                return a[0] & 255
            }
            let buffer = try copy(bytes(a[0], 1))
            defer { release(buffer) }
            return try transfer(a[1], buffer, 1, writeFile: true) == 1 ? a[0] & 255 : .max
        case "fgetc", "getc":
            guard let h = try files.handles[arguments(1)[0]] else { return .max }
            guard h.position < h.file.data.count else { h.streamEOF = true; return .max }
            defer { h.position += 1 }
            return Word(h.file.data[h.position])
        case "ungetc":
            let a = try arguments(2)
            guard let h = files.handles[a[1]], h.position > 0, h.position <= h.file.data.count, a[0] == h.file.data[h.position - 1] else { return .max }
            h.streamEOF = false
            h.position -= 1
            return a[0]
        case "clearerr":
            let h = try files.handles[arguments(1)[0]]
            h?.streamError = false
            h?.streamEOF = false
            return 0
        case "feof": return try files.handles[arguments(1)[0]]?.streamEOF == true ? 1 : 0
        case "fclose": return try fileAPI(.CloseHandle, arguments(1)) == 1 ? 0 : .max
        case "ferror": return try files.handles[arguments(1)[0]]?.streamError == false ? 0 : 1
        case "fflush":
            let stream = try arguments(1)[0]
            return stream == 0 || stream == 0x23001 || stream == 0x23002 || files.handles[stream] != nil ? 0 : .max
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
            throw HostError("unsupported Windows API: " + library + "!" + String(label))
        }
    }
}
