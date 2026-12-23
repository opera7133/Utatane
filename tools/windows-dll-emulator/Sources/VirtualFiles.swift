import Darwin
import Foundation

let directory = "C:\\Utatane\\SAORI\\"

/// Immutable distribution files and a private writable tree. All guest paths are
/// keys in these maps, never arguments to host filesystem operations.
final class VirtualFiles {
    final class File {
        var data: Data
        let bundled: Bool
        let folder: Bool
        var attributes: Word {
            folder ? 16 : bundled ? 1 : 128
        }

        init(_ data: Data = Data(), bundled: Bool = false, folder: Bool = false) {
            self.data = data
            self.bundled = bundled
            self.folder = folder
        }
    }

    final class Handle {
        let file: File
        var position = 0
        var streamError = false
        var streamEOF = false
        let append: Bool
        let writable: Bool
        init(_ file: File, append: Bool, writable: Bool) {
            self.file = file
            self.append = append
            self.writable = writable && !file.bundled && !file.folder
        }
    }

    var entries: [String: File] = [:]
    // Names only, for diagnosing refused loads. DLL bytes stay outside guest I/O.
    private(set) var excludedDLLs: Set<String> = []
    private(set) var siblingDLLs: Set<String> = []
    private(set) var resources: [String: File] = [:]
    private(set) var folders: Set<String> = [""]
    private var created: Set<String> = []
    var handles: [Word: Handle] = [:]
    private var spelling: [String: String] = [:]
    private var searches: [Word: ArraySlice<String>] = [:]

    static func valid(_ name: String) -> Bool {
        !name.isEmpty && name.utf16.count <= 255 && name != "." && name != ".." &&
            !name.unicodeScalars.contains(where: { $0.value < 32 || "\\/:*?\"<>|".unicodeScalars.contains($0) })
    }

    static func path(_ input: String, allowRoot: Bool = false) -> String? {
        var key = input.replacingOccurrences(of: "/", with: "\\").lowercased()[...]
        if key.hasPrefix("\\\\?\\") {
            key = key.dropFirst(4)
        }
        if key.hasPrefix(directory.lowercased()) {
            key = key.dropFirst(directory.count).drop(while: { $0 == "\\" })
        } else if key == directory.dropLast().lowercased() {
            key = ""
        }
        guard !input.isEmpty, !key.hasPrefix("\\"), key.utf16.count <= 1024 else { return nil }
        let parts = key.split(separator: "\\").filter { $0 != "." }
        guard allowRoot || !parts.isEmpty, parts.count <= 32, parts.allSatisfy({ valid(String($0)) }) else { return nil }
        return parts.joined(separator: "\\")
    }

    static func parent(_ key: String) -> String {
        guard let last = key.lastIndex(of: "\\") else { return "" }
        return String(key[..<last])
    }

    func file(_ key: String) -> File? {
        entries[key] ?? resources[key]
    }

    /// Match only a single directory's children. The only metacharacters are * and ?.
    private static func matches(_ value: String, pattern: [UInt16]) -> Bool {
        let text = Array(value.utf16)
        var i = 0, j = 0, restart = 0
        var star: Int?
        while i < text.count {
            if j < pattern.count, pattern[j] == 63 || pattern[j] == text[i] {
                i += 1
                j += 1
            } else if j < pattern.count, pattern[j] == 42 {
                j += 1
                star = j
                restart = i
            } else if let star {
                restart += 1
                i = restart
                j = star
            } else {
                return false
            }
        }
        return pattern[j...].allSatisfy { $0 == 42 }
    }

    func find(_ query: String, directoriesOnly: Bool) -> Word? {
        let pattern = query.replacingOccurrences(of: "/", with: "\\").lowercased()
        guard let handle = (Word(300) ..< 332).first(where: { searches[$0] == nil }) else { return nil }
        let start = pattern.lastIndex(of: "\\").map { pattern.index(after: $0) } ?? pattern.startIndex
        let mask = String(pattern[start...])
        let prefix = String(pattern[..<start])
        guard !mask.isEmpty, mask.utf16.count <= 255,
              let parent = Self.path(prefix.isEmpty ? "." : prefix, allowRoot: true),
              folders.contains(parent) else { return nil }
        let filter = Array((mask == "*.*" ? "*" : mask).utf16)
        var candidates = Array(folders)
        if !directoriesOnly {
            candidates += resources.keys; candidates += entries.keys
        }
        let results = candidates.filter { key in
            guard !key.isEmpty, Self.parent(key) == parent else { return false }
            return Self.matches(leaf(key).lowercased(), pattern: filter)
        }.sorted()
        guard !results.isEmpty else { return nil }
        searches[handle] = results[...]
        return handle
    }

    private func leaf(_ key: String) -> String {
        spelling[key] ?? String(key.split(separator: "\\").last ?? "")
    }

    func next(_ handle: Word) -> (String, Word, Word)? {
        guard let key = searches[handle]?.popFirst() else { return nil }
        let item = file(key)
        return (leaf(key), item?.attributes ?? 16, Word(item?.data.count ?? 0))
    }

    func endSearch(_ handle: Word) -> Bool {
        searches.removeValue(forKey: handle) != nil
    }

    func createDirectory(_ input: String) -> Word {
        guard let key = Self.path(input, allowRoot: true) else { return 5 }
        guard !folders.contains(key), file(key) == nil else { return 183 }
        guard folders.contains(Self.parent(key)) else { return 3 }
        guard created.count < 128 else { return 112 }
        created.insert(key)
        folders.insert(key)
        return 0
    }

    static func openRoot(_ root: URL) throws -> Int32 {
        // Foundation preserves the macOS /var alias even for resolved temporary URLs.
        // Keep O_NOFOLLOW_ANY for every component under the physical directory.
        let path = root.path
        let physical = path.hasPrefix("/var/") || path.hasPrefix("/tmp/") ? "/private" + path : path
        let fd = open(physical, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard fd >= 0 else { throw HostError("cannot open SHIORI content directory") }
        return fd
    }

    /// Snapshot only regular files underneath the approved SHIORI directory.
    /// Directory descriptors pin every ancestor even if names change during the walk.
    func mount(_ root: Int32, shioriName: String) throws {
        let primary = shioriName.lowercased()
        let fd = dup(root)
        guard fd >= 0 else { throw HostError("cannot duplicate SHIORI directory descriptor") }
        var remaining = 32 << 20
        var budget = 4096
        func walk(_ descriptor: Int32, prefix: String) throws {
            guard let stream = fdopendir(descriptor) else {
                close(descriptor)
                throw HostError("cannot list SHIORI content")
            }
            defer { closedir(stream) }
            while let item = readdir(stream) {
                let name = withUnsafeBytes(of: item.pointee.d_name) { String(decoding: $0.prefix(Int(item.pointee.d_namlen)), as: UTF8.self) }
                if name.hasPrefix(".") || !Self.valid(name) {
                    continue
                }
                budget -= 1
                guard budget >= 0 else { throw HostError("too many SHIORI content entries") }
                guard let key = Self.path(prefix + name) else { throw HostError("unsupported SHIORI content path") }
                var info = stat()
                guard fstatat(descriptor, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { continue }
                let flags = O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC
                if info.st_mode & S_IFMT == S_IFDIR {
                    guard folders.insert(key).inserted, resources[key] == nil else { throw HostError("ambiguous SHIORI content path") }
                    let child = openat(descriptor, name, flags | O_DIRECTORY)
                    guard child >= 0 else { throw HostError("cannot open SHIORI content subdirectory") }
                    spelling[key] = name
                    try walk(child, prefix: key + "\\")
                    continue
                }
                guard info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1 else { continue }
                if key.hasSuffix(".dll") {
                    excludedDLLs.insert(key)
                    if prefix.isEmpty, key != primary {
                        siblingDLLs.insert(key)
                    }
                    continue
                }
                guard ![".exe", ".dylib", ".so"].contains(where: key.hasSuffix) else { continue }
                let file = openat(descriptor, name, flags)
                guard file >= 0 else { continue }
                let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
                defer { try? handle.close() }
                guard fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
                      info.st_size >= 0, info.st_size <= 8 << 20 else { continue }
                guard info.st_size <= remaining else { throw HostError("SHIORI content exceeds 32 MiB") }
                guard !folders.contains(key), resources[key] == nil else { throw HostError("ambiguous SHIORI content path") }
                let data = try handle.read(upToCount: Int(info.st_size) + 1) ?? Data()
                guard data.count == info.st_size else { throw HostError("SHIORI content changed during load") }
                remaining -= data.count
                spelling[key] = name
                resources[key] = File(data, bundled: true)
            }
        }
        try walk(fd, prefix: "")
    }

    func restore(_ data: Data) throws {
        guard data.count <= maxFrame, let records = try? JSONDecoder().decode([String: Data].self, from: data),
              records.count <= 192 else { throw HostError("invalid virtual state") }
        var files: [String: File] = [:]
        var dirs: Set<String> = []
        for (name, contents) in records {
            let isDirectory = name.hasSuffix("\\")
            let original = isDirectory ? String(name.dropLast()) : name
            guard let key = Self.path(original), key == original.lowercased(), resources[key] == nil else {
                throw HostError("invalid virtual state path")
            }
            if isDirectory {
                guard contents.isEmpty, dirs.insert(key).inserted else { throw HostError("invalid saved directory") }
            } else {
                guard files[key] == nil else { throw HostError("duplicate saved file") }
                files[key] = File(contents)
            }
        }
        let all = folders.union(dirs)
        guard files.count <= 64, dirs.count <= 128,
              dirs.allSatisfy({ all.contains(Self.parent($0)) }),
              files.keys.allSatisfy({ !all.contains($0) && all.contains(Self.parent($0)) }) else { throw HostError("invalid virtual state tree") }
        entries = files
        created = dirs
        folders = all
    }

    func snapshot() throws -> Data {
        var records = entries.filter { !$0.key.lowercased().hasSuffix(".log") }.mapValues(\.data)
        for path in created {
            records[path + "\\"] = Data()
        }
        let payload = try JSONEncoder().encode(records)
        guard payload.count <= maxFrame else { throw HostError("virtual state exceeds limit") }
        return payload
    }

    var total: Int {
        entries.values.reduce(0) { $0 + $1.data.count }
    }

    func move(_ source: String, _ destination: String, replace: Bool) -> Word {
        guard let old = Self.path(source), let original = entries[old] else { return 2 }
        guard let new = Self.path(destination), resources[new] == nil, !folders.contains(new),
              folders.contains(Self.parent(new)), !handles.values.contains(where: { $0.file === original || $0.file === entries[new] }) else { return 5 }
        guard old != new else { return 0 }
        guard replace || entries[new] == nil else { return 183 }
        entries[old] = nil
        entries[new] = original
        return 0
    }

    func copy(_ source: String, _ destination: String, exclusive: Bool) -> Word {
        guard let old = Self.path(source), let original = file(old) else { return 2 }
        guard let new = Self.path(destination), old != new, resources[new] == nil, !folders.contains(new),
              folders.contains(Self.parent(new)), !exclusive || entries[new] == nil else { return 5 }
        guard entries.count < 64 || entries[new] != nil, original.data.count <= maxFrame,
              total + original.data.count - (entries[new]?.data.count ?? 0) <= 4 * maxFrame else { return 112 }
        if let existing = entries[new] {
            existing.data = original.data
        } else {
            entries[new] = File(original.data)
        }
        return 0
    }
}
