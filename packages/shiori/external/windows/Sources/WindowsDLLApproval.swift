import CryptoKit
import Darwin
import Foundation
import UtataneCore

/// A user decision is specific to one role, canonical path and exact DLL image.
public struct WindowsDLLApproval: Codable, Equatable, Identifiable, Sendable {
    public enum Role: String, Codable, Sendable {
        case shiori = "SHIORI"
        case saori = "SAORI"
        case plugin = "PLUGIN"
    }

    public let path: String
    public let role: Role
    public let ghostName: String
    let digest: String
    fileprivate(set) var previousDigest: String?
    public var id: String {
        role.rawValue + ":" + path
    }

    public init?(dll: URL, master: URL, role: Role, ghostName: String) {
        let file = dll.resolvingSymlinksInPath()
        guard file.pathExtension.lowercased() == "dll",
              file.path.hasPrefix(master.resolvingSymlinksInPath().path + "/"),
              let data = Self.image(file), PortableExecutable.isRequestDLL(data)
        else { return nil }
        path = file.path
        self.role = role
        self.ghostName = ghostName
        digest = Self.hash(data)
    }

    private static func image(_ url: URL) -> Data? {
        let fd = Darwin.open(url.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        let limit = 16 << 20
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_size > 0, info.st_size <= limit,
              let data = try? handle.read(upToCount: limit + 1), data.count == info.st_size else { return nil }
        return data
    }

    private static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func matches(_ file: URL, digest: String) -> Bool {
        guard let data = image(file) else { return false }
        return hash(data) == digest
    }
}

/// Stored outside the ghost's content and writable state. Deleting a grant keeps save data.
public struct WindowsDLLApprovals: Sendable {
    public static let preferenceKey = "windowsDLL.approvals.v1"
    public private(set) var entries: [WindowsDLLApproval]

    public init(data: Data) {
        entries = (try? JSONDecoder().decode([WindowsDLLApproval].self, from: data)) ?? []
    }

    public mutating func allow(_ approvals: [WindowsDLLApproval]) {
        for var entry in approvals {
            if entry.role == .shiori, let old = entries.first(where: { $0.id == entry.id }) {
                entry.previousDigest = old.previousDigest ?? (old.digest != entry.digest ? old.digest : nil)
            }
            revoke(entry)
            entries.append(entry)
        }
    }

    public mutating func revoke(_ entry: WindowsDLLApproval) {
        entries.removeAll { $0.id == entry.id }
    }

    public func encoded() throws -> Data {
        try JSONEncoder().encode(entries)
    }
}
