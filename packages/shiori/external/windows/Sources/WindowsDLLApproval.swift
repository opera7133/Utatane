import CryptoKit
import Darwin
import Foundation
import UtataneCore

/// A user decision is specific to one role, canonical path and the files made available to that image.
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
    /// nil for SAORI and for older grants, which cannot authorize a content mount.
    let contentManifest: [String: String]?

    public func changedFiles(since previous: WindowsDLLApproval) -> [String] {
        guard id == previous.id, let contentManifest, let old = previous.contentManifest else { return [] }
        return Set(old.keys).union(contentManifest.keys).filter { old[$0] != contentManifest[$0] }.sorted()
    }

    let luaDigest: String?
    let luaExtensions: [String: String]?
    public var luaExtensionNames: [String] {
        luaExtensions?.keys.sorted() ?? []
    }

    public var includesLua54: Bool {
        luaDigest != nil
    }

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
        if role != .saori, PortableExecutable.importsX86Library("lua54.dll", in: data) {
            let lua = file.deletingLastPathComponent().appending(path: "lua54.dll")
            guard let bytes = Self.image(lua, singleLink: true) else { return nil }
            guard let modules = Self.extensions(beside: file) else { return nil }
            luaExtensions = modules.isEmpty ? nil : modules
            luaDigest = Self.hash(bytes)
        } else {
            luaDigest = nil
            luaExtensions = nil
        }
        if role == .saori {
            contentManifest = nil
        } else {
            guard let manifest = try? WindowsContentSnapshot.manifest(beside: file) else { return nil }
            contentManifest = manifest
        }
        path = file.path
        self.role = role
        self.ghostName = ghostName
        digest = Self.hash(data)
    }

    /// Only PE32 modules with a Lua entry point in the approved tree are
    /// candidates. No Lua code runs during discovery.
    private static func extensions(beside file: URL) -> [String: String]? {
        let root = file.deletingLastPathComponent()
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) else { return nil }
        var modules: [String: String] = [:]
        var seen = Set<String>()
        var remaining = 32 << 20
        var budget = 4096
        for case let url as URL in files {
            budget -= 1
            guard budget >= 0, files.level <= 32 else { return nil }
            guard url.pathExtension.lowercased() == "dll", files.level > 1 || url.lastPathComponent != file.lastPathComponent,
                  url.lastPathComponent.lowercased() != "lua54.dll",
                  let info = try? url.resourceValues(forKeys: keys), info.isRegularFile == true,
                  info.isSymbolicLink != true, let size = info.fileSize, size <= 4 << 20 else { continue }
            guard size <= remaining else { return nil }
            remaining -= size
            guard let data = image(url, singleLink: true), PortableExecutable.isLua54Extension(data) else { continue }
            let relative = url.pathComponents.suffix(files.level).joined(separator: "/")
            guard modules.count < 16, relative.utf8.count <= 1024, seen.insert(relative.lowercased()).inserted,
                  !relative.contains(":"), !relative.contains("\\"),
                  !relative.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
            else { return nil }
            modules[relative] = hash(data)
        }
        return modules
    }

    private static func image(_ url: URL, singleLink: Bool = false) -> Data? {
        let path = url.path
        let physical = path.hasPrefix("/var/") || path.hasPrefix("/tmp/") ? "/private" + path : path
        let fd = Darwin.open(physical, O_RDONLY | O_NONBLOCK | (singleLink ? O_NOFOLLOW_ANY : O_NOFOLLOW) | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        let limit = 16 << 20
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              !singleLink || info.st_nlink == 1, info.st_size > 0, info.st_size <= limit,
              let data = try? handle.read(upToCount: limit + 1), data.count == info.st_size else { return nil }
        return data
    }

    private static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func matchesContent(_ file: URL, digest: String, luaDigest: String?, modules: [String: String]) -> Bool {
        guard let bytes = image(file), hash(bytes) == digest else { return false }
        // Old, single-DLL approvals cannot authorize a newly discovered dependency.
        guard PortableExecutable.importsX86Library("lua54.dll", in: bytes) else { return luaDigest == nil && modules.isEmpty }
        guard let luaDigest, let runtime = Self.image(file.deletingLastPathComponent().appending(path: "lua54.dll"), singleLink: true) else { return false }
        return Self.hash(runtime) == luaDigest && extensions(beside: file) == modules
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
