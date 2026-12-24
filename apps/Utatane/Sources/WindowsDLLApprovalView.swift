import AppKit
import SwiftUI
import UtataneWindowsShiori

struct WindowsDLLApprovalView: View {
    let grants: [WindowsDLLApproval]
    let changes: [[String]]

    static func confirm(_ grant: WindowsDLLApproval) -> Bool {
        let alert = NSAlert()
        configure(alert, grants: [grant])
        alert.addButton(withTitle: String(localized: "キャンセル")).keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: String(localized: "Windows版を許可して使う")).keyEquivalent = ""
        alert.window.defaultButtonCell = nil
        return alert.runModal() == .alertSecondButtonReturn
    }

    static func configure(_ alert: NSAlert, grants: [WindowsDLLApproval]) {
        let count = grants.reduce(0) { $0 + 1 + ($1.includesLua54 ? 1 : 0) + $1.luaExtensionNames.count }
        alert.messageText = count == 1
            ? String(localized: "Windows版DLLを実行しますか？")
            : String(localized: "\(count)件のWindows版DLLを実行しますか？")
        alert.informativeText = String(localized: "配布元と内容を信頼できる場合だけ許可してください。")
        let saved = ContentRoot.windowsDLLApprovals
        let changes = grants.map { grant in
            saved.entries.first { $0.id == grant.id }.map { grant.changedFiles(since: $0) } ?? []
        }
        let view = NSHostingView(rootView: WindowsDLLApprovalView(grants: grants, changes: changes))
        view.setFrameSize(view.fittingSize)
        alert.accessoryView = view
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Keep the warnings in view even when several ghosts need approval.
            ViewThatFits(in: .vertical) {
                files
                ScrollView { files }
            }
            .frame(maxHeight: grants.contains { !$0.luaExtensionNames.isEmpty } || changes.contains { !$0.isEmpty } ? 200 : 112)
            .padding(10)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))

            Label("あなたと同じ権限で動作（OSのサンドボックスなし）", systemImage: "exclamationmark.shield")
            Label("DLLと、栞・プラグインが取り込む辞書やスクリプトなどの配布ファイルを照合し、変更時に再確認します。", systemImage: "doc.text.magnifyingglass")
            Label("許可は設定の「SHIORI」でいつでも取り消せます。", systemImage: "gearshape")
        }
        .font(.callout)
        .frame(width: 336, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var files: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(grants.indices, id: \.self) { index in
                let grant = grants[index]
                let relative = grant.path.components(separatedBy: "/ghost/master/").last ?? grant.path
                if index > 0 {
                    Divider()
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: grant.ghostName).fontWeight(.semibold)
                    Text(verbatim: "\(grant.role.rawValue) · \(relative)").textSelection(.enabled)
                    if !changes[index].isEmpty {
                        Text("前回の許可から変更された配布ファイル").font(.caption)
                        Text(verbatim: changes[index].joined(separator: "\n")).textSelection(.enabled)
                    }
                    if grant.includesLua54 {
                        Text(verbatim: "Lua · lua54.dll").textSelection(.enabled)
                        ForEach(grant.luaExtensionNames, id: \.self) { name in
                            Text(verbatim: "Lua · " + name).textSelection(.enabled)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}
