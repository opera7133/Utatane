import CryptoKit
import Darwin
import Foundation

/// Compiled into both the approval UI's package and the standalone Windows host.
/// Only the host retains the bytes, and those exact bytes are checked before VM startup.
enum WindowsContentSnapshot {
    struct Failure: Error {
        let message: String
        init(_ message: String) {
            self.message = message
        }
    }

    enum Entry {
        case folder, dll, file(Data)
    }

    static func manifest(beside dll: URL) throws -> [String: String] {
        let root = try openRoot(dll.deletingLastPathComponent())
        defer { close(root) }
        return try scan(root)
    }

    static func digest(_ manifest: [String: String]) -> String {
        var hash = SHA256()
        // A path cannot contain NUL and each file digest is fixed-width.
        for path in manifest.keys.sorted() {
            hash.update(data: Data(path.utf8))
            hash.update(data: Data([0]))
            hash.update(data: Data(manifest[path]!.utf8))
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func valid(_ name: String) -> Bool {
        !name.isEmpty && name.utf16.count <= 255 && name != "." && name != ".." &&
            !name.unicodeScalars.contains(where: { $0.value < 32 || "\\/:*?\"<>|".unicodeScalars.contains($0) })
    }

    static func openRoot(_ root: URL) throws -> Int32 {
        // Foundation preserves the macOS /var alias even for resolved temporary URLs.
        // Keep O_NOFOLLOW_ANY for every component under the physical directory.
        let path = root.path
        let physical = path.hasPrefix("/var/") || path.hasPrefix("/tmp/") ? "/private" + path : path
        let fd = open(physical, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard fd >= 0 else { throw Failure("cannot open SHIORI content directory") }
        return fd
    }

    /// Snapshot only regular files underneath the approved SHIORI directory.
    /// Directory descriptors pin every ancestor even if names change during the walk.
    static func scan(_ root: Int32, visit: (String, String, Entry) -> Void = { _, _, _ in }) throws -> [String: String] {
        var manifest: [String: String] = [:]
        var seen = Set<String>()
        let fd = dup(root)
        guard fd >= 0 else { throw Failure("cannot duplicate SHIORI directory descriptor") }
        var remaining = 32 << 20
        var budget = 4096
        func walk(_ descriptor: Int32, prefix: String, relative: String) throws {
            guard let stream = fdopendir(descriptor) else {
                close(descriptor)
                throw Failure("cannot list SHIORI content")
            }
            defer { closedir(stream) }
            while let item = readdir(stream) {
                let name = withUnsafeBytes(of: item.pointee.d_name) { String(decoding: $0.prefix(Int(item.pointee.d_namlen)), as: UTF8.self) }
                if name.hasPrefix(".") || !Self.valid(name) {
                    continue
                }
                budget -= 1
                guard budget >= 0 else { throw Failure("too many SHIORI content entries") }
                let key = prefix + name.lowercased()
                let path = relative + name
                guard key.utf16.count <= 1024, key.split(separator: "\\").count <= 32 else { throw Failure("unsupported SHIORI content path") }
                var info = stat()
                guard fstatat(descriptor, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { continue }
                let flags = O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC
                if info.st_mode & S_IFMT == S_IFDIR {
                    guard seen.insert(key).inserted else { throw Failure("ambiguous SHIORI content path") }
                    let child = openat(descriptor, name, flags | O_DIRECTORY)
                    guard child >= 0 else { throw Failure("cannot open SHIORI content subdirectory") }
                    visit(key, name, .folder)
                    try walk(child, prefix: key + "\\", relative: path + "/")
                    continue
                }
                guard info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1 else { continue }
                if key.hasSuffix(".dll") {
                    visit(key, name, .dll)
                    continue
                }
                guard ![".exe", ".dylib", ".so"].contains(where: key.hasSuffix) else { continue }
                let file = openat(descriptor, name, flags)
                guard file >= 0 else { continue }
                let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
                defer { try? handle.close() }
                guard fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
                      info.st_size >= 0, info.st_size <= 8 << 20 else { continue }
                guard info.st_size <= remaining else { throw Failure("SHIORI content exceeds 32 MiB") }
                guard seen.insert(key).inserted else { throw Failure("ambiguous SHIORI content path") }
                let data = try handle.read(upToCount: Int(info.st_size) + 1) ?? Data()
                guard data.count == info.st_size else { throw Failure("SHIORI content changed during load") }
                remaining -= data.count
                manifest[path] = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                visit(key, name, .file(data))
            }
        }
        try walk(fd, prefix: "", relative: "")
        return manifest
    }
}
