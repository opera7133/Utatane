import UtataneCore
import UtataneSakuraScript

/// Keep references local to one dialogue, including repeated prompts from the same engine.
@MainActor
public enum TeachDialogue {
    public static func run(
        initialValue: String,
        isActive: () -> Bool,
        send: (GhostEvent) async throws -> PersonalityResponse?,
        prompt: (String, String?) async -> String?
    ) async -> SakuraScript? {
        var history = [String]()
        var initial = initialValue
        while isActive(), !Task.isCancelled {
            _ = try? await send(SHIORIEventFactory.teachStart)
            guard isActive(), !Task.isCancelled else { return nil }
            let autocomplete = try? await send(.shiori(id: "inputbox.autocomplete", references: [0: "teachbox"]))
            guard isActive(), !Task.isCancelled else { return nil }
            let value = await prompt(initial, autocomplete?.script?.rawValue)
            guard isActive(), !Task.isCancelled else { return nil }
            guard let value else {
                return try? await send(SHIORIEventFactory.teachInputCancel)?.script
            }
            history.append(value)
            let reply = try? await send(SHIORIEventFactory.teach(history: history))
            guard isActive(), !Task.isCancelled else { return nil }
            switch reply?.teachFollowUp {
            case .append: break
            case .replace: history.removeLast()
            case nil: return reply?.script
            }
            initial = ""
        }
        return nil
    }
}
