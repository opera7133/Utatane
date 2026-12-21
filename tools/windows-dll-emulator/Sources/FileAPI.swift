import Foundation

extension VM {
    private func transfer(_ handle: Word, _ buffer: Word, _ requested: Word, writeFile: Bool) throws -> Word? {
        guard let h = files.handles[handle], requested <= maxFrame else {
            lastError = files.handles[handle] == nil ? 6 : 87
            return nil
        }
        let file = h.file
        guard !file.folder else { lastError = 5; return nil }
        var count = Int(requested)
        if writeFile {
            guard h.writable else { lastError = 5; return nil }
            if h.append {
                h.position = file.data.count
            }
            let end = h.position + count
            guard end <= maxFrame, files.total + max(0, end - file.data.count) <= 4 * maxFrame else {
                lastError = 112
                return nil
            }
            if end > file.data.count {
                file.data.count = end
            }
            try file.data.replaceSubrange(h.position ..< end, with: read(buffer, requested))
        } else {
            count = min(count, max(0, file.data.count - h.position))
            if count > 0 {
                try write(buffer, file.data.subdata(in: h.position ..< h.position + count))
            }
        }
        h.position += count
        return Word(count)
    }

    func fileAPI(_ api: WinAPI, _ a: [Word]) throws -> Word {
        let ansi = api.rawValue.hasSuffix("A")
        switch api {
        case .CreateDirectoryA, .CreateDirectoryW:
            let result = try files.createDirectory(string(a[0], wide: !ansi))
            return result == 0 ? 1 : fail(result)
        case .FindFirstFileA, .FindNextFileA, .FindFirstFileExW, .FindFirstFileW, .FindNextFileW:
            let first = api != .FindNextFileW && api != .FindNextFileA
            let extended = api == .FindFirstFileExW
            let search: Word
            if first {
                if extended, a[1] > 1 || a[3] > 1 || a[4] != 0 || a[5] & ~2 != 0 {
                    return fail(87, .max)
                }
                guard let handle = try files.find(string(a[0], wide: !ansi), directoriesOnly: extended && a[3] == 1) else {
                    return fail(2, .max)
                }
                search = handle
            } else {
                search = a[0]
            }
            guard let (name, attributes, length) = files.next(search) else { return fail(18) }
            // WIN32_FIND_DATAW contains a 260-WCHAR filename at offset 44.
            var data = Data(count: ansi ? 320 : 592)
            data.replaceSubrange(0 ..< 4, with: bytes(attributes, 4))
            data.replaceSubrange(32 ..< 36, with: bytes(length, 4))
            guard let encoded = name.data(using: ansi ? sjis : .utf16LittleEndian), encoded.count < (ansi ? 260 : 520) else { return fail(1113) }
            data.replaceSubrange(44 ..< 44 + encoded.count, with: encoded)
            try write(a[extended ? 2 : 1], data)
            return first ? search : 1
        case .FindClose: return files.endSearch(a[0]) ? 1 : fail(6)
        case .GetFileAttributesA, .GetFileAttributesExW, .GetFileAttributesW:
            let extended = api == .GetFileAttributesExW
            if extended, a[1] != 0 {
                return fail(87)
            }
            guard let key = try VirtualFiles.path(string(a[0], wide: !ansi), allowRoot: true) else { return fail(3, extended ? 0 : .max) }
            let folder = files.folders.contains(key)
            let file = files.file(key)
            guard folder || file != nil else { return fail(2, extended ? 0 : .max) }
            let attributes: Word = file?.attributes ?? 16
            if !extended {
                return attributes
            }
            try write(a[2], bytes(attributes, 4) + Data(count: 28) + bytes(Word(file?.data.count ?? 0), 4))
            return 1
        case .SetFilePointer:
            guard let h = files.handles[a[0]] else { return fail(6, .max) }
            let low = a[1] & 0xFFFF_FFFF
            let distance = try a[2] == 0 ? Word(bitPattern: Int64(Int32(truncatingIfNeeded: low))) : (number(a[2]) << 32) | low
            guard try fileAPI(.SetFilePointerEx, [a[0], distance, 0, a[3]]) == 1 else { return .max }
            if a[2] != 0 {
                try put32(a[2], 0)
            }
            return Word(h.position)
        case .GetFileSizeEx, .SetFilePointerEx, .SetEndOfFile:
            guard let h = files.handles[a[0]] else { return fail(6) }
            if api == .GetFileSizeEx {
                try write(a[1], bytes(Word(h.file.data.count), 8))
                return 1
            }
            if api == .SetEndOfFile {
                guard h.writable else { return fail(5) }
                guard h.position <= maxFrame, files.total + h.position - h.file.data.count <= 4 * maxFrame else { return fail(112) }
                h.file.data.count = h.position
                return 1
            }
            guard a[3] <= 2 else { return fail(87) }
            let base = [0, h.position, h.file.data.count][Int(a[3])]
            let (offset, overflow) = Int64(base).addingReportingOverflow(Int64(bitPattern: a[1]))
            guard !overflow, offset >= 0, offset <= 8 << 20 else { return fail(131) }
            h.position = Int(offset)
            if a[2] != 0 {
                try write(a[2], bytes(Word(offset), 8))
            }
            return 1
        case .CreateFileA, .CreateFileW:
            guard let path = try VirtualFiles.path(string(a[0], wide: !ansi), allowRoot: true), (1 ... 5).contains(a[4]) else { return fail(5, .max) }
            guard files.folders.contains(VirtualFiles.parent(path)) else { return fail(3, .max) }
            guard let handle = (Word(100) ..< 228).first(where: { files.handles[$0] == nil }) else { return fail(4, .max) }
            if files.folders.contains(path) {
                guard a[5] & 0x0200_0000 != 0, a[4] == 3 else { return fail(5, .max) }
                files.handles[handle] = .init(.init(folder: true), append: false, writable: false)
                return handle
            }
            let writable = a[1] & 0x5000_0006 != 0
            let exists = files.file(path) != nil
            if !exists, [3, 5].contains(a[4]) {
                return fail(2, .max)
            }
            if exists, a[4] == 1 {
                return fail(80, .max)
            }
            guard exists || files.entries.count < 64 else {
                return fail(4, .max)
            }
            let file = files.file(path) ?? VirtualFiles.File()
            guard !file.bundled || (!writable && ![2, 5].contains(a[4])) else { return fail(5, .max) }
            if !exists {
                files.entries[path] = file
            }
            if [2, 5].contains(a[4]) {
                file.data = Data()
            }
            files.handles[handle] = .init(file, append: a[1] & 4 != 0 && a[1] & 0x4000_0002 == 0, writable: writable)
            lastError = exists && [2, 4].contains(a[4]) ? 183 : 0
            return handle
        case .CloseHandle: return files.handles.removeValue(forKey: a[0]) != nil ? 1 : fail(6)
        case .GetFileType: return files.handles[a[0]] != nil ? 1 : fail(6)
        case .FlushFileBuffers: return files.handles[a[0]] != nil ? 1 : 0
        case .WriteFile, .ReadFile:
            let count = try a[4] == 0 ? transfer(a[0], a[1], a[2], writeFile: api == .WriteFile) : nil
            if a[3] != 0 {
                try put32(a[3], count ?? 0)
            }
            return count == nil ? 0 : 1
        case .NtWriteFile, .NtReadFile:
            let count = try a[7] == 0 ? transfer(a[0], a[5], a[6], writeFile: api == .NtWriteFile) : nil
            let status: Word = count == nil ? 0xC000_0008 : api == .NtReadFile && count == 0 && a[6] != 0 ? 0xC000_0011 : 0
            try write(a[4], bytes(status, word) + bytes(count ?? 0, word))
            return status
        case .GetFullPathNameA, .GetFullPathNameW:
            guard let name = try VirtualFiles.path(string(a[0], wide: !ansi)) else { return fail(3) }
            let path = directory + name + "\0"
            let encoding: String.Encoding = ansi ? sjis : .utf16LittleEndian
            guard let encoded = path.data(using: encoding) else { return fail(1113) }
            let length = Word(encoded.count / (ansi ? 1 : 2))
            if a[1] < length {
                return length
            }
            try write(a[2], encoded)
            if a[3] != 0 {
                let parent = VirtualFiles.parent(name)
                let prefix = directory + (parent.isEmpty ? "" : parent + "\\")
                try write(a[3], bytes(a[2] &+ Word(prefix.lengthOfBytes(using: encoding)), word))
            }
            return length - 1
        case .CopyFileExW:
            if a[4] != 0, try number(a[4]) != 0 {
                return fail(1235)
            }
            let error = try files.copy(string(a[0], wide: !ansi), string(a[1], wide: true), exclusive: a[5] & 1 != 0)
            return error == 0 ? 1 : fail(error)
        case .GetFileInformationByHandle, .GetFileSize, .SetFileInformationByHandle:
            guard let file = files.handles[a[0]]?.file else { return fail(6, api == .GetFileSize ? .max : 0) }
            if api == .GetFileSize {
                if a[1] != 0 {
                    try put32(a[1], 0)
                }
                return Word(file.data.count)
            }
            if api == .GetFileInformationByHandle {
                let values: [Word] = [file.attributes, 0, 0, 0, 0, 0, 0, 1, 0, Word(file.data.count), 1, 0, a[0]]
                try write(a[1], Data(values.flatMap { bytes($0, 4) }))
                return 1
            }
            guard files.handles[a[0]]?.writable == true else { return fail(5) }
            guard [5, 6].contains(a[1]), a[3] >= 8 else { return fail(87) }
            let count = try number(a[2], 8)
            guard count <= maxFrame else { return fail(87) }
            if a[1] == 5, count >= file.data.count {
                return 1
            }
            guard files.total + Int(count) - file.data.count <= 4 * maxFrame else { return fail(87) }
            file.data.count = Int(count)
            return 1
        default: throw HostError("unsupported file API")
        }
    }
}
