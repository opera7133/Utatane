import Darwin
import Foundation
import os

/// A synchronous module callback must never wait on the UI thread.
public enum FMOSnapshot {
    private static let snapshot = OSAllocatedUnfairLock(initialState: "")

    public static var current: String {
        get { snapshot.withLock { $0 } }
        set { snapshot.withLock { $0 = newValue } }
    }
}

/// The helper owns the POSIX objects, so even a crashed parent closes the pipe.
public final class FMOPublisher: @unchecked Sendable {
    private let queue = DispatchQueue(label: "dev.utatane.fmo")
    private let helper: URL
    private let scope: String
    private var process: Process?
    private var input: FileHandle?
    private var last: Data?
    private var retryAfter: TimeInterval = 0
    private var stopped = false

    public init(helper: URL, scope: String = "") {
        self.helper = helper
        self.scope = scope
    }

    static func payload(_ records: [SSTPFMORecord]) -> Data {
        var body = Data()
        for record in records {
            let row = Data((SSTPFMORecord.serialize([record]) + "\r\n").utf8)
            if body.count + row.count <= 65531 {
                body.append(row)
            }
        }
        return body
    }

    public func update(_ records: [SSTPFMORecord]) {
        queue.async { self.send(Self.payload(records)) }
    }

    private func send(_ data: Data) {
        guard !stopped else { return }
        do {
            if process?.isRunning != true {
                let now = ProcessInfo.processInfo.systemUptime
                guard now >= retryAfter else { return }
                retryAfter = now + 5
                last = nil
                let pipe = Pipe(), child = Process()
                child.executableURL = helper
                child.arguments = ["--publish-fmo", scope]
                child.standardInput = pipe
                child.standardOutput = FileHandle.nullDevice
                guard fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else { return }
                try child.run()
                try pipe.fileHandleForReading.close()
                process = child
                input = pipe.fileHandleForWriting
            }
            guard last != data, let input else { return }
            var size = UInt32(data.count).littleEndian
            var frame = Data(bytes: &size, count: 4)
            frame.append(data)
            try input.write(contentsOf: frame)
            last = data
        } catch {
            try? input?.close()
            input = nil
            process = nil
        }
    }

    public func stop() {
        queue.async {
            self.stopped = true
            try? self.input?.close()
            self.input = nil
        }
    }
}
