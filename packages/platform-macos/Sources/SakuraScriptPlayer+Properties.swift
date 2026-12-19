import Foundation
import UtataneCore

public extension SakuraScriptPlayer {
    func configureShellMenu(_ shells: [InstalledShell], selected: URL) {
        menuShells = shells
        currentMenuShell = selected
        hiddenShells = Set(shells.filter(\.isMenuHidden).map(\.id))
        surfaceWindowController.cursorOverrides = [:]
    }

    func isShellMenuHidden(_ shell: InstalledShell) -> Bool {
        hiddenShells.contains(shell.id)
    }

    private func menuShell(for key: String) -> InstalledShell? {
        guard key.hasPrefix("currentghost.shelllist"), key.hasSuffix(".menu") else { return nil }
        let selector = key.dropFirst("currentghost.shelllist".count).dropLast(5)
        if selector == ".current" {
            return menuShells.first { $0.id == currentMenuShell }
        }
        if selector.hasPrefix(".index("), selector.hasSuffix(")"), let i = Int(selector.dropFirst(7).dropLast()), menuShells.indices.contains(i) {
            return menuShells[i]
        }
        guard selector.first == "(", selector.last == ")" else { return nil }
        let name = selector.dropFirst().dropLast()
        return menuShells.first { $0.name.lowercased() == name || $0.directory.path.lowercased() == name }
    }

    func runtimePropertyValue(for property: String) -> String? {
        if let value = soundPropertyValue(for: property) {
            return value
        }
        let key = property.lowercased()
        if let shell = menuShell(for: key) {
            return isShellMenuHidden(shell) ? "hidden" : ""
        }
        if let cursor = Self.cursorRole(key) {
            return surfaceWindowController.cursorOverrides[cursor] ?? ""
        }
        if key == "currentghost.seriko.zorder" {
            return surfaceWindowController.zOrderGroups.map { $0.map(String.init).joined(separator: ",") }.joined(separator: ";")
        }
        if key == "currentghost.status" {
            return executionStatus
        }
        if key == "currentghost.seriko.sticky-window" {
            return surfaceWindowController.stickyWindowGroups.map { $0.map(String.init).joined(separator: ",") }.joined(separator: ";")
        }
        let balloonPrefix = "currentghost.balloon.scope("
        if key.hasPrefix(balloonPrefix), let end = key.firstIndex(of: ")"),
           let scope = Int(key[key.index(key.startIndex, offsetBy: balloonPrefix.count) ..< end]), scope >= 0,
           let size = balloonValidSize(scope: scope)
        {
            switch key[key.index(after: end)...] {
            case ".validwidth": return String(Int(size.width))
            case ".validheight": return String(Int(size.height))
            default: break
            }
        }
        guard let (scope, field) = Self.scopeProperty(key) else { return nil }
        switch field {
        case "rect":
            guard let frame = surfaceWindowController.windowFrame(for: scope),
                  let top = geometryProvider.mainScreen?.frame.maxY
            else { return nil }
            return "\(Int(frame.minX)),\(Int(top - frame.maxY)),\(Int(frame.maxX)),\(Int(top - frame.minY))"
        case "surface.num": return surfaceWindowController.surfaceID(for: scope).map(String.init)
        case "animation.num": return surfaceWindowController.runningAnimationIDs(for: scope).map(String.init).joined(separator: ",")
        case "seriko.defaultsurface": return surfaceWindowController.defaultSurfaceID(for: scope).map(String.init)
        default: return nil
        }
    }

    private static func cursorRole(_ key: String) -> String? {
        switch key {
        case "currentghost.mousecursor": "finger"
        case "currentghost.mousecursor.arrow": "arrow"
        case "currentghost.mousecursor.hand": "hand"
        default: nil
        }
    }

    @discardableResult
    func setRuntimeProperty(_ value: String, for property: String) throws -> Bool {
        let key = property.lowercased()
        if let shell = menuShell(for: key) {
            guard value.isEmpty || value.lowercased() == "hidden" else { throw PropertySystemError.readOnlyProperty(property) }
            if value.isEmpty {
                hiddenShells.remove(shell.id)
            } else {
                hiddenShells.insert(shell.id)
            }
            return true
        }
        if let role = Self.cursorRole(key) {
            guard value.isEmpty || ["system:arrow", "system:cross", "system:no", "system:hand", "system:grip", "system:finger", "system:text", "system:move", "system:help"].contains(value.lowercased()) else { throw PropertySystemError.readOnlyProperty(property) }
            surfaceWindowController.cursorOverrides[role] = value.isEmpty ? nil : value
            return true
        }
        if key == "currentghost.seriko.zorder" {
            try surfaceWindowController.replaceSurfaceOrder(value)
            return true
        }
        if try soundPlayer.setProperty(value, for: property) {
            return true
        }
        if key == "currentghost.seriko.sticky-window" {
            let groups = value.split(separator: ";").compactMap { group -> [Int]? in
                let fields = group.split(separator: ",", omittingEmptySubsequences: false)
                let scopes = fields.compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
                return scopes.count == fields.count ? scopes : nil
            }
            surfaceWindowController.replaceStickyWindowGroups(groups)
            return true
        }
        guard let (scope, field) = Self.scopeProperty(key) else { return false }
        switch field {
        case "surface.num":
            guard let id = Int(value) else { throw PropertySystemError.readOnlyProperty(property) }
            try surfaceWindowController.changeSurface(scope: scope, to: id)
        case "animation.num":
            let fields = value.split(separator: ",", omittingEmptySubsequences: false)
            let ids = fields.compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            guard ids.count == fields.count, ids.allSatisfy({ $0 >= 0 }) else { throw PropertySystemError.readOnlyProperty(property) }
            for id in ids {
                surfaceWindowController.playAnimation(id: id, scope: scope)
            }
        case "seriko.defaultsurface":
            guard let id = Int(value), id >= 0 else { throw PropertySystemError.readOnlyProperty(property) }
            surfaceWindowController.setDefaultSurfaceID(id, scope: scope)
        default: return false
        }
        return true
    }

    private static func scopeProperty(_ property: String) -> (Int, String)? {
        let prefix = "currentghost.scope("
        guard property.hasPrefix(prefix), let end = property.firstIndex(of: ")"),
              let scope = Int(property[property.index(property.startIndex, offsetBy: prefix.count) ..< end]), scope >= 0 else { return nil }
        let suffix = property[property.index(after: end)...]
        guard suffix.hasPrefix(".") else { return nil }
        return (scope, String(suffix.dropFirst()))
    }
}
