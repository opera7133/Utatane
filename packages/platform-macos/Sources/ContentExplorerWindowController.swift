import AppKit
import Observation
import SwiftUI
import UtataneContentValidator

public enum ContentExplorerKind: String, CaseIterable, Identifiable, Sendable {
    case ghost
    case shell
    case balloon
    case headline
    case plugin

    public var id: String {
        rawValue
    }

    public var title: String {
        switch self {
        case .ghost: "ゴースト"
        case .shell: "シェル"
        case .balloon: "バルーン"
        case .headline: "ヘッドライン"
        case .plugin: "プラグイン"
        }
    }

    var systemImage: String {
        switch self {
        case .ghost: "person.crop.rectangle.stack"
        case .shell: "person.crop.artframe"
        case .balloon: "bubble.left.and.bubble.right"
        case .headline: "newspaper"
        case .plugin: "puzzlepiece.extension"
        }
    }
}

public struct ContentExplorerEntry: Identifiable, Sendable, Equatable {
    public let kind: ContentExplorerKind
    public let name: String
    public let detail: String?
    public let sourceName: String?
    public let directory: URL
    public let parentDirectory: URL?
    public let readmeURL: URL?
    public let websiteURL: URL?
    public let updateURL: URL?
    public let removalContainer: URL?
    public let isActive: Bool
    public let canActivate: Bool
    public let canUpdate: Bool
    public let resolvesUpdateURLDynamically: Bool
    public let missingModuleNames: [String]

    public var id: String {
        Self.identifier(kind: kind, directory: directory)
    }

    static func identifier(kind: ContentExplorerKind, directory: URL) -> String {
        "\(kind.rawValue):\(directory.standardizedFileURL.path)"
    }

    public init(
        kind: ContentExplorerKind,
        name: String,
        detail: String? = nil,
        sourceName: String? = nil,
        directory: URL,
        parentDirectory: URL? = nil,
        readmeURL: URL? = nil,
        websiteURL: URL? = nil,
        updateURL: URL? = nil,
        removalContainer: URL? = nil,
        isActive: Bool = false,
        canActivate: Bool = true,
        canUpdate: Bool = true,
        resolvesUpdateURLDynamically: Bool = false,
        missingModuleNames: [String] = []
    ) {
        self.kind = kind
        self.name = name
        self.detail = detail
        self.sourceName = sourceName
        self.directory = directory
        self.parentDirectory = parentDirectory
        self.readmeURL = readmeURL
        self.websiteURL = websiteURL
        self.updateURL = updateURL
        self.removalContainer = removalContainer
        self.isActive = isActive
        self.canActivate = canActivate
        self.canUpdate = canUpdate
        self.resolvesUpdateURLDynamically = resolvesUpdateURLDynamically
        self.missingModuleNames = missingModuleNames
    }

    var activationTitle: String {
        switch kind {
        case .ghost: "起動"
        case .shell, .balloon: "切り替え"
        case .headline, .plugin: "実行"
        }
    }

    public var hasUpdateAction: Bool {
        updateURL != nil || resolvesUpdateURLDynamically
    }

    var hasBatchAction: Bool {
        hasUpdateAction || !missingModuleNames.isEmpty || removalContainer != nil
    }
}

@MainActor
@Observable
final class ContentExplorerModel {
    var entries: [ContentExplorerEntry] = []
    var selectedKind: ContentExplorerKind = .ghost
    var searchText = ""
    var favoritesOnly = false
    private let defaults: UserDefaults
    private static let favoritesKey = "dev.utatane.explorer.favorites"
    private(set) var favorites: Set<String>

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        favorites = Set(defaults.stringArray(forKey: Self.favoritesKey) ?? [])
    }

    func toggleFavorite(_ entry: ContentExplorerEntry) {
        if !favorites.insert(entry.id).inserted {
            favorites.remove(entry.id)
        }
        defaults.set(favorites.sorted(), forKey: Self.favoritesKey)
        if favoritesOnly {
            selection.formIntersection(favorites)
        }
    }

    var selection: Set<String> = []
    var checkedIDs: Set<String> = []
    var updateStatus: String?
    var isUpdating = false
    var validatingEntryIDs: Set<String> = []
    var validationReports: [String: ContentValidationReport] = [:]
    var onActivate: (@MainActor @Sendable (ContentExplorerEntry) -> Void)?
    var onInstallModules: (@MainActor @Sendable (ContentExplorerEntry) -> Void)?
    var onInstallModulesForEntries: (@MainActor @Sendable ([ContentExplorerEntry]) -> Void)?
    var onCheckUpdate: (@MainActor @Sendable (ContentExplorerEntry) -> Void)?
    var onUpdate: (@MainActor @Sendable (ContentExplorerEntry) -> Void)?
    var onCheckUpdates: (@MainActor @Sendable ([ContentExplorerEntry]) -> Void)?
    var onUpdateEntries: (@MainActor @Sendable ([ContentExplorerEntry]) -> Void)?
    var onRepairEntries: (@MainActor @Sendable ([ContentExplorerEntry]) -> Void)?
    var onCancelUpdate: (@MainActor @Sendable () -> Void)?
    var onRemove: (@MainActor @Sendable (ContentExplorerEntry) -> Void)?
    var onRemoveEntries: (@MainActor @Sendable ([ContentExplorerEntry]) -> Void)?

    var filteredEntries: [ContentExplorerEntry] {
        entries.filter { entry in
            guard entry.kind == selectedKind, !favoritesOnly || favorites.contains(entry.id) else { return false }
            guard !searchText.isEmpty else { return true }
            let query = searchText.lowercased()
            return entry.name.lowercased().contains(query)
                || (entry.detail?.lowercased().contains(query) ?? false)
                || (entry.sourceName?.lowercased().contains(query) ?? false)
                || entry.directory.lastPathComponent.lowercased().contains(query)
        }
    }

    var selectedEntry: ContentExplorerEntry? {
        guard selection.count == 1, let selectedID = selection.first else { return nil }
        return entries.first { $0.id == selectedID }
    }

    var selectedEntries: [ContentExplorerEntry] {
        filteredEntries.filter { selection.contains($0.id) }
    }

    var visibleBatchEntries: [ContentExplorerEntry] {
        filteredEntries.filter(\.hasBatchAction)
    }

    var checkedBatchEntries: [ContentExplorerEntry] {
        visibleBatchEntries.filter { checkedIDs.contains($0.id) }
    }

    func validate(_ entry: ContentExplorerEntry) {
        guard entry.kind == .ghost, !validatingEntryIDs.contains(entry.id) else { return }
        validatingEntryIDs.insert(entry.id)
        Task { @MainActor in
            let report = await Task.detached {
                ContentValidator().validate(ghostRoot: entry.directory)
            }.value
            validationReports[entry.id] = report
            validatingEntryIDs.remove(entry.id)
        }
    }

    func update(
        entries: [ContentExplorerEntry],
        preferredKind: ContentExplorerKind? = nil
    ) {
        self.entries = entries
        if let preferredKind {
            selectedKind = preferredKind
        }
        if !entries.contains(where: { $0.kind == selectedKind }),
           let availableKind = ContentExplorerKind.allCases.first(where: { kind in
               entries.contains { $0.kind == kind }
           })
        {
            selectedKind = availableKind
        }
        let validIDs = Set(entries.map(\.id))
        selection.formIntersection(validIDs)
        if !favorites.isSubset(of: validIDs) {
            favorites.formIntersection(validIDs)
            defaults.set(favorites.sorted(), forKey: Self.favoritesKey)
        }
        checkedIDs.formIntersection(Set(entries.filter(\.hasBatchAction).map(\.id)))
        if selectedEntries.isEmpty {
            selection = Set(filteredEntries.first.map { [$0.id] } ?? [])
        }
    }
}

@MainActor
public final class ContentExplorerWindowController: NSObject, NSWindowDelegate {
    static let initialContentSize = NSSize(width: 1120, height: 720)
    static let minimumContentSize = NSSize(width: 760, height: 500)

    private let model = ContentExplorerModel()
    private var window: NSWindow?

    public var isVisible: Bool {
        window?.isVisible == true
    }

    var contentSize: NSSize? {
        window?.contentView?.bounds.size
    }

    override public init() {
        super.init()
    }

    public func show(
        entries: [ContentExplorerEntry],
        preferredKind: ContentExplorerKind? = nil,
        onActivate: @escaping @MainActor @Sendable (ContentExplorerEntry) -> Void,
        onInstallModules: (@MainActor @Sendable (ContentExplorerEntry) -> Void)? = nil,
        onCheckUpdate: @escaping @MainActor @Sendable (ContentExplorerEntry) -> Void,
        onUpdate: @escaping @MainActor @Sendable (ContentExplorerEntry) -> Void,
        onCheckUpdates: (@MainActor @Sendable ([ContentExplorerEntry]) -> Void)? = nil,
        onUpdateEntries: (@MainActor @Sendable ([ContentExplorerEntry]) -> Void)? = nil,
        onRepairEntries: (@MainActor @Sendable ([ContentExplorerEntry]) -> Void)? = nil,
        onCancelUpdate: (@MainActor @Sendable () -> Void)? = nil,
        onInstallModulesForEntries: (@MainActor @Sendable ([ContentExplorerEntry]) -> Void)? = nil,
        onRemoveEntries: (@MainActor @Sendable ([ContentExplorerEntry]) -> Void)? = nil,
        onRemove: @escaping @MainActor @Sendable (ContentExplorerEntry) -> Void
    ) {
        model.onActivate = onActivate
        model.onInstallModules = onInstallModules
        model.onInstallModulesForEntries = onInstallModulesForEntries
        model.onCheckUpdate = onCheckUpdate
        model.onUpdate = onUpdate
        model.onCheckUpdates = onCheckUpdates
        model.onUpdateEntries = onUpdateEntries
        model.onRepairEntries = onRepairEntries
        model.onCancelUpdate = onCancelUpdate
        model.onRemove = onRemove
        model.onRemoveEntries = onRemoveEntries
        model.update(entries: entries, preferredKind: preferredKind)
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApplication.shared.activate(ignoringOtherApps: true)
            return
        }

        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: Self.initialContentSize),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        panel.title = "エクスプローラ"
        let hostingController = NSHostingController(rootView: ContentExplorerView(model: model))
        hostingController.sizingOptions = []
        panel.contentViewController = hostingController
        panel.isReleasedWhenClosed = false
        panel.contentMinSize = Self.minimumContentSize
        panel.setContentSize(Self.initialContentSize)
        panel.delegate = self
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
        window = panel
    }

    public func update(entries: [ContentExplorerEntry]) {
        guard window != nil else { return }
        model.update(entries: entries)
    }

    public func setUpdateState(isUpdating: Bool, status: String? = nil) {
        model.isUpdating = isUpdating
        model.updateStatus = status
    }

    public func close() {
        window?.close()
    }

    public func windowWillClose(_: Notification) {
        window = nil
    }
}

private struct ContentExplorerView: View {
    let model: ContentExplorerModel

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("種類", selection: $model.selectedKind) {
                    ForEach(ContentExplorerKind.allCases) { kind in
                        Label(kind.title, systemImage: kind.systemImage).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: model.selectedKind) { _, _ in
                    model.selection = Set(model.filteredEntries.first.map { [$0.id] } ?? [])
                }

                Toggle(isOn: $model.favoritesOnly) {
                    Label("お気に入りのみ", systemImage: "heart.fill")
                }
                .toggleStyle(.button)
                .labelStyle(.iconOnly)
                .onChange(of: model.favoritesOnly) { _, enabled in
                    if enabled {
                        model.selection.formIntersection(model.favorites)
                    }
                }
                TextField("検索", text: $model.searchText)
                    .onExitCommand { model.searchText = "" }
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 150, maxWidth: 230)
                    .onChange(of: model.searchText) { _, _ in
                        if model.selectedEntries.isEmpty {
                            model.selection = Set(model.filteredEntries.first.map { [$0.id] } ?? [])
                        }
                    }
            }
            .padding(12)

            Divider()

            if model.isUpdating || !model.visibleBatchEntries.isEmpty {
                batchControls
                Divider()
            }

            HSplitView {
                Group {
                    if model.filteredEntries.isEmpty {
                        ContentUnavailableView.search(text: model.searchText)
                    } else {
                        List(model.filteredEntries, selection: $model.selection) { entry in
                            HStack(spacing: 8) {
                                Toggle(isOn: Binding(
                                    get: { model.checkedIDs.contains(entry.id) },
                                    set: { enabled in
                                        if enabled {
                                            model.checkedIDs.insert(entry.id)
                                        } else {
                                            model.checkedIDs.remove(entry.id)
                                        }
                                    }
                                )) { Text(entry.name) }
                                    .toggleStyle(.checkbox)
                                    .labelsHidden()
                                    .disabled(!entry.hasBatchAction || model.isUpdating)
                                Button { model.toggleFavorite(entry) } label: {
                                    Image(systemName: model.favorites.contains(entry.id) ? "heart.fill" : "heart")
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("お気に入り")
                                Image(systemName: entry.kind.systemImage)
                                    .foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.name)
                                    if let detail = entry.detail, !detail.isEmpty {
                                        Text(detail)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    if let sourceName = entry.sourceName, !sourceName.isEmpty {
                                        Text(sourceName)
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                    if !entry.missingModuleNames.isEmpty {
                                        Label("モジュール未導入", systemImage: "exclamationmark.triangle")
                                            .font(.caption2)
                                            .foregroundStyle(.orange)
                                    }
                                }
                                Spacer()
                                if entry.isActive {
                                    Text("使用中")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .tag(entry.id)
                        }
                    }
                }
                .frame(minWidth: 310)

                detailView(model.selectedEntries)
                    .frame(minWidth: 300, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var batchControls: some View {
        let visible = model.visibleBatchEntries
        let checked = model.checkedBatchEntries
        let selected = model.selectedEntries.filter(\.hasBatchAction)
        let visibleIDs = Set(visible.map(\.id))
        return HStack(spacing: 10) {
            Text("チェックした項目（表示中）")
            Text(checked.count, format: .number)
            Spacer()
            if model.isUpdating {
                if let updateStatus = model.updateStatus {
                    Text(updateStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Button("中止") { model.onCancelUpdate?() }
            } else {
                Menu("一括操作") {
                    Button("表示中の対象をすべてチェック") { model.checkedIDs.formUnion(visibleIDs) }
                        .disabled(checked.count == visible.count)
                    Button("表示中のチェックを解除") { model.checkedIDs.subtract(visibleIDs) }
                        .disabled(checked.isEmpty)
                    Divider()
                    Menu("チェックした項目（表示中）") { batchActions(checked) }
                        .disabled(checked.isEmpty)
                    Menu("表示中の全項目") { batchActions(visible) }
                    Menu("選択した行") { batchActions(selected) }
                        .disabled(selected.isEmpty)
                }
                .fixedSize()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func batchActions(_ entries: [ContentExplorerEntry]) -> some View {
        let checks = entries.filter(\.hasUpdateAction)
        let updates = checks.filter(\.canUpdate)
        let missing = entries.filter { !$0.missingModuleNames.isEmpty }
        let removable = entries.filter { $0.removalContainer != nil }
        return Group {
            Button("更新を確認") { model.onCheckUpdates?(checks) }
                .disabled(checks.isEmpty || model.onCheckUpdates == nil)
            Button("一括更新") { model.onUpdateEntries?(updates) }
                .disabled(updates.isEmpty || model.onUpdateEntries == nil)
            Button("一括修復") { model.onRepairEntries?(updates) }
                .disabled(updates.isEmpty || model.onRepairEntries == nil)
            Button("一括削除…", role: .destructive) { model.onRemoveEntries?(removable) }
                .disabled(removable.isEmpty || model.onRemoveEntries == nil)
            if let install = model.onInstallModulesForEntries, !missing.isEmpty {
                Button("必要なモジュールをまとめて導入…") { install(missing) }
            }
        }
    }

    @ViewBuilder
    private func detailView(_ entries: [ContentExplorerEntry]) -> some View {
        if entries.count == 1, let entry = entries.first {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: entry.kind.systemImage)
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.name)
                            .font(.title2.weight(.semibold))
                        Text(entry.kind.title)
                            .foregroundStyle(.secondary)
                    }
                }

                if let detail = entry.detail, !detail.isEmpty {
                    LabeledContent("詳細", value: detail)
                }
                if let sourceName = entry.sourceName, !sourceName.isEmpty {
                    LabeledContent("読み込み元", value: sourceName)
                }
                LabeledContent("フォルダ", value: entry.directory.path)

                if entry.kind == .ghost {
                    if !entry.missingModuleNames.isEmpty {
                        GroupBox("必要なモジュール") {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(entry.missingModuleNames.joined(separator: "、"))
                                Text("起動前に導入するか、利用できる場合はWineで起動できる。")
                                    .font(.caption).foregroundStyle(.secondary)
                                Button("導入方法を確認…") { model.onInstallModules?(entry) }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    validationView(entry)
                }

                Spacer()

                HStack {
                    if entry.removalContainer != nil {
                        Button("削除…", role: .destructive) {
                            model.onRemove?(entry)
                        }
                    }
                    Button("Finderで表示") {
                        NSWorkspace.shared.activateFileViewerSelecting([entry.directory])
                    }
                    if let readmeURL = entry.readmeURL {
                        Button("README") {
                            NSWorkspace.shared.open(readmeURL)
                        }
                    }
                    if let websiteURL = entry.websiteURL {
                        Button("配布元") {
                            NSWorkspace.shared.open(websiteURL)
                        }
                    }
                    if entry.kind == .ghost {
                        Button(
                            model.validationReports[entry.id] == nil
                                ? String(localized: "互換性を検査")
                                : String(localized: "再検査")
                        ) {
                            model.validate(entry)
                        }
                        .disabled(model.validatingEntryIDs.contains(entry.id))
                    }
                    Spacer()
                    if entry.hasUpdateAction {
                        Menu("更新") {
                            Button("更新を確認") {
                                model.onCheckUpdate?(entry)
                            }
                            Button("更新を実行") {
                                model.onUpdate?(entry)
                            }
                            .disabled(!entry.canUpdate)
                        }
                        .disabled(model.isUpdating)
                    }
                    Button(entry.activationTitle) {
                        model.onActivate?(entry)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!entry.canActivate || entry.isActive)
                }
            }
            .padding(20)
        } else if entries.count > 1 {
            ContentUnavailableView(
                "\(entries.count)項目を選択中",
                systemImage: "checklist",
                description: Text("上の一括操作から確認、更新、修復、削除ができる。")
            )
        } else {
            ContentUnavailableView(
                "項目を選んで",
                systemImage: "sidebar.left",
                description: Text("一覧からコンテンツを選ぶと詳細を表示する。")
            )
        }
    }

    @ViewBuilder
    private func validationView(_ entry: ContentExplorerEntry) -> some View {
        if model.validatingEntryIDs.contains(entry.id) {
            HStack {
                ProgressView().controlSize(.small)
                Text("互換性を検査中…").foregroundStyle(.secondary)
            }
        } else if let report = model.validationReports[entry.id] {
            GroupBox("互換性診断") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("エラー \(report.errorCount)件、警告 \(report.warningCount)件")
                        .font(.headline)
                    if report.diagnostics.isEmpty {
                        Label("既知の問題は見つからなかった", systemImage: "checkmark.circle")
                            .foregroundStyle(.green)
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 8) {
                                ForEach(Array(report.diagnostics.enumerated()), id: \.offset) { _, diagnostic in
                                    HStack(alignment: .top, spacing: 8) {
                                        Image(systemName: diagnostic.severity == .error
                                            ? "xmark.octagon.fill"
                                            : "exclamationmark.triangle.fill")
                                            .foregroundStyle(diagnostic.severity == .error ? .red : .orange)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(diagnostic.message)
                                            Text(diagnostic.line.map { "\(diagnostic.path):\($0)" } ?? diagnostic.path)
                                                .font(.caption.monospaced())
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                        .frame(maxHeight: 180)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
