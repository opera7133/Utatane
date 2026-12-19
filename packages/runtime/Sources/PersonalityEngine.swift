import UtataneCore
import UtataneSakuraScript

public struct PersonalityResponse: Sendable, Equatable {
    public let script: SakuraScript?
    public let references: [Int: String]
    public let notificationScript: SakuraScript?
    public let teachFollowUp: TeachFollowUp?

    public enum TeachFollowUp: Sendable, Equatable {
        case append, replace
    }

    /// 311/312 only apply to a direct OnTeach request.
    public static func teachResponse(for event: GhostEvent, status: Int) -> Self? {
        guard case let .shiori(id, _) = event, id == "OnTeach", status == 311 || status == 312 else { return nil }
        return .init(script: nil, teachFollowUp: status == 311 ? .append : .replace)
    }

    public init(script: SakuraScript?, references: [Int: String] = [:], notificationScript: SakuraScript? = nil, teachFollowUp: TeachFollowUp? = nil) {
        self.script = script
        self.references = references
        self.notificationScript = notificationScript
        self.teachFollowUp = teachFollowUp
    }
}

/// A session-owned script conversion stage, independent of the personality engine lifetime.
public protocol PersonalityScriptTranslator: Sendable {
    func translate(_ script: SakuraScript) -> SakuraScript
}

/// Produces SakuraScript for an event. Built-in dialogue, YAYA, and SHIORI are adapters of this API.
public protocol PersonalityEngine: Sendable {
    func handle(event: GhostEvent) async throws -> SakuraScript?
    func response(for event: GhostEvent) async throws -> PersonalityResponse
    func shutdown() async
    func updateRequestStatus(_ status: String) async
}

public extension PersonalityEngine {
    func shutdown() async {}

    func updateRequestStatus(_ status: String) async {}

    func response(for event: GhostEvent) async throws -> PersonalityResponse {
        try await PersonalityResponse(script: handle(event: event))
    }
}
