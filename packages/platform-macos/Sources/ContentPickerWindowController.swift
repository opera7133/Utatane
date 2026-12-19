import AppKit
import SwiftUI

@MainActor
public final class ContentPickerWindowController: NSObject, NSWindowDelegate {
    public struct Entry: Identifiable, Sendable {
        public let id: URL
        public let name: String

        let isPrevious: Bool
        let isFavorite: Bool
        let detail: String?

        public init(id: URL, name: String, isPrevious: Bool = false, isFavorite: Bool = false, detail: String? = nil) {
            self.isPrevious = isPrevious
            self.isFavorite = isFavorite
            self.detail = detail
            self.id = id
            self.name = name
        }
    }

    public static func startupEntries(_ entries: [Entry], previous: URL?, defaults: UserDefaults = .standard) -> [Entry] {
        let favorites = ContentExplorerModel(defaults: defaults).favorites
        let counts = Dictionary(grouping: entries, by: \.name)
        return entries.map { entry in
            Entry(id: entry.id, name: entry.name, isPrevious: entry.id == previous,
                  isFavorite: favorites.contains(ContentExplorerEntry.identifier(kind: .ghost, directory: entry.id)),
                  detail: (counts[entry.name]?.count ?? 0) > 1 ? entry.id.path : nil)
        }.sorted { lhs, rhs in
            if lhs.isPrevious != rhs.isPrevious {
                return lhs.isPrevious
            }
            return lhs.isFavorite && !rhs.isFavorite
        }
    }

    private var window: NSWindow?

    override public init() {
        super.init()
    }

    public func show(
        title: String,
        entries: [Entry],
        selectedID: URL?,
        actionTitle: String,
        allowsCancel: Bool = true,
        onSelect: @escaping @MainActor @Sendable (URL) -> Void
    ) {
        window?.close()
        let picker = ContentPickerView(
            title: title,
            entries: entries,
            selectedID: selectedID,
            actionTitle: actionTitle,
            allowsCancel: allowsCancel,
            onSelect: { [weak self] id in
                self?.window?.close()
                onSelect(id)
            },
            onCancel: { [weak self] in self?.window?.close() }
        )
        let styleMask: NSWindow.StyleMask = allowsCancel
            ? [.titled, .closable]
            : [.titled]
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 360),
            styleMask: styleMask,
            backing: .buffered,
            defer: false
        )
        panel.title = title
        panel.contentViewController = NSHostingController(rootView: picker)
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
        window = panel
    }

    public func windowWillClose(_: Notification) {
        window = nil
    }
}

private struct ContentPickerView: View {
    let title: String
    let entries: [ContentPickerWindowController.Entry]
    @State private var selection: URL?
    let actionTitle: String
    let allowsCancel: Bool
    let onSelect: (URL) -> Void
    let onCancel: () -> Void

    init(
        title: String,
        entries: [ContentPickerWindowController.Entry],
        selectedID: URL?,
        actionTitle: String,
        allowsCancel: Bool,
        onSelect: @escaping (URL) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.title = title
        self.entries = entries
        _selection = State(initialValue: selectedID)
        self.actionTitle = actionTitle
        self.allowsCancel = allowsCancel
        self.onSelect = onSelect
        self.onCancel = onCancel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .font(.title2.weight(.semibold))
            List(entries, selection: $selection) { entry in
                HStack {
                    VStack(alignment: .leading) {
                        Text(entry.name)
                        if let detail = entry.detail {
                            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(detail)
                        }
                    }
                    Spacer()
                    if entry.isPrevious {
                        Text("前回起動").font(.caption).foregroundStyle(.secondary)
                    }
                    if entry.isFavorite {
                        Image(systemName: "heart.fill").foregroundStyle(.pink).accessibilityLabel("お気に入り")
                    }
                }
                .tag(entry.id)
            }
            HStack {
                if allowsCancel {
                    Button(String(localized: "キャンセル"), action: onCancel)
                        .keyboardShortcut(.cancelAction)
                }
                Spacer()
                Button(actionTitle) {
                    guard let selection else { return }
                    onSelect(selection)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selection == nil)
            }
        }
        .padding(20)
        .frame(width: 420, height: 360)
    }
}
