import CryptoKit
import Darwin
import Foundation
import UtataneCore

public struct WindowsEmulatedDLLSettings: Sendable {
    private let python: URL
    private let helper: URL
    private let saori: [String: String]
    private let shiori: [String: String]

    public init?(environment: [String: String], helper: URL) {
        guard let python = environment["UTATANE_WINDOWS_DLL_PYTHON"] ?? environment["UTATANE_WINDOWS_SAORI_PYTHON"],
              python.hasPrefix("/") else { return nil }
        self.python = URL(filePath: python)
        self.helper = helper
        saori = Self.manifest(environment["UTATANE_WINDOWS_SAORI_APPROVALS"]) ?? [:]
        shiori = Self.manifest(environment["UTATANE_WINDOWS_SHIORI_APPROVALS"]) ?? [:]
        if saori.isEmpty, shiori.isEmpty {
            return nil
        }
    }

    private static func manifest(_ path: String?) -> [String: String]? {
        guard let manifest = path, manifest.hasPrefix("/") else { return nil }
        let manifestURL = URL(filePath: manifest).resolvingSymlinksInPath()
        guard (try? manifestURL.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
              let handle = try? FileHandle(forReadingFrom: manifestURL)
        else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 65537), data.count <= 65536,
              let approvals = try? JSONDecoder().decode([String: String].self, from: data)
        else { return nil }
        return approvals
    }

    public func approvesSaori(_ dll: URL) -> Bool {
        saori[dll.resolvingSymlinksInPath().path] != nil
    }

    public func openSaori(_ dll: URL) throws -> WindowsEmulatedSaori {
        try WindowsEmulatedSaori(transport: open(dll, approvals: saori))
    }

    public func openApprovedShiori(_ dll: URL, masterDirectory: URL, charset: String, stateDirectory: URL? = nil) throws -> WindowsEmulatedShiori? {
        let canonical = dll.resolvingSymlinksInPath()
        guard canonical.pathExtension.lowercased() == "dll",
              canonical.path.hasPrefix(masterDirectory.resolvingSymlinksInPath().path + "/"),
              shiori[canonical.path] != nil else { return nil }
        guard LegacyTextDecoder.encoding(named: charset) != nil else {
            throw WindowsShioriProcessError.requestEncodingFailed
        }
        return try WindowsEmulatedShiori(transport: open(canonical, approvals: shiori, stateDirectory: stateDirectory), charset: charset)
    }

    private func open(_ dll: URL, approvals: [String: String], stateDirectory: URL? = nil) throws -> WindowsEmulatedDLLTransport {
        let canonical = dll.resolvingSymlinksInPath()
        guard let digest = approvals[canonical.path], digest.utf8.count == 64,
              digest.utf8.allSatisfy({ (48 ... 57).contains($0) || (97 ... 102).contains($0) })
        else { throw WindowsEmulatedDLLError.helper("Missing or invalid DLL SHA-256 approval") }
        guard FileManager.default.isExecutableFile(atPath: python.path),
              FileManager.default.isReadableFile(atPath: helper.path)
        else { throw WindowsEmulatedDLLError.helper("Configured Python or bundled Windows DLL helper is unavailable") }
        // Guest file names stay inside the helper. State is isolated per canonical path and approved image.
        let state = stateDirectory.map { directory in
            let key = SHA256.hash(data: Data((canonical.path + "\0" + digest).utf8)).map { String(format: "%02x", $0) }.joined()
            return directory.appending(path: "windows-shiori-\(key).json")
        }
        return try WindowsEmulatedDLLTransport(python: python, helper: helper, dll: canonical, digest: digest, state: state)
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
        guard let request = LegacyTextDecoder.encode(message, charset: charset) else {
            throw WindowsShioriProcessError.requestEncodingFailed
        }
        let data = try transport.request(request)
        let encoding = WindowsEmulatedDLLTransport.advertisedCharset(in: data) ?? charset
        guard let response = LegacyTextDecoder.decode(data, strictlyUsing: encoding),
              response.prefix(7).uppercased() == "SHIORI/"
        else {
            throw WindowsShioriProcessError.responseDecodingFailed
        }
        return response
    }

    public func close() throws {
        try transport.finish()
    }
}

/// A helper process owns one guest image and exchanges raw SHIORI or SAORI frames.
final class WindowsEmulatedDLLTransport: @unchecked Sendable {
    static let maximumFrame = 1 << 20
    private let lock = NSLock()
    private let process = Process()
    private let input: FileHandle
    private let output: FileHandle
    private var closed = false

    private let state: URL?

    fileprivate init(python: URL, helper: URL, dll: URL, digest: String, state: URL?) throws {
        self.state = state
        let requests = Pipe(), replies = Pipe()
        input = requests.fileHandleForWriting
        output = replies.fileHandleForReading
        process.executableURL = python
        process.arguments = ["-I", "-B", helper.path, dll.path, digest] + (state == nil ? [] : ["--state"])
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
            let deadline = Self.now + 8
            if let state {
                var snapshot = Data("{}".utf8)
                if FileManager.default.fileExists(atPath: state.path) {
                    let descriptor = Darwin.open(state.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
                    guard descriptor >= 0 else { throw WindowsEmulatedDLLError.helper("Cannot open SHIORI state") }
                    let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
                    defer { try? file.close() }
                    var info = stat()
                    guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                          let data = try file.read(upToCount: Self.maximumFrame + 1), !data.isEmpty, data.count <= Self.maximumFrame
                    else { throw WindowsEmulatedDLLError.helper("Invalid SHIORI state file") }
                    snapshot = data
                }
                try send(snapshot, deadline: deadline)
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

    func finish() throws {
        try lock.withLock {
            guard !closed else { return }
            defer { close(force: false) }
            guard let state else { return }
            try input.close()
            // EOF triggers unload. Only replace the last good snapshot after a complete reply.
            let snapshot = try frame(deadline: Self.now + 5)
            guard !snapshot.isEmpty else { throw WindowsEmulatedDLLError.malformed }
            try FileManager.default.createDirectory(at: state.deletingLastPathComponent(), withIntermediateDirectories: true)
            try snapshot.write(to: state, options: .atomic)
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
        let size = try length(deadline: deadline)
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
