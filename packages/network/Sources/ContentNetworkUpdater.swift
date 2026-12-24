import CryptoKit
import Foundation

public struct ContentUpdateEntry: Sendable, Equatable {
    public let path: String
    public let md5: String
    public let size: Int?
    public let date: String?
    public let charset: String?

    public init(path: String, md5: String, size: Int? = nil, date: String? = nil, charset: String? = nil) {
        self.path = path
        self.md5 = md5.lowercased()
        self.size = size
        self.date = date
        self.charset = charset
    }
}

public struct ContentUpdateResult: Sendable, Equatable {
    public let changedFiles: [String]

    public init(changedFiles: [String]) {
        self.changedFiles = changedFiles
    }
}

public struct ContentUpdateEventRecord: Sendable, Equatable {
    public let name: String
    public let type: String
    public let succeeded: Bool
    public let result: String
    public let failurePath: String?

    public init(name: String, type: String, succeeded: Bool, result: String, failurePath: String? = nil) {
        self.name = name
        self.type = type
        self.succeeded = succeeded
        self.result = result
        self.failurePath = failurePath
    }

    public var legacyValue: String {
        fields(includingName: false).joined(separator: "\u{1}")
    }

    public var extendedValue: String {
        fields(includingName: true).joined(separator: "\u{1}")
    }

    private func fields(includingName: Bool) -> [String] {
        var values = includingName ? [name, type] : [type]
        values.append(succeeded ? "OK" : "NG")
        values.append(result)
        if let failurePath, !failurePath.isEmpty {
            values.append(failurePath)
        }
        return values
    }
}

public enum ContentUpdateProgress: Sendable, Equatable {
    case ready(files: [String])
    case downloadBegin(path: String, index: Int, total: Int)
    case checksumBegin(path: String, expected: String, actual: String)
    case checksumComplete(path: String, expected: String, actual: String)
    case checksumFailure(path: String, expected: String, actual: String)
}

public enum ContentNetworkUpdateError: LocalizedError, Equatable, Sendable {
    case invalidHomeURL
    case httpNotApproved
    case missingManifest
    case invalidManifestLine(String)
    case unsafePath(String)
    case tooManyFiles
    case updateTooLarge
    case checksumMismatch(String)
    case downloadFailed(path: String, underlyingError: String)
    case conflictingPaths(String, String)

    public var errorDescription: String? {
        switch self {
        case .httpNotApproved: "HTTP更新の配布元が未許可です"
        case .invalidHomeURL: "更新URLが不正"
        case .missingManifest: "updates2.dauまたはupdates.txtを取得できない"
        case let .invalidManifestLine(line): "更新定義が不正: \(line)"
        case let .unsafePath(path): "安全でない更新パス: \(path)"
        case .tooManyFiles: "更新ファイル数が上限を超えている"
        case .updateTooLarge: "更新サイズが上限を超えている"
        case let .checksumMismatch(path): "MD5が一致しない: \(path)"
        case let .downloadFailed(path, error): "ファイル取得失敗 (\(path)): \(error)"
        case let .conflictingPaths(lhs, rhs): "更新と削除のパスが競合している: \(lhs), \(rhs)"
        }
    }

    public var shioriFailureReason: String {
        switch self {
        case .checksumMismatch:
            "md5 miss"
        case let .downloadFailed(_, underlyingError):
            if underlyingError.localizedCaseInsensitiveContains("timed out")
                || underlyingError.localizedCaseInsensitiveContains("timeout")
            {
                "timeout"
            } else if let status = underlyingError
                .split(whereSeparator: { !$0.isNumber })
                .compactMap({ Int($0) })
                .first(where: { 400 ... 599 ~= $0 })
            {
                String(status)
            } else {
                "fileio"
            }
        default:
            "fileio"
        }
    }

    public var failurePath: String? {
        switch self {
        case let .checksumMismatch(path), let .downloadFailed(path, _):
            path
        default:
            nil
        }
    }
}

public struct ContentNetworkUpdater: Sendable {
    public typealias Fetch = @Sendable (URL) async throws -> Data
    public typealias Progress = @MainActor @Sendable (ContentUpdateProgress) async -> Void
    private let maximumFileCount: Int
    private let maximumTotalBytes: Int
    private let fetch: Fetch
    private let approveHTTP: @MainActor @Sendable (String) -> Bool

    public init(
        maximumFileCount: Int = 20000,
        maximumTotalBytes: Int = 1024 * 1024 * 1024,
        fetch: Fetch? = nil,
        approveHTTP: @escaping @MainActor @Sendable (String) -> Bool = { _ in false }
    ) {
        self.maximumFileCount = maximumFileCount
        self.maximumTotalBytes = maximumTotalBytes
        self.fetch = fetch ?? { try await NetworkFetchClient(maximumBytes: 512 * 1024 * 1024).fetch($0, delegate: UpdateRedirectPolicy.content) }
        self.approveHTTP = approveHTTP
    }

    public func update(
        rootDirectory: URL,
        homeURL: URL,
        progress: Progress? = nil
    ) async throws -> ContentUpdateResult {
        try Task.checkCancellation()
        let (manifestURL, manifestData) = try await fetchManifest(homeURL: homeURL)
        try Task.checkCancellation()
        let entries = try Self.parseManifest(manifestData)
        guard entries.count <= maximumFileCount else { throw ContentNetworkUpdateError.tooManyFiles }

        let fileManager = FileManager.default
        let root = rootDirectory.standardizedFileURL
        let staging = fileManager.temporaryDirectory.appending(path: "utatane-update-\(UUID().uuidString)", directoryHint: .isDirectory)
        let backup = fileManager.temporaryDirectory.appending(path: "utatane-backup-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: backup, withIntermediateDirectories: true)
        defer {
            try? fileManager.removeItem(at: staging)
            try? fileManager.removeItem(at: backup)
        }

        let pending = try entries.compactMap { entry -> (ContentUpdateEntry, URL)? in
            let local = try Self.confinedURL(path: entry.path, root: root)
            if let data = try? Data(contentsOf: local), Self.md5(data) == entry.md5 {
                return nil
            }
            return (entry, local)
        }
        await progress?(.ready(files: pending.map(\.0.path)))

        var changed: [(entry: ContentUpdateEntry, local: URL, staged: URL)] = []
        var totalBytes = 0
        for (index, item) in pending.enumerated() {
            try Task.checkCancellation()
            let (entry, local) = item
            await progress?(.downloadBegin(path: entry.path, index: index, total: pending.count))
            let remote = manifestURL.deletingLastPathComponent().appending(path: entry.path)
            let data: Data
            do {
                data = try await fetch(remote)
            } catch {
                try Task.checkCancellation()
                throw ContentNetworkUpdateError.downloadFailed(path: entry.path, underlyingError: error.localizedDescription)
            }
            try Task.checkCancellation()
            totalBytes += data.count
            guard totalBytes <= maximumTotalBytes else { throw ContentNetworkUpdateError.updateTooLarge }
            let actualMD5 = Self.md5(data)
            await progress?(.checksumBegin(path: entry.path, expected: entry.md5, actual: actualMD5))
            guard actualMD5 == entry.md5 else {
                await progress?(.checksumFailure(path: entry.path, expected: entry.md5, actual: actualMD5))
                throw ContentNetworkUpdateError.checksumMismatch(entry.path)
            }
            await progress?(.checksumComplete(path: entry.path, expected: entry.md5, actual: actualMD5))
            if let expectedSize = entry.size, data.count != expectedSize {
                throw ContentNetworkUpdateError.downloadFailed(
                    path: entry.path,
                    underlyingError: "size mismatch: expected \(expectedSize), got \(data.count)"
                )
            }
            let staged = try Self.confinedURL(path: entry.path, root: staging)
            try fileManager.createDirectory(at: staged.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: staged, options: .atomic)
            changed.append((entry, local, staged))
        }

        var deleteData: Data?
        do {
            deleteData = try await fetch(manifestURL.deletingLastPathComponent().appending(path: "delete.txt"))
            try Task.checkCancellation()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // delete.txt is optional and many distribution servers return an
            // ordinary error response when it is absent.
            deleteData = nil
        }
        let rawDeletePaths = try deleteData.map(Self.parseDeleteList) ?? []
        let changedPaths = Set(changed.map(\.entry.path))
        for deletePath in rawDeletePaths {
            if let changedPath = changedPaths.first(where: {
                $0 == deletePath || $0.hasPrefix(deletePath + "/") || deletePath.hasPrefix($0 + "/")
            }) {
                throw ContentNetworkUpdateError.conflictingPaths(changedPath, deletePath)
            }
        }
        let deletePaths = rawDeletePaths
            .sorted { $0.count < $1.count }
            .reduce(into: [String]()) { result, path in
                guard !result.contains(where: { path.hasPrefix($0 + "/") }) else { return }
                result.append(path)
            }
        let deletions = try deletePaths.map { path in
            try (path: path, local: Self.confinedURL(path: path, root: root))
        }

        var applied: [(local: URL, backup: URL?, existed: Bool)] = []
        func recordOriginal(at local: URL, path: String) throws {
            let existed = fileManager.fileExists(atPath: local.path)
            let relativeBackup = try Self.confinedURL(path: path, root: backup)
            if existed {
                try fileManager.createDirectory(at: relativeBackup.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fileManager.copyItem(at: local, to: relativeBackup)
            }
            applied.append((local, existed ? relativeBackup : nil, existed))
        }
        do {
            for item in changed {
                try Task.checkCancellation()
                try recordOriginal(at: item.local, path: item.entry.path)
                try fileManager.createDirectory(at: item.local.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fileManager.fileExists(atPath: item.local.path) {
                    try fileManager.removeItem(at: item.local)
                }
                try fileManager.copyItem(at: item.staged, to: item.local)
                try Task.checkCancellation()
            }
            for deletion in deletions where fileManager.fileExists(atPath: deletion.local.path) {
                try Task.checkCancellation()
                try recordOriginal(at: deletion.local, path: deletion.path)
                try fileManager.removeItem(at: deletion.local)
            }
        } catch {
            for item in applied.reversed() {
                try? fileManager.removeItem(at: item.local)
                if let backup = item.backup {
                    try? fileManager.copyItem(at: backup, to: item.local)
                }
            }
            throw error
        }
        // Applying files is the commit point. A cancellation after this point must
        // not report a failed job after content has already changed.
        return ContentUpdateResult(changedFiles: changed.map(\.entry.path))
    }

    /// Fetches and compares the update manifest without downloading or changing content files.
    public func check(rootDirectory: URL, homeURL: URL) async throws -> ContentUpdateResult {
        try Task.checkCancellation()
        let (_, manifestData) = try await fetchManifest(homeURL: homeURL)
        try Task.checkCancellation()
        let entries = try Self.parseManifest(manifestData)
        guard entries.count <= maximumFileCount else { throw ContentNetworkUpdateError.tooManyFiles }
        let root = rootDirectory.standardizedFileURL
        let pending = try entries.compactMap { entry -> String? in
            let local = try Self.confinedURL(path: entry.path, root: root)
            guard let data = try? Data(contentsOf: local), Self.md5(data) == entry.md5 else {
                return entry.path
            }
            return nil
        }
        return ContentUpdateResult(changedFiles: pending)
    }

    public static func homeURL(in rootDirectory: URL) -> URL? {
        let candidates = [
            rootDirectory.appending(path: "descript.txt"),
            rootDirectory.appending(path: "ghost/master/descript.txt")
        ]
        for url in candidates {
            guard let data = try? Data(contentsOf: url),
                  let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .shiftJIS)
            else { continue }
            for line in text.components(separatedBy: .newlines) {
                let fields = line.split(separator: ",", maxSplits: 1).map(String.init)
                if fields.count == 2, fields[0].trimmingCharacters(in: .whitespaces).lowercased() == "homeurl" {
                    return URL(string: fields[1].trimmingCharacters(in: .whitespacesAndNewlines))
                }
            }
        }
        return nil
    }

    public static func parseManifest(_ data: Data) throws -> [ContentUpdateEntry] {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .shiftJIS) else {
            throw ContentNetworkUpdateError.invalidManifestLine("encoding")
        }
        return try text.components(separatedBy: .newlines).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { return nil }
            if line.lowercased().hasPrefix("charset,") || line.hasPrefix("//") {
                return nil
            }
            let fields = line.split(separator: "\u{1}", omittingEmptySubsequences: false).map(String.init)
            let path: String
            let hash: String
            if fields.count >= 2, fields[0].lowercased().hasPrefix("file,") {
                path = String(fields[0].dropFirst("file,".count))
                hash = fields[1]
            } else if fields.count >= 2 {
                path = fields[0]
                hash = fields[1]
            } else if fields.count == 1, fields[0].contains(",") {
                return nil
            } else {
                throw ContentNetworkUpdateError.invalidManifestLine(line)
            }
            _ = try confinedURL(path: path, root: URL(filePath: "/manifest-root", directoryHint: .isDirectory))
            guard hash.range(of: "^[0-9a-fA-F]{32}$", options: .regularExpression) != nil else {
                throw ContentNetworkUpdateError.invalidManifestLine(line)
            }
            let options = fields.dropFirst(2).reduce(into: [String: String]()) { result, field in
                guard let separator = field.firstIndex(of: "=") else { return }
                result[String(field[..<separator]).lowercased()] = String(field[field.index(after: separator)...])
            }
            let size = options["size"].flatMap(Int.init)
            if options["size"] != nil, size.map({ $0 < 0 }) ?? true {
                throw ContentNetworkUpdateError.invalidManifestLine(line)
            }
            return ContentUpdateEntry(
                path: path,
                md5: hash,
                size: size,
                date: options["date"],
                charset: options["charset"]
            )
        }
    }

    public static func parseDeleteList(_ data: Data) throws -> [String] {
        guard let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .shiftJIS)
        else { throw ContentNetworkUpdateError.invalidManifestLine("delete.txt encoding") }
        return try text.components(separatedBy: .newlines).compactMap { raw in
            var line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("//"), !line.lowercased().hasPrefix("charset,") else {
                return nil
            }
            line = line.replacingOccurrences(of: "\\", with: "/")
            while line.hasSuffix("/") {
                line.removeLast()
            }
            _ = try confinedURL(path: line, root: URL(filePath: "/delete-root", directoryHint: .isDirectory))
            return line
        }
    }

    private func fetchManifest(homeURL: URL) async throws -> (URL, Data) {
        if homeURL.scheme?.lowercased() != "https" {
            guard let origin = UpdateRedirectPolicy.httpOrigin(homeURL) else { throw ContentNetworkUpdateError.invalidHomeURL }
            guard await approveHTTP(origin) else { throw ContentNetworkUpdateError.httpNotApproved }
            try Task.checkCancellation()
        }
        var failure: ContentNetworkUpdateError?
        for name in ["updates2.dau", "updates.txt"] {
            let url = homeURL.appending(path: name)
            do {
                let data = try await fetch(url)
                return (url, data)
            } catch NetworkFetchError.unsuccessfulStatus(404) {
                continue
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                try Task.checkCancellation()
                if failure == nil {
                    failure = .downloadFailed(path: name, underlyingError: error.localizedDescription)
                }
            }
        }
        if let failure {
            throw failure
        }
        throw ContentNetworkUpdateError.missingManifest
    }

    private static func confinedURL(path: String, root: URL) throws -> URL {
        guard !path.isEmpty, !path.hasPrefix("/"), !path.contains("\\"), !path.contains("\0") else {
            throw ContentNetworkUpdateError.unsafePath(path)
        }
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !components.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else {
            throw ContentNetworkUpdateError.unsafePath(path)
        }
        let result = components.reduce(root) { $0.appending(path: String($1)) }.standardizedFileURL
        guard result.path.hasPrefix(root.standardizedFileURL.path + "/") else {
            throw ContentNetworkUpdateError.unsafePath(path)
        }
        return result
    }

    private static func md5(_ data: Data) -> String {
        Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
