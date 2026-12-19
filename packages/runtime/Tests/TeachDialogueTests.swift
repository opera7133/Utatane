import Testing
import UtataneCore
import UtataneRuntime
import UtataneSakuraScript

@MainActor
struct TeachDialogueTests {
    @Test func `corrects last word and asks for more`() async {
        var events = [GhostEvent]()
        var prompts = [String]()
        var answers = ["word", "wrong", "right"].makeIterator()
        var statuses = [311, 312, 200].makeIterator()
        let script = await TeachDialogue.run(initialValue: "hint", isActive: { true }, send: { event in
            events.append(event)
            guard case .shiori("OnTeach", _) = event else { return nil }
            return PersonalityResponse.teachResponse(for: event, status: statuses.next() ?? 500) ?? .init(script: .init(rawValue: "done"))
        }) { initial, _ in
            prompts.append(initial)
            return answers.next()
        }
        #expect(script?.rawValue == "done")
        #expect(prompts == ["hint", "", ""])
        #expect(events.filter { $0 == SHIORIEventFactory.teachStart }.count == 3)
        #expect(events.filter {
            if case .shiori("OnTeach", _) = $0 {
                return true
            }
            return false
        } == [
            SHIORIEventFactory.teach(history: ["word"]),
            SHIORIEventFactory.teach(history: ["word", "wrong"]),
            SHIORIEventFactory.teach(history: ["word", "right"])
        ])
        #expect(PersonalityResponse.teachResponse(for: .boot, status: 311) == nil)
    }

    @Test func `cancel or session switch ends dialogue`() async {
        for switched in [false, true] {
            var active = true
            var events = [GhostEvent]()
            var values = ["x"].makeIterator()
            _ = await TeachDialogue.run(initialValue: "", isActive: { active }, send: { event in
                events.append(event)
                return PersonalityResponse.teachResponse(for: event, status: 312)
            }) { _, _ in
                let next = values.next()
                if next == nil {
                    active = !switched
                }
                return next
            }
            #expect(events.contains(SHIORIEventFactory.teachInputCancel) == !switched)
            #expect(events.filter { $0 == SHIORIEventFactory.teachStart }.count == 2)
        }
    }

    @Test func `session preserves follow up`() async throws {
        struct Engine: PersonalityEngine {
            func handle(event: GhostEvent) async throws -> SakuraScript? {
                nil
            }

            func response(for event: GhostEvent) async throws -> PersonalityResponse {
                .teachResponse(for: event, status: 311) ?? .init(script: nil)
            }
        }
        let session = GhostSession(personalityEngine: Engine())
        _ = try await session.start()
        let delivery = SuspendingGhostEventDelivery(session: session)
        let response = try await delivery.response(for: SHIORIEventFactory.teach(history: ["word"]))
        #expect(response?.teachFollowUp == .append)
    }
}
