import CryptoKit
import Darwin
import Foundation

/// A new image must be approved independently. Its saves belong to the same
/// installation, including when the previous release used a digest-specific key.
struct WindowsShioriState: Sendable {
    let file: URL
    let backup: URL
    private let legacy: [URL]

    init(directory: URL, dll: URL, digest: String, previous: String?, bundled: Bool, role: WindowsDLLApproval.Role = .shiori) {
        func url(_ key: String) -> URL {
            let hash = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
            return directory.appending(path: "windows-\(role.rawValue.lowercased())-\(hash).json")
        }
        let prefix = dll.path + "\0"
        file = url(prefix + (bundled ? "installed-v2" : digest))
        backup = file.appendingPathExtension("bak")
        legacy = bundled ? [previous, digest].compactMap { $0.map { url(prefix + $0) } } : []
    }

    enum Failure: LocalizedError {
        case invalid, conflict
        var errorDescription: String? {
            switch self {
            case .invalid: "Invalid Windows DLL state"
            case .conflict: "Windows DLL state changed during this session"
            }
        }
    }

    struct Snapshot: Sendable {
        let bytes: Data
        let recovered: Bool
        fileprivate let original: Data?
        fileprivate var migrated = false
    }

    private static func valid(_ data: Data) -> Bool {
        guard data.count <= WindowsEmulatedDLLTransport.maximumFrame,
              let records = try? JSONDecoder().decode([String: Data].self, from: data),
              records.count <= 192 else { return false }
        return true
    }

    private func read(_ url: URL) throws -> Data? {
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if fd == -1, errno == ENOENT {
            return nil
        }
        guard fd >= 0 else { throw Failure.invalid }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        let limit = WindowsEmulatedDLLTransport.maximumFrame
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
              info.st_size <= limit, let data = try handle.read(upToCount: limit + 1) ?? (info.st_size == 0 ? Data() : nil),
              data.count == info.st_size else { throw Failure.invalid }
        return data
    }

    func load() throws -> Snapshot {
        let current = try read(file)
        if let current, Self.valid(current) {
            return Snapshot(bytes: current, recovered: false, original: current)
        }
        if let data = try read(backup), Self.valid(data) {
            return Snapshot(bytes: data, recovered: true, original: current)
        }
        guard current == nil, !FileManager.default.fileExists(atPath: backup.path) else { throw Failure.invalid }
        for old in legacy {
            if let data = try read(old) {
                guard Self.valid(data) else { throw Failure.invalid }
                return Snapshot(bytes: data, recovered: false, original: nil, migrated: true)
            }
        }
        return Snapshot(bytes: Data("{}".utf8), recovered: false, original: nil)
    }

    private static let lock = NSLock()

    func save(_ data: Data, replacing snapshot: Snapshot) throws {
        guard Self.valid(data) else { throw Failure.invalid }
        try Self.lock.withLock {
            guard try read(file) == snapshot.original else { throw Failure.conflict }
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            if snapshot.migrated || (snapshot.original != nil && !snapshot.recovered && snapshot.bytes != data) {
                try snapshot.bytes.write(to: backup, options: .atomic)
            }
            try data.write(to: file, options: .atomic)
        }
    }
}
