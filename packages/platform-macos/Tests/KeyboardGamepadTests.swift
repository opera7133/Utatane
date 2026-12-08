import Testing
import UtataneCore
@testable import UtatanePlatformMacOS

@Test @MainActor
func `notification assignments connect once and only execute supported tags`() {
    let gamepad = KeyboardGamepad()
    var events: [GhostEvent] = []
    gamepad.onEvents = { events += $0 }
    gamepad.executeNotificationScript(.init(rawValue: #"Hello\![raise,OnIgnored]\![gamepad,keyassign,w,LeftStickY+]\e\![gamepad,keyclear]"#))
    #expect(gamepad.hasBinding(for: 87))
    #expect(events.isEmpty)

    gamepad.activate()
    gamepad.activate()
    gamepad.keyDown(87, repeated: false)
    gamepad.keyDown(87, repeated: true)
    gamepad.releaseKeys()
    gamepad.keyUp(87)
    #expect(events == [
        .shiori(id: "OnGamepadConnected", references: [0: "4", 1: "keyboard"]),
        axisEvent("LeftStickY", raw: "32767", normalized: "1.0"),
        axisEvent("LeftStickY", raw: "0", normalized: "0.0")
    ])
    gamepad.reset()
    #expect(!gamepad.hasBinding(for: 87))
    #expect(events.count == 3)
}

@Test @MainActor
func `shared buttons release at the last key and reassignment releases before pressing`() {
    let gamepad = KeyboardGamepad()
    var events: [GhostEvent] = []
    gamepad.onEvents = { events += $0 }
    gamepad.activate()
    gamepad.execute(.assign(key: "space", destination: "A"))
    gamepad.execute(.assign(key: "return", destination: "A"))
    gamepad.keyDown(32, repeated: false)
    gamepad.keyDown(13, repeated: false)
    gamepad.keyUp(13)
    gamepad.execute(.assign(key: "vk:32", destination: "B"))
    gamepad.execute(.unassign(key: "space"))
    gamepad.execute(.clear)
    #expect(events == [
        .shiori(id: "OnGamepadConnected", references: [0: "4", 1: "keyboard"]),
        buttonEvent("A", pressed: true),
        buttonEvent("A", pressed: false),
        buttonEvent("B", pressed: true),
        buttonEvent("B", pressed: false),
        .shiori(id: "OnGamepadDisconnected", references: [0: "4", 1: "keyboard"])
    ])
}

@Test @MainActor
func `opposite directions cancel and side-specific keys take precedence`() {
    let gamepad = KeyboardGamepad()
    var events: [GhostEvent] = []
    gamepad.onEvents = { events += $0 }
    gamepad.execute(.assign(key: "a", destination: "LeftStickX-"))
    gamepad.execute(.assign(key: "d", destination: "LeftStickX+"))
    gamepad.execute(.assign(key: "shift-left", destination: "A"))
    gamepad.execute(.assign(key: "shift", destination: "RightTrigger"))
    gamepad.activate()
    events.removeAll()

    gamepad.keyDown(65, repeated: false)
    gamepad.keyDown(68, repeated: false)
    gamepad.keyUp(65)
    gamepad.keyDown(0xA0, repeated: false)
    gamepad.keyDown(0xA1, repeated: false)
    #expect(events == [
        axisEvent("LeftStickX", raw: "-32767", normalized: "-1.0"),
        axisEvent("LeftStickX", raw: "0", normalized: "0.0"),
        axisEvent("LeftStickX", raw: "32767", normalized: "1.0"),
        buttonEvent("A", pressed: true),
        axisEvent("RightTrigger", raw: "255", normalized: "1.0")
    ])
}

private func axisEvent(_ axis: String, raw: String, normalized: String) -> GhostEvent {
    .shiori(id: "OnGamepadAxisMove", references: [0: "4", 1: axis, 2: raw, 3: normalized, 4: "keyboard"])
}

private func buttonEvent(_ button: String, pressed: Bool) -> GhostEvent {
    .shiori(id: pressed ? "OnGamepadButtonDown" : "OnGamepadButtonUp", references: [0: "4", 1: button, 2: "keyboard"])
}
