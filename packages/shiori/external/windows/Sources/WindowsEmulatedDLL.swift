import Darwin
import Foundation
import UtataneCore

public struct WindowsEmulatedDLLSettings: Sendable {
    private struct Approval: Sendable {
        let digest: String
        let luaDigest: String?
        let modules: [String: String]
        let contentManifest: [String: String]?
    }

    private let helper: URL
    private let saori: [String: Approval]
    private let plugins: [String: Approval]
    private let shiori: [String: Approval]
    private let previous: [String: String]
    private let usesSavedApprovals: Bool

    public init?(bundledHelper: URL, approvals: WindowsDLLApprovals) {
        guard !approvals.entries.isEmpty else { return nil }
        helper = bundledHelper
        usesSavedApprovals = true
        previous = Dictionary(approvals.entries.filter { $0.role == .shiori }.compactMap { entry in
            entry.previousDigest.map { (entry.path, $0) }
        }, uniquingKeysWith: { _, latest in latest })
        func grants(_ role: WindowsDLLApproval.Role) -> [String: Approval] {
            Dictionary(approvals.entries.filter { $0.role == role }.map { entry in
                let grant = Approval(digest: entry.digest, luaDigest: entry.luaDigest,
                                     modules: entry.luaExtensions ?? [:], contentManifest: entry.contentManifest)
                return (entry.path, grant)
            }, uniquingKeysWith: { _, latest in latest })
        }
        shiori = grants(.shiori)
        plugins = grants(.plugin)
        saori = grants(.saori)
        guard helperAvailable else { return nil }
    }

    public init?(environment: [String: String]) {
        guard let path = environment["UTATANE_WINDOWS_DLL_NATIVE_HOST"], path.hasPrefix("/") else { return nil }
        helper = URL(filePath: path)
        usesSavedApprovals = false
        previous = [:]
        saori = Self.manifest(environment["UTATANE_WINDOWS_SAORI_APPROVALS"]) ?? [:]
        shiori = Self.manifest(environment["UTATANE_WINDOWS_SHIORI_APPROVALS"]) ?? [:]
        plugins = Self.manifest(environment["UTATANE_WINDOWS_PLUGIN_APPROVALS"]) ?? [:]
        if saori.isEmpty, shiori.isEmpty, plugins.isEmpty {
            return nil
        }
    }

    private static func manifest(_ path: String?) -> [String: Approval]? {
        guard let manifest = path, manifest.hasPrefix("/") else { return nil }
        let manifestURL = URL(filePath: manifest).resolvingSymlinksInPath()
        guard (try? manifestURL.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
              let handle = try? FileHandle(forReadingFrom: manifestURL)
        else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 65537), data.count <= 65536,
              let approvals = try? JSONDecoder().decode([String: String].self, from: data)
        else { return nil }
        return approvals.mapValues { Approval(digest: $0, luaDigest: nil, modules: [:], contentManifest: nil) }
    }

    public func approvesSaori(_ dll: URL) -> Bool {
        let file = dll.resolvingSymlinksInPath()
        guard let digest = saori[file.path]?.digest else { return false }
        return !usesSavedApprovals || WindowsDLLApproval.matches(file, digest: digest)
    }

    public func openSaori(_ dll: URL) throws -> WindowsEmulatedSaori {
        try WindowsEmulatedSaori(transport: open(dll, role: .saori))
    }

    private var helperAvailable: Bool {
        FileManager.default.isExecutableFile(atPath: helper.path) &&
            (try? helper.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
    }

    private static func validDigest(_ digest: String) -> Bool {
        digest.utf8.count == 64 && digest.utf8.allSatisfy { (48 ... 57).contains($0) || (97 ... 102).contains($0) }
    }

    private func selected(_ dll: URL, in directory: URL, approvals: [String: Approval]) -> URL? {
        let canonical = dll.resolvingSymlinksInPath()
        guard canonical.pathExtension.lowercased() == "dll",
              canonical.path.hasPrefix(directory.resolvingSymlinksInPath().path + "/"),
              let approval = approvals[canonical.path],
              !usesSavedApprovals || WindowsDLLApproval.matchesContent(canonical, digest: approval.digest, luaDigest: approval.luaDigest, modules: approval.modules) else { return nil }
        if usesSavedApprovals {
            guard let manifest = approval.contentManifest,
                  (try? WindowsContentSnapshot.manifest(beside: canonical)) == manifest else { return nil }
        }
        return canonical
    }

    /// Presence records a user choice, even when the files now require reapproval.
    public func hasSavedShioriApproval(for dll: URL) -> Bool {
        usesSavedApprovals && shiori[dll.resolvingSymlinksInPath().path] != nil
    }

    /// For the module picker only. The child still hashes the bytes it actually loads.
    public func isConfiguredShiori(_ dll: URL, masterDirectory: URL) -> Bool {
        isConfigured(dll, in: masterDirectory, approvals: shiori)
    }

    private func isConfigured(_ dll: URL, in directory: URL, approvals: [String: Approval]) -> Bool {
        guard let canonical = selected(dll, in: directory, approvals: approvals),
              let digest = approvals[canonical.path]?.digest, Self.validDigest(digest), helperAvailable else { return false }
        return (try? canonical.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
    }

    public func openApprovedShiori(_ dll: URL, masterDirectory: URL, charset: String, stateDirectory: URL? = nil) throws -> WindowsEmulatedShiori? {
        guard let canonical = selected(dll, in: masterDirectory, approvals: shiori) else { return nil }
        guard LegacyTextDecoder.encoding(named: charset) != nil else {
            throw WindowsShioriProcessError.requestEncodingFailed
        }
        return try WindowsEmulatedShiori(transport: open(canonical, role: .shiori, stateDirectory: stateDirectory), charset: charset)
    }

    public func isConfiguredPlugin(_ dll: URL, directory: URL) -> Bool {
        isConfigured(dll, in: directory, approvals: plugins)
    }

    package func openApprovedPlugin(_ dll: URL, directory: URL, stateDirectory: URL) throws -> WindowsEmulatedDLLTransport? {
        guard let canonical = selected(dll, in: directory, approvals: plugins) else { return nil }
        return try open(canonical, role: .plugin, stateDirectory: stateDirectory)
    }

    private func open(_ dll: URL, role: WindowsDLLApproval.Role, stateDirectory: URL? = nil) throws -> WindowsEmulatedDLLTransport {
        let approvals = switch role {
        case .shiori: shiori
        case .saori: saori
        case .plugin: plugins
        }
        let includeContent = role != .saori
        let canonical = dll.resolvingSymlinksInPath()
        guard let approval = approvals[canonical.path], Self.validDigest(approval.digest),
              approval.luaDigest.map(Self.validDigest) ?? true
        else { throw WindowsEmulatedDLLError.helper("Missing or invalid DLL SHA-256 approval") }
        guard helperAvailable
        else { throw WindowsEmulatedDLLError.helper("Configured native Windows DLL helper is unavailable") }
        let digest = approval.digest
        let state = stateDirectory.map {
            WindowsShioriState(directory: $0, dll: canonical, digest: digest, previous: role == .shiori ? previous[canonical.path] : nil, bundled: usesSavedApprovals, role: role)
        }
        var grants: [String: String] = [:]
        if role == .shiori {
            let root = canonical.deletingLastPathComponent().path + "/"
            for (path, grant) in saori where path != canonical.path && path.hasPrefix(root) && Self.validDigest(grant.digest) {
                let relative = String(path.dropFirst(root.count))
                guard !relative.contains("\\"), !relative.contains(":"), relative.lowercased().hasSuffix(".dll"),
                      !relative.split(separator: "/").contains("..") else { continue }
                grants[relative] = grant.digest
            }
        }
        guard grants.count <= 8 else { throw WindowsEmulatedDLLError.helper("SAORI approval limit exceeded") }
        return try WindowsEmulatedDLLTransport(
            helper: helper, dll: canonical, digest: digest,
            luaDigest: includeContent ? approval.luaDigest : nil, modules: includeContent ? approval.modules : [:],
            state: state, includeContent: includeContent, contentDigest: approval.contentManifest.map(WindowsContentSnapshot.digest),
            grants: grants, diagnostics: usesSavedApprovals && role == .shiori
        )
    }
}

private enum WindowsEmulatedDLLError: LocalizedError {
    case timeout
    case transport
    case malformed
    case helper(String)

    var errorDescription: String? {
        switch self {
        case .timeout: "Windows DLL helper timed out"
        case .transport: "Windows DLL helper exited or closed its pipe"
        case .malformed: "Invalid Windows DLL reply"
        case let .helper(message): message
        }
    }
}

public final class WindowsEmulatedShiori: Sendable {
    public let charset: String
    private let transport: WindowsEmulatedDLLTransport

    fileprivate init(transport: WindowsEmulatedDLLTransport, charset: String) {
        self.transport = transport
        self.charset = charset
    }

    public func request(_ message: String) throws -> String {
        try transport.requestText(message, charset: charset, prefix: "SHIORI/")
    }

    public var isStopped: Bool {
        transport.isClosed
    }

    public var deniedSaoriLoad: Bool {
        transport.deniedSaoriLoad
    }

    public var recoveredSave: Bool {
        transport.initial?.recovered == true
    }

    public func close() throws {
        try transport.finish()
    }
}

/// A helper process owns one guest image and exchanges raw SHIORI, SAORI or PLUGIN frames.
package final class WindowsEmulatedDLLTransport: @unchecked Sendable {
    static let maximumFrame = 1 << 20
    private let lock = NSLock()
    private let process = Process()
    private let input: FileHandle
    private let output: FileHandle
    private var closed = false
    private var interrupted: String?
    private var deniedSaori = false
    var isClosed: Bool {
        lock.withLock { closed }
    }

    var deniedSaoriLoad: Bool {
        lock.withLock { deniedSaori }
    }

    private let state: WindowsShioriState?
    let initial: WindowsShioriState.Snapshot?

    fileprivate init(helper: URL, dll: URL, digest: String, luaDigest: String?, modules: [String: String], state: WindowsShioriState?, includeContent: Bool, contentDigest: String?, grants: [String: String], diagnostics: Bool) throws {
        self.state = state
        initial = try state?.load()
        let requests = Pipe(), replies = Pipe()
        input = requests.fileHandleForWriting
        output = replies.fileHandleForReading
        process.executableURL = helper
        var arguments = [dll.path, digest]
        if state != nil {
            arguments.append("--state")
        }
        if includeContent {
            arguments.append("--content")
        }
        if !grants.isEmpty {
            arguments.append("--saori")
        }
        if diagnostics {
            arguments.append("--diagnostics")
        }
        if !modules.isEmpty {
            arguments.append("--lua-extensions")
        }
        if let luaDigest {
            arguments += ["--lua54", luaDigest]
        }
        if let contentDigest {
            arguments += ["--content-sha256", contentDigest]
        }
        process.arguments = arguments
        process.environment = ["PATH": "/usr/bin:/bin"]
        process.currentDirectoryURL = helper.deletingLastPathComponent()
        process.standardInput = requests
        process.standardOutput = replies
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            try requests.fileHandleForReading.close()
            try replies.fileHandleForWriting.close()
            for handle in [input, output] {
                let descriptor = handle.fileDescriptor
                let flags = fcntl(descriptor, F_GETFL)
                guard flags != -1, fcntl(descriptor, F_SETFL, flags | O_NONBLOCK) != -1 else {
                    throw WindowsEmulatedDLLError.transport
                }
            }
            guard fcntl(input.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else {
                throw WindowsEmulatedDLLError.transport
            }
            let deadline = Self.now + (includeContent ? 18 : 8)
            if let initial {
                try send(initial.bytes, deadline: deadline)
            }
            if !modules.isEmpty {
                try send(JSONEncoder().encode(modules), deadline: deadline)
            }
            if !grants.isEmpty {
                try send(JSONEncoder().encode(grants), deadline: deadline)
            }
            guard try frame(deadline: deadline).isEmpty else {
                throw WindowsEmulatedDLLError.malformed
            }
        } catch {
            close(force: true)
            throw error
        }
    }

    deinit { close(force: false) }

    package func requestText(_ message: String, charset: String, prefix: String) throws -> String {
        guard let request = LegacyTextDecoder.encode(message, charset: charset) else {
            throw WindowsShioriProcessError.requestEncodingFailed
        }
        let data = try self.request(request)
        let encoding = WindowsEmulatedDLLTransport.advertisedCharset(in: data) ?? charset
        guard let response = LegacyTextDecoder.decode(data, strictlyUsing: encoding),
              response.prefix(prefix.count).uppercased() == prefix
        else {
            throw WindowsShioriProcessError.responseDecodingFailed
        }
        return response
    }

    package func discard() {
        lock.withLock { close(force: true) }
    }

    package func finish() throws {
        try lock.withLock {
            if let interrupted {
                self.interrupted = nil
                throw WindowsEmulatedDLLError.helper(interrupted)
            }
            guard !closed else { return }
            defer { close(force: false) }
            guard let state, let initial else { return }
            try input.close()
            // EOF triggers unload. Only replace the last good snapshot after a complete reply.
            let snapshot = try frame(deadline: Self.now + 5)
            guard !snapshot.isEmpty else { throw WindowsEmulatedDLLError.malformed }
            try state.save(snapshot, replacing: initial)
        }
    }

    func request(_ data: Data) throws -> Data {
        guard !data.isEmpty, data.count <= Self.maximumFrame else {
            throw WindowsEmulatedDLLError.malformed
        }
        return try lock.withLock {
            do {
                return try transact(data)
            } catch {
                if !closed, state != nil {
                    interrupted = error.localizedDescription
                }
                close(force: true)
                throw error
            }
        }
    }

    private static var now: TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }

    static func advertisedCharset(in data: Data) -> String? {
        guard let prefix = String(data: data.prefix(4096), encoding: .isoLatin1) else { return nil }
        return prefix.components(separatedBy: "\r\n").prefix(while: { !$0.isEmpty }).compactMap { line -> String? in
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2, parts[0].lowercased() == "charset" else { return nil }
            let name = parts[1].trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? nil : name
        }.first
    }

    private func close(force: Bool) {
        guard !closed else { return }
        closed = true
        try? input.close()
        let process = process
        let output = output
        if force {
            try? output.close()
            if process.isRunning {
                kill(process.processIdentifier, SIGKILL)
            }
        } else {
            // EOF lets the guest run unload and DllMain detach. Reap an unresponsive helper.
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3) {
                try? output.close()
                if process.isRunning {
                    kill(process.processIdentifier, SIGKILL)
                }
            }
        }
    }

    private func transact(_ data: Data) throws -> Data {
        guard !closed else { throw WindowsEmulatedDLLError.transport }
        let deadline = Self.now + 5
        try send(data, deadline: deadline)
        return try frame(deadline: deadline)
    }

    private func send(_ data: Data, deadline: TimeInterval) throws {
        let packet = try WindowsShioriFrameCodec.encode(data)
        try packet.withUnsafeBytes { bytes in
            guard let address = bytes.baseAddress else { throw WindowsEmulatedDLLError.malformed }
            try Self.transfer(input.fileDescriptor, events: Int16(POLLOUT), size: bytes.count, deadline: deadline) { offset in
                Darwin.write(input.fileDescriptor, address.advanced(by: offset), bytes.count - offset)
            }
        }
    }

    private func frame(deadline: TimeInterval) throws -> Data {
        var size = try length(deadline: deadline)
        if size == UInt32.max - 1, !deniedSaori {
            deniedSaori = true
            size = try length(deadline: deadline)
        }
        if size == UInt32.max {
            let messageSize = try Int(length(deadline: deadline))
            guard (1 ... 512).contains(messageSize),
                  let message = try String(data: read(messageSize, deadline: deadline), encoding: .utf8)
            else { throw WindowsEmulatedDLLError.malformed }
            throw WindowsEmulatedDLLError.helper(message)
        }
        guard size <= Self.maximumFrame else { throw WindowsEmulatedDLLError.malformed }
        return try read(Int(size), deadline: deadline)
    }

    private func length(deadline: TimeInterval) throws -> UInt32 {
        try read(4, deadline: deadline).withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self)) }
    }

    private func read(_ size: Int, deadline: TimeInterval) throws -> Data {
        guard size > 0 else { return Data() }
        var result = Data(count: size)
        try result.withUnsafeMutableBytes { bytes in
            guard let address = bytes.baseAddress else { throw WindowsEmulatedDLLError.malformed }
            try Self.transfer(output.fileDescriptor, events: Int16(POLLIN), size: size, deadline: deadline) { offset in
                Darwin.read(output.fileDescriptor, address.advanced(by: offset), size - offset)
            }
        }
        return result
    }

    private static func transfer(_ fd: Int32, events: Int16, size: Int, deadline: TimeInterval, operation: (Int) -> Int) throws {
        var offset = 0
        while offset < size {
            let remaining = deadline - now
            guard remaining > 0 else { throw WindowsEmulatedDLLError.timeout }
            var descriptor = pollfd(fd: fd, events: events, revents: 0)
            let ready = poll(&descriptor, 1, Int32(remaining * 1000 + 1))
            if ready == 0 {
                throw WindowsEmulatedDLLError.timeout
            }
            if ready < 0, errno == EINTR {
                continue
            }
            guard ready > 0, descriptor.revents & events != 0 else { throw WindowsEmulatedDLLError.transport }
            let count = operation(offset)
            if count < 0, errno == EINTR || errno == EAGAIN {
                continue
            }
            guard count > 0 else { throw WindowsEmulatedDLLError.transport }
            offset += count
        }
    }
}
