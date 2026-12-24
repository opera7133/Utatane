import AppKit
import SwiftUI
import UtataneNetwork

@MainActor
enum HTTPUpdatePermissions {
    static let preferenceKey = "network.approvedHTTPUpdateOrigins"
    static let updater = ContentNetworkUpdater(approveHTTP: { origin in
        approve(origin, defaults: .standard) {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = String(localized: "この配布元からのHTTP更新を許可しますか？")
            alert.informativeText = origin + "\n\n" + String(localized: "HTTPでは通信中に更新ファイルが改ざんされるおそれがあります。この配布元のすべてのコンテンツに適用されます。設定の「ネットワーク」で取り消せます。")
            alert.addButton(withTitle: String(localized: "キャンセル"))
            alert.addButton(withTitle: String(localized: "HTTP更新を許可"))
            return alert.runModal() == .alertSecondButtonReturn
        }
    })
    static let job = ContentUpdateJob(updater: updater)

    static func origins(_ data: Data?) -> [String] {
        guard let data else { return [] }
        return (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }

    static func approve(_ origin: String, defaults: UserDefaults, confirm: () -> Bool) -> Bool {
        if origins(defaults.data(forKey: preferenceKey)).contains(origin) {
            return true
        }
        guard confirm() else { return false }
        var approved = Set(origins(defaults.data(forKey: preferenceKey)))
        approved.insert(origin)
        defaults.set(try? JSONEncoder().encode(approved.sorted()), forKey: preferenceKey)
        return true
    }
}

struct HTTPUpdatePermissionList: View {
    @AppStorage(HTTPUpdatePermissions.preferenceKey) private var saved = Data()

    var body: some View {
        let origins = HTTPUpdatePermissions.origins(saved)
        ForEach(origins, id: \.self) { origin in
            HStack {
                Text(verbatim: origin).textSelection(.enabled)
                Spacer()
                Button("許可を取り消す") {
                    saved = (try? JSONEncoder().encode(origins.filter { $0 != origin })) ?? Data()
                }
            }
        }
    }
}
