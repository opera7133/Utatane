import Foundation
import UtataneNetwork
import UtataneSakuraScript

enum SSTPRequestRouting {
    static func script(in request: SSTPRequest, sakuraName: String, keroName: String) -> String? {
        var defaultScript: String?
        var pendingNames: [String]?
        for header in request.headers {
            if header.name.caseInsensitiveCompare("IfGhost") == .orderedSame {
                pendingNames = header.value.split(separator: ",", omittingEmptySubsequences: false)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
            } else if header.name.caseInsensitiveCompare("Script") == .orderedSame {
                guard let names = pendingNames else {
                    defaultScript = header.value
                    continue
                }
                pendingNames = nil
                let matches = names.first?.caseInsensitiveCompare(sakuraName) == .orderedSame
                    && (names.count < 2 || names[1].caseInsensitiveCompare(keroName) == .orderedSame)
                if matches {
                    return header.value
                }
            }
        }
        return defaultScript
    }

    static func command(_ command: String, request: SSTPRequest) -> (name: String, parameters: [String]) {
        if let open = command.firstIndex(of: "["), command.hasSuffix("]") {
            let name = String(command[..<open])
            let parameters = command[command.index(after: open) ..< command.index(before: command.endIndex)]

            return (name, SakuraScriptParser().splitArguments(String(parameters)))
        }
        let parameters = (0 ..< 256).compactMap { request.value(for: "Reference\($0)") }
        return (command, parameters)
    }

    static func option(_ name: String, in parameters: [String]) -> String? {
        let prefix = "\(name)="
        return parameters.first(where: { $0.lowercased().hasPrefix(prefix) }).map {
            String($0.dropFirst(prefix.count))
        }
    }
}
