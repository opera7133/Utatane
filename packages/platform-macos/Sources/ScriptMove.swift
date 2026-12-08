import CoreGraphics

enum ScriptMoveEasing: String {
    case linear
    case `in`
    case out
    case `inout`

    init(options: [String]) {
        let option = options.last { $0.lowercased().hasPrefix("--ease=") }
        self = option.flatMap { Self(rawValue: $0.dropFirst(7).lowercased()) } ?? .linear
    }

    func progress(at fraction: Double) -> Double {
        switch self {
        case .linear: fraction
        case .in: fraction * fraction
        case .out: 1 - (1 - fraction) * (1 - fraction)
        case .inout:
            fraction < 0.5 ? 2 * fraction * fraction : 1 - 2 * (1 - fraction) * (1 - fraction)
        }
    }
}

@MainActor
final class ScriptMove {
    let scopes: Set<Int>
    let eventID: String
    let forcesLayoutEvents: Bool
    let start = ContinuousClock.now
    var task: Task<Void, Never>?
    var completed = false
    var cancellationFrame: CGRect?
    var cancellationTime: Int?

    init(scopes: Set<Int>, eventID: String, forcesLayoutEvents: Bool) {
        self.scopes = scopes
        self.eventID = eventID
        self.forcesLayoutEvents = forcesLayoutEvents
    }

    var elapsedMilliseconds: Double {
        let elapsed = start.duration(to: .now).components
        return Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15
    }
}
