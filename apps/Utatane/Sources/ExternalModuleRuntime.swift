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
        if response.script != nil || !response.references.isEmpty {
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

        func request(_ message: String, propertyReader: NativeShioriPropertyReader?) async throws -> String {
            switch self {
            case let .dynamicLibrary(session): try await session.requestAsync(message, propertyReader: propertyReader)
            case let .windowsDLL(session): try session.request(message)
            }
        }

        var charset: String {
            switch self {
            case .dynamicLibrary: "UTF-8"
            case let .windowsDLL(session): session.charset
            }
        }
    }

    private let backend: Backend
    private let propertyReader: NativeShioriPropertyReader?
    private let adapter = GhostEventShioriAdapter()
    private var requestStatus = ""

    func updateRequestStatus(_ status: String) async {
        requestStatus = status
    }

    init(backend: Backend, propertyReader: NativeShioriPropertyReader? = nil) {
        self.backend = backend
        self.propertyReader = propertyReader
    }

    func shutdown() async {
        if case let .dynamicLibrary(session) = backend {
            do { try await session.closeAsync() }
            catch { NSLog("SHIORI save failed: %@", error.localizedDescription) }
        }
    }

    func handle(event: GhostEvent) async throws -> SakuraScript? {
        try await response(for: event).script
    }

    func response(for event: GhostEvent) async throws -> PersonalityResponse {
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
        var response = try await ShioriMessageParser.parseResponse(backend.request(request.serialized(), propertyReader: propertyReader))
        if Shiori2Compatibility.shouldRetry(response),
           let legacyRequest = Shiori2Compatibility.eventRequest(from: request)
        {
            response = try await ShioriMessageParser.parseResponse(backend.request(legacyRequest.serialized(), propertyReader: propertyReader))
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
