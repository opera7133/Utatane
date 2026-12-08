public enum SakuraScriptGamepadCommand: Sendable, Equatable {
    case assign(key: String, destination: String)
    case unassign(key: String)
    case clear

    init?(arguments: [String]) {
        switch (arguments.first?.lowercased(), arguments.count) {
        case ("keyassign", 3): self = .assign(key: arguments[1], destination: arguments[2])
        case ("keyunassign", 2): self = .unassign(key: arguments[1])
        case ("keyclear", 1): self = .clear
        default: return nil
        }
    }
}
