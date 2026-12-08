import UtataneCore
import UtataneSakuraScript

/// A SHIORI session's virtual XInput pad. The application supplies focused key events.
@MainActor
public final class KeyboardGamepad {
    private enum Axis: String, CaseIterable {
        case leftX = "LeftStickX"
        case leftY = "LeftStickY"
        case rightX = "RightStickX"
        case rightY = "RightStickY"
        case leftTrigger = "LeftTrigger"
        case rightTrigger = "RightTrigger"

        var isTrigger: Bool {
            self == .leftTrigger || self == .rightTrigger
        }
    }

    private enum Destination: Hashable {
        case button(String)
        case axis(Axis, direction: Int)

        init?(name: String) {
            let name = name.lowercased()
            if let button = KeyboardGamepad.buttons.first(where: { $0.lowercased() == name }) {
                self = .button(button)
                return
            }
            for axis in Axis.allCases {
                let axisName = axis.rawValue.lowercased()
                if name == axisName + "+" || (axis.isTrigger && name == axisName) {
                    self = .axis(axis, direction: 1)
                    return
                }
                if !axis.isTrigger, name == axisName + "-" {
                    self = .axis(axis, direction: -1)
                    return
                }
            }
            return nil
        }
    }

    private nonisolated static let buttons = [
        "A", "B", "X", "Y", "LB", "RB", "LSB", "RSB", "Start", "Back",
        "DPadUp", "DPadDown", "DPadLeft", "DPadRight"
    ]

    public var onEvents: (([GhostEvent]) -> Void)?
    private var bindings: [Int: Destination] = [:]
    private var pressedKeys: Set<Int> = []
    private var outputs: Set<Destination> = []
    private var ready = false

    public init() {}

    public func activate() {
        guard !ready else { return }
        ready = true
        if !bindings.isEmpty {
            onEvents?([connectionEvent(connected: true)])
        }
    }

    public func reset() {
        ready = false
        bindings.removeAll()
        pressedKeys.removeAll()
        outputs.removeAll()
    }

    public func hasBinding(for key: Int) -> Bool {
        destination(for: key) != nil
    }

    public func executeNotificationScript(_ script: SakuraScript) {
        for token in SakuraScriptParser().parse(script) {
            if token == .end {
                break
            }
            if case let .gamepad(command) = token {
                execute(command)
            }
        }
    }

    public func execute(_ command: SakuraScriptGamepadCommand) {
        let wasConnected = !bindings.isEmpty
        switch command {
        case let .assign(key, name):
            let keys = SHIORIKeyboardInput.bindingCodes(for: key)
            guard !keys.isEmpty, let destination = Destination(name: name) else {
                AppLogStore.shared.warning("仮想ゲームパッドの割り当てが無効", category: "Input", details: "\(key), \(name)")
                return
            }
            for key in keys {
                bindings[key] = destination
            }
        case let .unassign(key):
            for key in SHIORIKeyboardInput.bindingCodes(for: key) {
                bindings.removeValue(forKey: key)
            }
        case .clear:
            bindings.removeAll()
        }
        guard ready else { return }
        let connected = !bindings.isEmpty
        var events = outputChanges()
        if connected != wasConnected {
            events.append(connectionEvent(connected: connected))
        }
        emit(events)
    }

    public func keyDown(_ key: Int, repeated: Bool) {
        guard ready, !repeated, hasBinding(for: key), pressedKeys.insert(key).inserted else { return }
        emit(outputChanges())
    }

    public func keyUp(_ key: Int) {
        guard pressedKeys.remove(key) != nil else { return }
        emit(outputChanges())
    }

    public func releaseKeys() {
        emit(releaseEvents())
    }

    public func releaseEvents() -> [GhostEvent] {
        pressedKeys.removeAll()
        return outputChanges()
    }

    private func destination(for key: Int) -> Destination? {
        if let binding = bindings[key] {
            return binding
        }
        switch key {
        case 0xA0, 0xA1: return bindings[0x10]
        case 0xA2, 0xA3: return bindings[0x11]
        default: return nil
        }
    }

    private func emit(_ events: [GhostEvent]) {
        if !events.isEmpty {
            onEvents?(events)
        }
    }

    private func connectionEvent(connected: Bool) -> GhostEvent {
        .shiori(id: connected ? "OnGamepadConnected" : "OnGamepadDisconnected", references: [0: "4", 1: "keyboard"])
    }

    private func outputChanges() -> [GhostEvent] {
        let previous = outputs
        outputs = Set(pressedKeys.compactMap { destination(for: $0) })
        guard previous != outputs else { return [] }
        var releases: [GhostEvent] = []
        var updates: [GhostEvent] = []
        for button in Self.buttons {
            let target = Destination.button(button)
            let pressed = outputs.contains(target)
            guard pressed != previous.contains(target) else { continue }
            let event = GhostEvent.shiori(
                id: pressed ? "OnGamepadButtonDown" : "OnGamepadButtonUp",
                references: [0: "4", 1: button, 2: "keyboard"]
            )
            if pressed {
                updates.append(event)
            } else {
                releases.append(event)
            }
        }
        for axis in Axis.allCases {
            func direction(_ output: Set<Destination>) -> Int {
                (output.contains(.axis(axis, direction: 1)) ? 1 : 0)
                    - (output.contains(.axis(axis, direction: -1)) ? 1 : 0)
            }
            let next = direction(outputs)
            guard next != direction(previous) else { continue }
            let event = GhostEvent.shiori(id: "OnGamepadAxisMove", references: [
                0: "4", 1: axis.rawValue, 2: String(next * (axis.isTrigger ? 255 : 32767)),
                3: "\(next).0", 4: "keyboard"
            ])
            if next == 0 {
                releases.append(event)
            } else {
                updates.append(event)
            }
        }
        return releases + updates
    }
}
