import Foundation
import GameController

@MainActor
final class GamepadEventMonitor {
    var onEvent: ((String, [Int: String]) -> Void)?

    private var observers: [NSObjectProtocol] = []
    private var indices: [ObjectIdentifier: Int] = [:]

    func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] note in
                guard let controller = note.object as? GCController else { return }
                let identifier = ObjectIdentifier(controller)
                Task { @MainActor in
                    guard let controller = GCController.controllers().first(where: {
                        ObjectIdentifier($0) == identifier
                    }) else { return }
                    self?.connect(controller)
                }
            },
            center.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] note in
                guard let controller = note.object as? GCController else { return }
                let identifier = ObjectIdentifier(controller)
                Task { @MainActor in self?.disconnect(identifier) }
            }
        ]
        for controller in GCController.controllers() {
            connect(controller)
        }
        GCController.startWirelessControllerDiscovery(completionHandler: nil)
    }

    private func connect(_ controller: GCController) {
        let identifier = ObjectIdentifier(controller)
        guard indices[identifier] == nil else { return }
        let used = Set(indices.values)
        guard let index = (0 ... 3).first(where: { !used.contains($0) }) else { return }
        indices[identifier] = index
        configure(controller, index: index)
        onEvent?("OnGamepadConnected", [0: String(index), 1: "xinput"])
    }

    private func disconnect(_ identifier: ObjectIdentifier) {
        guard let index = indices.removeValue(forKey: identifier) else { return }
        onEvent?("OnGamepadDisconnected", [0: String(index), 1: "xinput"])
        for controller in GCController.controllers() where ObjectIdentifier(controller) != identifier {
            connect(controller)
        }
    }

    private func configure(_ controller: GCController, index: Int) {
        guard let pad = controller.extendedGamepad else { return }
        let buttons: [(String, GCControllerButtonInput?)] = [
            ("A", pad.buttonA), ("B", pad.buttonB), ("X", pad.buttonX), ("Y", pad.buttonY),
            ("LB", pad.leftShoulder), ("RB", pad.rightShoulder),
            ("LSB", pad.leftThumbstickButton), ("RSB", pad.rightThumbstickButton),
            ("Start", pad.buttonMenu), ("Back", pad.buttonOptions),
            ("DPadUp", pad.dpad.up), ("DPadDown", pad.dpad.down),
            ("DPadLeft", pad.dpad.left), ("DPadRight", pad.dpad.right)
        ]
        for (name, button) in buttons {
            button?.pressedChangedHandler = { [weak self] _, _, pressed in
                Task { @MainActor in
                    self?.onEvent?(pressed ? "OnGamepadButtonDown" : "OnGamepadButtonUp", [
                        0: String(index), 1: name, 2: "xinput"
                    ])
                }
            }
        }
        let axes: [(String, GCControllerAxisInput)] = [
            ("LeftStickX", pad.leftThumbstick.xAxis), ("LeftStickY", pad.leftThumbstick.yAxis),
            ("RightStickX", pad.rightThumbstick.xAxis), ("RightStickY", pad.rightThumbstick.yAxis)
        ]
        for (name, axis) in axes {
            axis.valueChangedHandler = { [weak self] _, value in
                let normalized = abs(value) < 0.08 ? 0 : value
                Task { @MainActor in
                    self?.onEvent?("OnGamepadAxisMove", [
                        0: String(index), 1: name,
                        2: String(Int((normalized * 32767).rounded())),
                        3: String(format: "%.4f", normalized), 4: "xinput"
                    ])
                }
            }
        }
        for (name, trigger) in [("LeftTrigger", pad.leftTrigger), ("RightTrigger", pad.rightTrigger)] {
            trigger.valueChangedHandler = { [weak self] _, value, _ in
                let normalized = value < 0.08 ? 0 : value
                Task { @MainActor in
                    self?.onEvent?("OnGamepadAxisMove", [
                        0: String(index), 1: name,
                        2: String(Int((normalized * 255).rounded())),
                        3: String(format: "%.4f", normalized), 4: "xinput"
                    ])
                }
            }
        }
    }
}
