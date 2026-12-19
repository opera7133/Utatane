import Foundation
import UtataneCore

public enum PropertyLists {
    public struct Plugin {
        let id: String
        let name: String
        let path: String
        public init(id: String, name: String, path: String) {
            self.id = id; self.name = name; self.path = path
        }
    }

    public static func values(recent: [RecentContentItem], plugins: [Plugin], usage: [GhostUsageRow]) -> [String: String] {
        var result = [String: String]()
        func add(_ list: String, _ index: Int, _ keys: [String], _ fields: [String: String]) {
            for prefix in [list + ".index(\(index))"] + keys.filter({ !$0.isEmpty }).map({ list + "(" + $0.lowercased() + ")" }) {
                for (key, value) in fields where result[prefix + "." + key] == nil {
                    result[prefix + "." + key] = value
                }
            }
        }
        result["pluginlist.count"] = String(plugins.count)
        for (i, plugin) in plugins.enumerated() {
            add("pluginlist", i, [plugin.id, plugin.name, plugin.path], ["name": plugin.name, "path": plugin.path, "index": String(i), "id": plugin.id])
        }
        for kind in RecentContentKind.allCases {
            let items = recent.filter { $0.kind == kind }
            let list = "history." + kind.rawValue
            result[list + ".count"] = String(items.count)
            for (i, item) in items.enumerated() {
                let path = kind == .plugin ? plugins.first(where: { $0.id == item.identifier })?.path ?? "" : item.identifier
                add(list, i, [item.identifier, item.name, path], ["name": item.name, "path": path, "index": String(i)])
            }
        }
        for (i, row) in usage.enumerated() {
            let id = row.identity
            var fields = ["name": id.name, "sakuraname": id.sakuraName, "keroname": id.keroName]
            for (suffix, boots, seconds, percent) in [("", row.boots, row.seconds, row.percent), ("weekly", row.weeklyBoots, row.weeklySeconds, row.weeklyPercent), ("monthly", row.monthlyBoots, row.monthlySeconds, row.monthlyPercent)] {
                fields["boottime" + suffix] = String(boots)
                fields["bootminute" + suffix] = String(Int(seconds / 60))
                fields["percent" + suffix] = String(percent)
            }
            add("rateofuselist", i, [id.name], fields)
        }
        return result
    }
}
