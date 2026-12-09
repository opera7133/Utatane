import AppKit
import Foundation
import UtatanePlatformMacOS

@MainActor
final class SystemInputEventMonitor {
    var onEvent: ((String, [Int: String]) -> Void)?
    var onKeyPress: (([Int: String], Int?) -> Void)?
    var focusedGamepad: ((NSWindow) -> KeyboardGamepad?)?
    var activeGamepads: (() -> [KeyboardGamepad])?

    private var keyMonitor: Any?
    private var deactivationObserver: NSObjectProtocol?
    private var screenSaverObservers: [NSObjectProtocol] = []
    private var keyboard = SHIORIKeyboardInput()
    private var heldKeys: [UInt16: Int] = [:]

    func start() {
        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
                if self?.sendKey(event) == true {
                    return nil
                }
                return event
            }
            deactivationObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.keyboard.reset()
                    self?.heldKeys.removeAll()
                    self?.activeGamepads?().forEach { $0.releaseKeys() }
                }
            }
        }
        guard screenSaverObservers.isEmpty else { return }
        let center = DistributedNotificationCenter.default()
        screenSaverObservers = [
            center.addObserver(
                forName: Notification.Name("com.apple.screensaver.didstart"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.sendScreenSaver("OnScreenSaverStart") }
            },
            center.addObserver(
                forName: Notification.Name("com.apple.screensaver.didstop"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.sendScreenSaver("OnScreenSaverEnd") }
            }
        ]
    }

    private func sendKey(_ event: NSEvent) -> Bool {
        let window = event.window ?? NSApp.keyWindow
        let target = window.flatMap { window -> KeyboardGamepad? in
            guard NSApp.isActive, window.isKeyWindow, (window.firstResponder as? NSTextView)?.isEditable != true else {
                return nil
            }
            return focusedGamepad?(window)
        }
        if event.type == .keyUp {
            keyboard.keyUp(event)
            return releaseKey(event.keyCode, target: target)
        }
        if event.type == .flagsChanged {
            guard let pressed = SHIORIKeyboardInput.modifierIsPressed(for: event, wasPressed: heldKeys[event.keyCode] != nil) else {
                return false
            }
            if !pressed {
                return releaseKey(event.keyCode, target: target)
            }
        }
        let canRoute = target != nil && event.modifierFlags.intersection([.option, .command]).isEmpty
        let key = SHIORIKeyboardInput.virtualKey(for: event)
        if canRoute, key != 0 {
            if !event.isARepeatForKeyDown {
                heldKeys[event.keyCode] = key
                activeGamepads?().forEach { $0.keyDown(key, repeated: false) }
            }
        }
        if event.type == .keyDown {
            onKeyPress?(keyboard.keyDown(event), canRoute ? key : nil)
            if canRoute, key != 0, let window,
               !(window.firstResponder is NSControl),
               event.specialKey != .f11,
               !(key == 0x1B && window.styleMask.contains(.fullScreen))
            {
                return true
            }
        }
        return canRoute && target?.hasBinding(for: key) == true
    }

    private func releaseKey(_ keyCode: UInt16, target: KeyboardGamepad?) -> Bool {
        guard let key = heldKeys.removeValue(forKey: keyCode) else { return false }
        activeGamepads?().forEach { $0.keyUp(key) }
        return target?.hasBinding(for: key) == true
    }

    private func sendScreenSaver(_ id: String) {
        onEvent?(id, [0: "macOS Screen Saver", 1: "", 2: ""])
    }
}

private extension NSEvent {
    var isARepeatForKeyDown: Bool {
        type == .keyDown && isARepeat
    }
}
