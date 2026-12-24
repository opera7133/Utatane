import Foundation

public enum NetworkFetchError: LocalizedError, Equatable, Sendable {
    case unsupportedURL
    case responseTooLarge
    case unsuccessfulStatus(Int)

    public var errorDescription: String? {
        switch self {
        case .unsupportedURL: "HTTPまたはHTTPSのURLではない"
        case .responseTooLarge: "取得データが上限を超えている"
        case let .unsuccessfulStatus(status): "HTTPエラー: \(status)"
        }
    }
}

public struct NetworkFetchClient: Sendable {
    public let maximumBytes: Int

    public init(maximumBytes: Int) {
        self.maximumBytes = maximumBytes
    }

    public func fetch(_ url: URL) async throws -> Data {
        try await fetch(url, delegate: nil)
    }

    func fetch(_ url: URL, delegate: URLSessionTaskDelegate?) async throws -> Data {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else {
            throw NetworkFetchError.unsupportedURL
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60
        let (data, response) = try await URLSession(configuration: configuration).data(for: request, delegate: delegate)
        guard let response = response as? HTTPURLResponse else {
            throw NetworkFetchError.unsuccessfulStatus(0)
        }
        guard (200 ..< 300).contains(response.statusCode) else {
            throw NetworkFetchError.unsuccessfulStatus(response.statusCode)
        }
        guard data.count <= maximumBytes else { throw NetworkFetchError.responseTooLarge }
        return data
    }
}

/// Content updates may stay on the approved HTTP origin or move to HTTPS.
/// A subsequent HTTPS response cannot redirect back to plaintext.
final class UpdateRedirectPolicy: NSObject, URLSessionTaskDelegate {
    static let httpsOnly = UpdateRedirectPolicy(allowsSameOriginHTTP: false)
    static let content = UpdateRedirectPolicy(allowsSameOriginHTTP: true)
    private let allowsSameOriginHTTP: Bool

    private init(allowsSameOriginHTTP: Bool) {
        self.allowsSameOriginHTTP = allowsSameOriginHTTP
    }

    static func httpOrigin(_ url: URL) -> String? {
        guard url.scheme?.lowercased() == "http", let host = url.host(percentEncoded: true), !host.isEmpty,
              url.user == nil, url.password == nil, (1 ... 65535).contains(url.port ?? 80) else { return nil }
        return "http://\(host.lowercased()):\(url.port ?? 80)"
    }

    func allows(from source: URL, to destination: URL) -> Bool {
        if destination.scheme?.lowercased() == "https" {
            return true
        }
        guard allowsSameOriginHTTP, let origin = Self.httpOrigin(source) else { return false }
        return Self.httpOrigin(destination) == origin
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest?
    {
        guard let from = response.url, let to = request.url, allows(from: from, to: to) else { return nil }
        return request
    }
}
