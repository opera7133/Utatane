import Foundation
import UtataneCore
import UtataneModuleHost
import UtataneNativeSaori
import UtatanePlugin
import UtataneRuntime
import UtataneSakuraScript
import UtataneShiori
import UtataneWindowsShiori

enum ExternalModuleRuntimeError: LocalizedError {
    case requestFailed(Int)

    var errorDescription: String? {
        switch self {
        case let .requestFailed(statusCode):
            "外部モジュールの要求に失敗しました: \(statusCode)"
        }
    }
}

actor FallbackPersonalityEngine: PersonalityEngine {
    private let primary: any PersonalityEngine
    private let fallback: any PersonalityEngine

    init(primary: any PersonalityEngine, fallback: any PersonalityEngine) {
        self.primary = primary
        self.fallback = fallback
    }

    func handle(event: GhostEvent) async throws -> SakuraScript? {
        try await response(for: event).script
    }

    func response(for event: GhostEvent) async throws -> PersonalityResponse {
        let response = try await primary.response(for: event)
        if response.teachFollowUp != nil || response.script != nil || !response.references.isEmpty {
            return response
        }
        return try await fallback.response(for: event)
    }

    func updateRequestStatus(_ status: String) async {
        await primary.updateRequestStatus(status)
        await fallback.updateRequestStatus(status)
    }

    func shutdown() async {
        await primary.shutdown()
        await fallback.shutdown()
    }
}

actor ExternalSHIORIPersonalityEngine: PersonalityEngine {
    enum Backend: Sendable {
        case dynamicLibrary(NativeShioriSession)
        case windowsDLL(WindowsDLLModuleProcessSession)
        case emulated(WindowsEmulatedShiori)

        func request(_ message: String, propertyReader: NativeShioriPropertyReader?) async throws -> String {
            switch self {
            case let .dynamicLibrary(session): try await session.requestAsync(message, propertyReader: propertyReader)
            case let .windowsDLL(session): try session.request(message)
            case let .emulated(session): try session.request(message)
            }
        }

        var charset: String {
            switch self {
            case .dynamicLibrary: "UTF-8"
            case let .windowsDLL(session): session.charset
            case let .emulated(session): session.charset
            }
        }
    }

    struct LegacyContext: Sendable {
        @TaskLocal static var conversation: Shiori2Compatibility.Conversation?
        let version: String?
        let surfaces: @MainActor @Sendable () -> [String: String]
        let receive: @MainActor @Sendable (Shiori2Compatibility.Result) -> Void
    }

    enum HostIssue: Sendable {
        case stopped(String)
        case deniedSaori
    }

    private let onHostIssue: (@MainActor @Sendable (HostIssue) -> Void)?
    private var reportedStop = false
    private var reportedDenial = false
    private let onSaveFailure: (@MainActor @Sendable (String) -> Void)?
    private let legacy: LegacyContext
    private var mode: Shiori2Compatibility.Mode
    private let backend: Backend
    private let propertyReader: NativeShioriPropertyReader?
    private let adapter = GhostEventShioriAdapter()
    private var requestStatus = ""

    func updateRequestStatus(_ status: String) async {
        requestStatus = status
    }

    init(legacy: LegacyContext, backend: Backend, propertyReader: NativeShioriPropertyReader? = nil,
         onSaveFailure: (@MainActor @Sendable (String) -> Void)? = nil,
         onHostIssue: (@MainActor @Sendable (HostIssue) -> Void)? = nil)
    {
        self.onSaveFailure = onSaveFailure
        self.onHostIssue = onHostIssue
        self.legacy = legacy
        mode = .init(declaration: legacy.version)
        self.backend = backend
        self.propertyReader = propertyReader
    }

    func shutdown() async {
        do {
            switch backend {
            case let .dynamicLibrary(session): try await session.closeAsync()
            case let .emulated(session): try session.close()
            case let .windowsDLL(session): session.close()
            }
        } catch {
            guard !reportedStop else { return }
            NSLog("SHIORI save failed: %@", error.localizedDescription)
            await onSaveFailure?(error.localizedDescription)
        }
    }

    func handle(event: GhostEvent) async throws -> SakuraScript? {
        try await response(for: event).script
    }

    func response(for event: GhostEvent) async throws -> PersonalityResponse {
        guard case let .emulated(session) = backend else { return try await performResponse(for: event) }
        // The failed session stays silent until reloaded. Timer events must not reopen the alert.
        guard !reportedStop else { return .init(script: nil) }
        do {
            let result = try await performResponse(for: event)
            await reportDeniedLoad(session)
            return result
        } catch {
            if session.isStopped, let onHostIssue {
                if !reportedStop {
                    reportedStop = true
                    await onHostIssue(.stopped(error.localizedDescription))
                }
                return .init(script: nil)
            } else if !session.isStopped {
                await reportDeniedLoad(session)
            }
            throw error
        }
    }

    private func reportDeniedLoad(_ session: WindowsEmulatedShiori) async {
        guard !reportedDenial, session.deniedSaoriLoad else { return }
        reportedDenial = true
        await onHostIssue?(.deniedSaori)
    }

    private func performResponse(for event: GhostEvent) async throws -> PersonalityResponse {
        var context = ShioriEventContext(charset: backend.charset, status: requestStatus)
        if case let .mouseClick(scope, _) = event {
            context.scope = scope
        } else if case let .mouse(mouseEvent) = event {
            context.scope = mouseEvent.scope
            context.mouseX = mouseEvent.x
            context.mouseY = mouseEvent.y
            context.mouseButton = mouseEvent.button
        }
        let request = adapter.request(for: event, context: context)
        if case let .legacy(minor) = mode {
            return try await legacyResponse(request, minor: minor)
        }
        var response = try await ShioriMessageParser.parseResponse(backend.request(request.serialized(), propertyReader: propertyReader))
        mode.observe(response)
        if case let .legacy(minor) = mode, Shiori2Compatibility.shouldRetry(response) {
            return try await legacyResponse(request, minor: minor)
        }
        if Shiori2Compatibility.shouldRetry(response),
           let legacyRequest = Shiori2Compatibility.eventRequest(from: request)
        {
            response = try await ShioriMessageParser.parseResponse(backend.request(legacyRequest.serialized(), propertyReader: propertyReader))
            if response.statusCode == 310 || response.statusCode == 204 {
                return .init(script: nil)
            }
        }
        if let followUp = PersonalityResponse.teachResponse(for: event, status: response.statusCode) {
            return followUp
        }
        guard (200 ..< 300).contains(response.statusCode) else {
            throw ExternalModuleRuntimeError.requestFailed(response.statusCode)
        }
        let script = response.playableScriptValue.map(SakuraScript.init(rawValue:))
        return PersonalityResponse(
            script: script, references: response.referenceValues,
            notificationScript: response.notificationScriptValue.map(SakuraScript.init(rawValue:))
        )
    }

    private func legacyResponse(_ request: ShioriRequest, minor: Int) async throws -> PersonalityResponse {
        let conversation = LegacyContext.conversation ?? .init()
        let list = ["oncommunicate", "otherghostname"].contains(request.id?.lowercased() ?? "") ? await legacy.surfaces() : [:]
        guard let query = Shiori2Compatibility.convert(request, minor: minor, surfaces: list, conversation: conversation) else { return .init(script: nil) }
        let reply = try await ShioriMessageParser.parseResponse(backend.request(query.serialized(), propertyReader: propertyReader))
        guard let result = Shiori2Compatibility.Result(reply, for: query) else { throw ExternalModuleRuntimeError.requestFailed(reply.statusCode) }
        if !result.offsets.isEmpty || result.destination != nil {
            await legacy.receive(result)
        }
        if result.teach == .more || result.teach == .advice {
            return .init(script: nil, teachFollowUp: result.teach == .more ? .append : .replace)
        }
        return .init(script: result.value.flatMap { $0.isEmpty || $0 == #"\e"# ? nil : SakuraScript(rawValue: $0) }, references: reply.referenceValues)
    }
}

final class ExternalSaoriModuleSession: ExternalSaoriStatusReporting, @unchecked Sendable {
    enum Backend: Sendable {
        case nativeProcess(NativeShioriProcessSession)
        case windowsDLL(WindowsDLLModuleProcessSession)

        func request(_ message: String) throws -> String {
            switch self {
            case let .nativeProcess(session): try session.request(message)
            case let .windowsDLL(session): try session.request(message)
            }
        }

        var charset: String {
            switch self {
            case .nativeProcess: "UTF-8"
            case .windowsDLL: "Shift_JIS"
            }
        }
    }

    private let backend: Backend

    init(backend: Backend) {
        self.backend = backend
    }

    func call(arguments: [String]) -> String {
        callReport(arguments: arguments).output
    }

    func callReport(arguments: [String]) -> NativeSaoriCallReport {
        guard arguments.allSatisfy({ !$0.utf8.contains(0) && !$0.utf8.contains(13) && !$0.utf8.contains(10) }) else { return .init(output: "", status: 400, responseBytes: 0) }
        var lines = [
            "EXECUTE SAORI/1.0",
            "Charset: \(backend.charset)",
            "Sender: Utatane",
            "SecurityLevel: local"
        ]
        lines += arguments.enumerated().map { "Argument\($0.offset): \($0.element)" }
        guard let rawResponse = try? backend.request(lines.joined(separator: "\r\n") + "\r\n\r\n") else { return .init(output: "", status: 0, responseBytes: 0) }
        guard let response = try? ShioriMessageParser.parseResponse(rawResponse) else { return .init(output: "", status: 0, responseBytes: rawResponse.utf8.count) }
        guard (200 ..< 300).contains(response.statusCode) else { return .init(output: "", status: response.statusCode, responseBytes: rawResponse.utf8.count) }

        var values = [response.headers["Result"] ?? ""]
        var index = 0
        while let value = response.headers["Value\(index)"] {
            values.append(value)
            index += 1
        }
        return .init(output: values.joined(separator: "\u{1}"), status: response.statusCode, responseBytes: rawResponse.utf8.count)
    }
}
