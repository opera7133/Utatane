public struct SurfaceOverlapRatios: Equatable, Sendable {
    private var common: Int?
    private var byScope: [Int: Int] = [:]

    public init() {}

    public init(metadata: [String: String]) {
        for (key, value) in metadata {
            read(key: key, value: value)
        }
    }

    public mutating func read(key: String, value: String) {
        let property = "seriko.overlap.ratio"
        let scope: Int?
        switch key {
        case property: scope = nil
        case "sakura.\(property)": scope = 0
        case "kero.\(property)": scope = 1
        default:
            guard key.hasPrefix("char"), key.hasSuffix(".\(property)"),
                  let number = Int(key.dropFirst(4).dropLast(property.count + 1)), number >= 2
            else { return }
            scope = number
        }
        guard let ratio = Int(value), (10 ... 200).contains(ratio) else {
            AppLogStore.shared.warning("無効な \(key) の値: \(value)", category: "Surface")
            return
        }
        if let scope {
            byScope[scope] = ratio
        } else {
            common = ratio
        }
    }

    public func applyingDefaults(from ghost: Self) -> Self {
        guard common == nil else { return self }
        var result = self
        result.common = ghost.common
        result.byScope = ghost.byScope.merging(byScope) { _, shell in shell }
        return result
    }

    public func ratio(for scope: Int) -> Int {
        byScope[scope] ?? common ?? 80
    }
}
