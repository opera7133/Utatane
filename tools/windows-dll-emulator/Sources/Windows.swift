import Foundation

extension VM {
    func fail(_ code: Word, _ value: Word = 0) -> Word {
        lastError = code
        return value
    }

    func invoke(_ api: WinAPI, _ a: [Word]) throws -> Word {
        switch api {
        case .DuplicateHandle:
            let mask: Word = wide ? .max : 0xFFFF_FFFF
            guard a[0] == mask, a[1] == mask - 1, a[2] == mask,
                  let id = (Word(0x21000) ..< 0x21100).first(where: { !threadHandles.contains($0) }) else { return fail(6) }
            try write(a[3], bytes(id, word))
            threadHandles.insert(id)
            return 1
        case .CloseHandle where threadHandles.remove(a[0]) != nil: return 1
        case .SetThreadPriority: return threadHandles.contains(a[0]) ? 1 : fail(6)
        case .RaiseException:
            guard a[0] == 0x406D_1388 else { throw HostError("unsupported guest exception") }
            return 0 // Debugger-only thread naming notification.
        case .Sleep: return workers.pause(nil, timeout: a[0], in: self)
        case .SleepConditionVariableCS: return workers.pause(a[0], timeout: a[2], in: self)
        case .WakeConditionVariable, .WakeAllConditionVariable:
            workers.wake(a[0], all: api == .WakeAllConditionVariable)
            return 0
        case .GetThreadPriority: return threadHandles.contains(a[0]) || a[0] == (wide ? Word.max - 1 : 0xFFFF_FFFE) ? 0 : fail(6, 0x7FFF_FFFF)
        case .OutputDebugStringA: return 0
        case .InitializeConditionVariable:
            try write(a[0], bytes(0, word))
            return 0
        case .SwitchToThread: return 0
        case .CreateEventA, .CreateEventW:
            guard a[3] == 0, let id = (Word(0x22000) ..< 0x22100).first(where: { events[$0] == nil }) else { return fail(50) }
            events[id] = (a[1] != 0, a[2] != 0)
            return id
        case .SetEvent, .ResetEvent:
            guard events[a[0]] != nil else { return fail(6) }
            events[a[0]]?.signaled = api == .SetEvent
            return 1
        case .WaitForSingleObject, .WaitForSingleObjectEx:
            if threadHandles.contains(a[0]), let state = workers.wait(a[0]) {
                return state
            }
            guard let event = events[a[0]] else { return fail(6, .max) }
            guard event.signaled else { return 258 }
            if !event.manual {
                events[a[0]]?.signaled = false
            }
            return 0
        case .CloseHandle where events.removeValue(forKey: a[0]) != nil: return 1
        case .IsDBCSLeadByteEx:
            guard a[0] == 0 || a[0] == 932 else { return 0 }
            let byte = a[1] & 255
            return (0x81 ... 0x9F).contains(byte) || (0xE0 ... 0xFC).contains(byte) ? 1 : 0
        case .GetUserDefaultLangID, .GetSystemDefaultLangID: return 0x411
        case .SetThreadLocale: return try textAPI(.IsValidLocale, a) == 1 ? 1 : fail(87)
        case .OpenFileMappingA, .OpenFileMappingW: return fail(2)
        case .GlobalUnlock: return fail(memory[a[0]] == nil ? 6 : 158)
        case .EnumDisplayMonitors: return fail(50)
        case .RegisterClassExA, .RegisterClassExW, .UnregisterClassA, .UnregisterClassW, .CreateWindowExA, .CreateWindowExW, .DestroyWindow: return fail(5)
        case .FindWindowW, .IsWindow: return 0
        case .TryEnterCriticalSection: return 1
        case .InterlockedCompareExchange:
            let previous = try number(a[0])
            if previous == a[2] & 0xFFFF_FFFF {
                try put32(a[0], a[1])
            }
            return previous
        case .FindResourceA, .LockResource, .LoadResource, .SizeofResource: return fail(1813)
        case .AddVectoredExceptionHandler, .RemoveVectoredExceptionHandler: return 0
        case .EqualRect:
            return try read(a[0], 16) == read(a[1], 16) ? 1 : 0
        case .MoveFileA, .MoveFileW, .MoveFileExW, .CopyFileA, .CopyFileW:
            let widePath = api != .MoveFileA && api != .CopyFileA
            let from = try string(a[0], wide: widePath)
            let to = try string(a[1], wide: widePath)
            let result: Word
            if api == .CopyFileA || api == .CopyFileW {
                result = files.copy(from, to, exclusive: a[2] != 0)
            } else {
                let flags = api == .MoveFileExW ? a[2] : 0
                guard flags & ~11 == 0 else { return fail(87) }
                result = files.move(from, to, replace: flags & 1 != 0)
            }
            return result == 0 ? 1 : fail(result)
        case .DeleteFileA, .DeleteFileW:
            guard let key = try VirtualFiles.path(string(a[0], wide: api == .DeleteFileW)), let file = files.file(key) else { return fail(2) }
            guard !file.bundled, !files.handles.values.contains(where: { $0.file === file }) else { return fail(5) }
            files.entries[key] = nil
            return 1
        case .GlobalMemoryStatus:
            let used = min(memory.values.reduce(0, +), maxImage)
            var info = bytes(8 + word * 6, 4) + bytes(100 * used / maxImage, 4)
            for _ in 0 ..< 3 {
                info += bytes(maxImage, word) + bytes(maxImage - used, word)
            }
            try write(a[0], info)
            return 0
        case .GetSystemInfo:
            var info = bytes(wide ? 9 : 0, 4) + bytes(page, 4)
            info += bytes(0x10000, word) + bytes(wide ? 0x7FFF_FFFE_FFFF : 0x7FFE_FFFF, word) + bytes(1, word)
            info += bytes(1, 4) + bytes(wide ? 8664 : 586, 4) + bytes(65536, 4) + bytes(6, 4)
            try write(a[0], info)
            return 0
        case .VirtualQuery: return try virtualQuery(a)
        case .VirtualProtect: return try virtualProtect(a)
        case .GlobalAlloc: return try a[0] & ~0x40 == 0 ? allocate(a[1]) : 0
        case .GlobalFree: return release(a[0])
        case .GlobalLock: return memory[a[0]] == nil ? 0 : a[0]
        case .HeapAlloc: return try a[1] & ~12 == 0 ? allocate(a[2]) : 0
        case .HeapFree: return release(a[2]) == 0 ? 1 : 0
        case .HeapSize: return memory[a[2]] ?? .max
        case .HeapReAlloc:
            guard let old = memory[a[2]], a[1] & ~12 == 0 else { return 0 }
            let replacement = try allocate(a[3])
            if replacement != 0 {
                try write(replacement, read(a[2], min(old, a[3])))
                release(a[2])
            }
            return replacement
        case .VirtualAlloc: return try virtualAlloc(a)
        case .VirtualFree: return try virtualFree(a)
        case .GetProcessHeap, .HeapCreate, .HeapDestroy, .GetCurrentProcessId: return 1
        case .GetCurrentThreadId: return workers.threadID
        case .GetCurrentProcess: return .max
        case .GetCurrentThread: return Word.max - 1
        case .GetCommandLineA: return command
        case .GetCommandLineW: return commandW
        case .GetEnvironmentStrings, .GetEnvironmentStringsW: return try copy(Data(count: api == .GetEnvironmentStrings ? 2 : 4))
        case .FreeEnvironmentStringsA, .FreeEnvironmentStringsW: return release(a[0]) == 0 ? 1 : 0
        case .GetEnvironmentVariableA, .GetEnvironmentVariableW: return fail(203)
        case .GetCurrentDirectoryA, .GetCurrentDirectoryW:
            let name = String(directory.dropLast())
            if a[0] <= name.count {
                return Word(name.count + 1)
            }
            try write(a[1], api == .GetCurrentDirectoryA ? Data((name + "\0").utf8) : utf16(name + "\0"))
            return Word(name.count)
        case .GetModuleFileNameA, .GetModuleFileNameW:
            guard a[0] == base || a[0] == 0, a[2] > 0 else { return 0 }
            let unicode = api == .GetModuleFileNameW
            let unit = unicode ? 2 : 1
            guard let path = moduleName.data(using: unicode ? .utf16LittleEndian : sjis, allowLossyConversion: true) else { return fail(1113) }
            let length = Word(path.count / unit)
            let copied = Int(min(length, a[2] - 1)) * unit
            try write(a[1], path.prefix(copied) + Data(count: unit))
            if length >= a[2] {
                lastError = 122
            }
            return min(length, a[2])
        case .GetModuleHandleA, .LoadLibraryW, .LoadLibraryA, .GetModuleHandleW, .LoadLibraryExA, .LoadLibraryExW:
            if a[0] == 0 {
                return api == .GetModuleHandleA || api == .GetModuleHandleW ? base : fail(87)
            }
            let name = try string(a[0], wide: api == .LoadLibraryW || api == .GetModuleHandleW || api == .LoadLibraryExW).lowercased()
            let key = name.contains(".") ? name : name + ".dll"
            if let system = modules[key] {
                return system
            }
            if api == .LoadLibraryExA || api == .LoadLibraryExW {
                // LOAD_WITH_ALTERED_SEARCH_PATH is defined for absolute names. Dependencies
                // still resolve exclusively through the virtual import table.
                let absolute = key.replacingOccurrences(of: "/", with: "\\").hasPrefix(directory.lowercased())
                guard a[1] == 0, a[2] == 0 || (a[2] == 8 && absolute) else { return fail(87) }
            }
            if let path = VirtualFiles.path(key), extensions.contains(path) {
                if api == .GetModuleHandleA || api == .GetModuleHandleW {
                    return extensions.handle(path) ?? fail(126)
                }
                return try extensions.load(path, in: self, argumentCount: a.count)
            }
            return try saori.load(key, lookupOnly: api == .GetModuleHandleA || api == .GetModuleHandleW, wide: wide, siblingDLLs: files.siblingDLLs) ?? fail(126)
        case .GetModuleHandleExW:
            let handle = try a[0] & 4 != 0 ? ((base ..< base + size).contains(a[1]) ? base : 0) : invoke(.GetModuleHandleW, [a[1]])
            try write(a[2], bytes(handle, word))
            return handle == 0 ? 0 : 1
        case .FreeLibrary:
            if modules.values.contains(a[0]) || extensions.owns(a[0]) {
                return 1
            }
            return try saori.free(a[0]) ? 1 : fail(6)
        case .GetProcAddress:
            guard a[1] > 65535 else { return fail(127) }
            let name = try string(a[1], wide: false)
            if extensions.owns(a[0]) {
                return extensions.export(a[0], name) ?? fail(127)
            }
            if let thunk = try saori.procedure(a[0], name: name, caller: self) {
                return thunk
            }
            guard let library = modules.first(where: { $0.value == a[0] })?.key, let function = WinAPI(rawValue: name), libraries[library]?.contains(function) == true else { return fail(127) }
            return try thunk(library, name)
        case .AreFileApisANSI: return 1
        case .GetStartupInfoA, .GetStartupInfoW:
            let length = wide ? 104 : 68
            try write(a[0], bytes(Word(length), 4) + Data(count: length - 4))
            return 0
        case .GetVersion: return 0x1770_0006
        case .GetVersionExA:
            let count = try number(a[0])
            guard count == 148 || count == 156 else { return 0 }
            try write(a[0], Data([count, 6, 0, 6000, 2].flatMap { bytes($0, 4) }) + Data(count: Int(count) - 20))
            return 1
        case .GetSystemTimeAsFileTime, .GetSystemTimePreciseAsFileTime:
            let time = Word(Date().timeIntervalSince1970 * 10_000_000) + 116_444_736_000_000_000
            try write(a[0], bytes(time, 8))
            return 0
        case .FileTimeToLocalFileTime, .LocalFileTimeToFileTime, .FileTimeToSystemTime, .SystemTimeToFileTime, .SystemTimeToTzSpecificLocalTime, .GetTimeZoneInformation: return try timeAPI(api, a)
        case .GetLocalTime, .GetSystemTime:
            let date = Date()
            var cal = Calendar(identifier: .gregorian)
            if api == .GetSystemTime {
                cal.timeZone = .gmt
            }
            let fields: [Calendar.Component] = [.year, .month, .weekday, .day, .hour, .minute, .second, .nanosecond]
            var values = fields.map { cal.component($0, from: date) }
            values[2] -= 1
            values[7] /= 1_000_000
            try write(a[0], Data(values.flatMap { bytes(Word($0), 2) }))
            return 0
        case .QueryPerformanceFrequency:
            try write(a[0], bytes(10_000_000, 8))
            return 1
        case .QueryPerformanceCounter:
            try write(a[0], bytes(DispatchTime.now().uptimeNanoseconds / 100, 8))
            return 1
        case .GetTickCount: return ((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000) & 0xFFFF_FFFF
        case .IsProcessorFeaturePresent:
            // Some x86 CRT string searches miss valid SHIORI headers on the SSE2 path.
            // Keep the x64 baseline and use the conservative x86 dispatch path.
            return a[0] == 3 || a[0] == 6 || (wide && a[0] == 10) ? 1 : 0
        case .DisableThreadLibraryCalls: return 1
        case .EncodePointer, .DecodePointer, .SetHandleCount: return a[0]
        case .SetUnhandledExceptionFilter:
            defer { exceptionFilter = a[0] }
            return exceptionFilter
        case .GetLastError: return lastError
        case .SetLastError: return fail(a[0] & 0xFFFF_FFFF)
        case .TlsAlloc, .FlsAlloc:
            guard let slot = (Word(0) ..< 64).first(where: { tls[$0] == nil }) else { return 0xFFFF_FFFF }
            tls[slot] = 0
            return slot
        case .TlsFree, .FlsFree: return tls.removeValue(forKey: a[0]) == nil ? 0 : 1
        case .TlsGetValue, .FlsGetValue:
            lastError = tls[a[0]] == nil ? 87 : 0
            return tls[a[0]] ?? 0
        case .TlsSetValue, .FlsSetValue:
            guard tls[a[0]] != nil else { return 0 }
            tls[a[0]] = a[1]
            return 1
        case .InitializeSRWLock:
            try write(a[0], bytes(0, word))
            return 0
        case .AcquireSRWLockExclusive, .TryAcquireSRWLockExclusive:
            // Single guest thread. Waiting for a held lock would never make progress.
            if try number(a[0], word) != 0 {
                if api == .TryAcquireSRWLockExclusive {
                    return 0
                }
                throw HostError("recursive exclusive SRW lock")
            }
            try write(a[0], bytes(1, word))
            return 1
        case .ReleaseSRWLockExclusive:
            guard try number(a[0], word) == 1 else { throw HostError("invalid exclusive SRW lock release") }
            try write(a[0], bytes(0, word))
            return 0
        case .InitializeCriticalSection, .InitializeCriticalSectionEx, .InitializeCriticalSectionAndSpinCount:
            try write(a[0], Data(count: wide ? 40 : 24))
            return api == .InitializeCriticalSection ? 0 : 1
        case .InitializeSListHead, .InterlockedFlushSList:
            let previous = try api == .InterlockedFlushSList ? number(a[0], word) : 0
            try write(a[0], Data(count: 2 * Int(word)))
            return previous
        case .InterlockedExchange, .InterlockedIncrement, .InterlockedDecrement:
            let old = try number(a[0])
            let new = api == .InterlockedExchange ? a[1] : api == .InterlockedIncrement ? old + 1 : old &- 1
            try put32(a[0], new)
            return api == .InterlockedExchange ? old : new & 0xFFFF_FFFF
        case .ProcessPrng, .SystemFunction036, .BCryptGenRandom:
            let bcrypt = api == .BCryptGenRandom
            if bcrypt, a[0] != 0 || a[3] != 2 {
                return 0xC000_000D
            }
            let count = a[bcrypt ? 2 : 1]
            guard count <= maxFrame else { throw HostError("guest random request exceeds limit") }
            if count > 0 {
                var data = Data(count: Int(count))
                data.withUnsafeMutableBytes {
                    if let p = $0.baseAddress {
                        arc4random_buf(p, $0.count)
                    }
                }
                try write(a[bcrypt ? 1 : 0], data)
            }
            return bcrypt ? 0 : 1
        case .GetConsoleMode: return fail(6)
        case .FormatMessageA, .FormatMessageW: return fail(317)
        case .FindFirstFileA, .FindNextFileA, .GetFileAttributesA, .CreateFileA, .SetFilePointer, .GetFullPathNameA,
             .FindFirstFileExW, .FindFirstFileW, .FindNextFileW, .FindClose, .GetFileAttributesW:
            return try fileAPI(api, a)
        case .RtlNtStatusToDosError: return [0: 0, 0xC000_0008: 6, 0xC000_0011: 38][a[0]] ?? 317
        case .EnterCriticalSection, .LeaveCriticalSection, .DeleteCriticalSection, .WakeByAddressSingle, .WakeByAddressAll,
             .GetConsoleOutputCP, .IsDebuggerPresent, .IsThreadAFiber, .GetStdHandle, .FindWindowA: return 0
        case .CreateDirectoryA, .CreateDirectoryW, .GetFileAttributesExW, .GetFileSizeEx, .SetEndOfFile, .SetFilePointerEx,
             .CreateFileW, .CloseHandle, .FlushFileBuffers, .ReadFile, .WriteFile, .NtReadFile, .NtWriteFile,
             .GetFullPathNameW, .CopyFileExW, .GetFileSize, .GetFileInformationByHandle, .GetFileType, .SetFileInformationByHandle:
            return try fileAPI(api, a)
        case .GetACP, .GetOEMCP, .IsValidCodePage, .GetCPInfo, .GetUserDefaultLCID, .IsValidLocale, .GetLocaleInfoA,
             .GetLocaleInfoW, .GetStringTypeA, .GetStringTypeW, .LCMapStringA, .LCMapStringW, .MultiByteToWideChar, .WideCharToMultiByte:
            return try textAPI(api, a)
        case .EnumSystemLocalesA: throw HostError("invalid locale callback")
        }
    }
}
