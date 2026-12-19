import Foundation
import Security
import UtataneCore
import UtataneSakuraScript

public struct HTTPTransferTLSInfo: Sendable, Equatable {
    public var protocolVersion = ""
    public var cipherSuite = ""
    public var subject = ""
    public var issuer = ""
    public var chainCommonNames: [String] = []
}

public struct HTTPTransferResult: @unchecked Sendable {
    public let data: Data
    public let fileURL: URL?
    public let response: URLResponse
    public let tlsInfo: HTTPTransferTLSInfo?
    public let redirects: [URL]
}

public enum HTTPTransferClient {
    public static func infoEvent(command: SakuraScriptHTTPRequest, elapsed: TimeInterval, response: HTTPURLResponse?, redirects: [URL] = []) -> GhostEvent? {
        guard command.options.contains(where: { $0.lowercased() == "--info" }) else { return nil }
        let cleanURL = String(command.url.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })
        let original = URL(string: cleanURL)
        var refs = [0: command.eventID ?? "", 1: sanitized(original) ?? ""]
        func add(_ key: String, _ value: String?) {
            guard let value else { return }
            let clean = value.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
            refs[refs.count] = key + "\u{1}" + String(String.UnicodeScalarView(clean))
        }
        func sanitized(_ url: URL?) -> String? {
            guard let url, var parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return nil }
            parts.user = nil
            parts.password = nil
            return parts.string
        }
        if let response {
            add("response_code", String(response.statusCode))
            add("content_type", response.value(forHTTPHeaderField: "Content-Type"))
            add("num_redirects", String(redirects.count))
            for (i, url) in redirects.enumerated() {
                add("redirect_url_\(i + 1)", sanitized(url))
            }
        }
        add("url_effective", sanitized(redirects.last ?? original))
        add("time_total", String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), elapsed))
        let id = command.isFeed ? "OnExecuteRSS_Info" : command.isCalendar ? "OnExecuteICal_Info" : "OnExecuteHTTPInfo"
        return .notification(id: id, references: refs)
    }

    public typealias ProgressHandler = @Sendable (Data, HTTPURLResponse) async -> Void
    public typealias StreamingHandler = @Sendable (String, HTTPURLResponse) async -> Void

    public static func perform(
        _ request: URLRequest,
        progress: ProgressHandler? = nil,
        streaming: StreamingHandler? = nil,
        bodyFileURL: URL? = nil,
        outputFileURL: URL? = nil,
        keepErrorBody: Bool = false,
        session: URLSession = .shared
    ) async throws -> HTTPTransferResult {
        let delegate = TransferDelegate(bodyFileURL: bodyFileURL)
        let (bytes, response) = try await session.bytes(for: request, delegate: delegate)
        defer { bytes.task.cancel() }
        return try await withTaskCancellationHandler {
            let successful = (response as? HTTPURLResponse).map { (200 ..< 300).contains($0.statusCode) } ?? false
            // A ghost must opt in before an error response can replace its file.
            if !successful, !keepErrorBody {
                return HTTPTransferResult(data: Data(), fileURL: nil, response: response, tlsInfo: delegate.snapshot(), redirects: delegate.redirects)
            }
            let output = try outputFileURL.map(HTTPFileOutput.init)
            let data = try await consume(bytes, response: response, progress: progress, streaming: streaming, output: output)
            try Task.checkCancellation()
            try output?.commit()
            return HTTPTransferResult(data: data, fileURL: outputFileURL, response: response, tlsInfo: delegate.snapshot(), redirects: delegate.redirects)
        } onCancel: {
            bytes.task.cancel()
        }
    }

    /// Await each notification before consuming further bytes. Do not retain a
    /// task and a full-body snapshot for every chunk while a ghost is suspended.
    static func consume<Bytes: AsyncSequence>(
        _ bytes: Bytes,
        response: URLResponse,
        progress: ProgressHandler?,
        streaming: StreamingHandler?,
        output: HTTPFileOutput? = nil
    ) async throws -> Data where Bytes.Element == UInt8 {
        var data = Data()
        var lineBuffer = Data()
        var writeBuffer = Data()
        var receivedCount = 0
        func flush() throws {
            if !writeBuffer.isEmpty {
                try output?.write(writeBuffer); writeBuffer.removeAll(keepingCapacity: true)
            }
        }
        let http = response as? HTTPURLResponse
        var lastProgressCount = 0
        for try await byte in bytes {
            try Task.checkCancellation()
            receivedCount += 1
            if output != nil {
                writeBuffer.append(byte)
            } else {
                data.append(byte)
            }
            if writeBuffer.count >= 64 * 1024 {
                try flush()
            }
            if let http, let streaming {
                if byte == 0x0A {
                    if lineBuffer.last == 0x0D {
                        lineBuffer.removeLast()
                    }
                    try flush()
                    await streaming(String(decoding: lineBuffer, as: UTF8.self), http)
                    lineBuffer.removeAll(keepingCapacity: true)
                } else {
                    guard lineBuffer.count < 1024 * 1024 else { throw URLError(.dataLengthExceedsMaximum) }
                    lineBuffer.append(byte)
                }
            }
            if let http, let progress, receivedCount - lastProgressCount >= 64 * 1024 {
                try flush()
                await progress(data, http)
                lastProgressCount = receivedCount
            }
        }
        try Task.checkCancellation()
        try flush()
        if let http, let streaming, !lineBuffer.isEmpty {
            await streaming(String(decoding: lineBuffer, as: UTF8.self), http)
        }
        try Task.checkCancellation()
        if let http, let progress, receivedCount != lastProgressCount {
            await progress(data, http)
        }
        try Task.checkCancellation()
        return data
    }
}

private final class TransferDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var redirectTargets: [URL] = []
    var redirects: [URL] {
        lock.withLock { redirectTargets }
    }

    func urlSession(_: URLSession, task _: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        if let url = request.url {
            lock.withLock { redirectTargets.append(url) }
        }
        completionHandler(request)
    }

    private var tlsInfo: HTTPTransferTLSInfo?
    private let bodyFileURL: URL?
    init(bodyFileURL: URL?) {
        self.bodyFileURL = bodyFileURL
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, needNewBodyStream completionHandler: @escaping (InputStream?) -> Void) {
        completionHandler(bodyFileURL.flatMap { InputStream(url: $0) })
    }

    func snapshot() -> HTTPTransferTLSInfo? {
        lock.lock()
        defer { lock.unlock() }
        return tlsInfo
    }

    func urlSession(_: URLSession, task _: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        guard let transaction = metrics.transactionMetrics.last,
              transaction.negotiatedTLSProtocolVersion != nil
        else { return }
        lock.lock()
        defer { lock.unlock() }
        var info = tlsInfo ?? .init()
        info.protocolVersion = transaction.negotiatedTLSProtocolVersion.map(String.init(describing:)) ?? ""
        info.cipherSuite = transaction.negotiatedTLSCipherSuite.map(String.init(describing:)) ?? ""
        tlsInfo = info
    }

    func urlSession(
        _: URLSession,
        task _: URLSessionTask,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust
        {
            let certificates = SecTrustCopyCertificateChain(trust) as? [SecCertificate] ?? []
            let names = certificates.compactMap { SecCertificateCopySubjectSummary($0) as String? }
            lock.lock()
            var info = tlsInfo ?? .init()
            info.subject = names.first ?? ""
            info.issuer = names.dropFirst().first ?? ""
            info.chainCommonNames = names
            tlsInfo = info
            lock.unlock()
            completionHandler(.performDefaultHandling, nil)
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
}
