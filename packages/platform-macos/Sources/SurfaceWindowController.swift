import AppKit
import UtataneCore
import UtataneSakuraScript
import UtataneShell

func automaticSurfaceFitScale(imageSize: NSSize, visibleSize: NSSize?) -> CGFloat {
    guard let visibleSize, imageSize.width > 0, imageSize.height > 0,
          visibleSize.width > 0, visibleSize.height > 0
    else { return 1 }
    return min(
        1,
        visibleSize.width * 0.9 / imageSize.width,
        visibleSize.height * 0.75 / imageSize.height
    )
}

func automaticAnimationRandomDenominator(components: Set<String>, parameter: Int?) -> Int? {
    if components.contains("sometimes") {
        return 2
    }
    if components.contains("rarely") {
        return 4
    }
    if components.contains("random") {
        return max(parameter ?? 1, 1)
    }
    return nil
}

public struct DressupChange: Sendable, Equatable {
    public let scope: Int
    public let group: ShellBindGroup
    public let enabled: Bool
}

public struct DressupInfo: Sendable, Equatable {
    public let scope: Int
    public let group: ShellBindGroup
    public let enabled: Bool
    public let options: ShellBindOptions
}

public enum SurfaceDesktopAlignment: Sendable, Equatable {
    case top
    case bottom
    case left
    case right
    case free
    case defaultValue
}

public struct SERIKOInspectorSnapshot: Identifiable, Sendable, Equatable {
    public let scope: Int
    public let surfaceID: Int
    public let currentAnimationID: Int?
    public let persistentAnimationIDs: [Int]
    public let pausedAnimationIDs: [Int]
    public let animationOffsets: [Int: SurfacePoint]
    public let isAnimating: Bool
    public let isRepaintLocked: Bool
    public let isMovementLocked: Bool
    public let alpha: Double
    public let scaleX: Double
    public let scaleY: Double

    public var id: Int {
        scope
    }
}

@MainActor
public final class SurfaceWindowController {
    private var characters: [Int: CharacterSurfaceController] = [:]
    private var shell: ShellDefinition?
    private let positionStore: WindowPositionStore
    private let dressupSelectionStore: DressupSelectionStore
    private let geometryProvider: any PresentationGeometryProviding
    private let presentationHost: any PresentationHosting
    private let interactionHoverDelay: TimeInterval
    private var defaultSurfaceIDs: [Int: Int] = [:]
    private(set) var zOrderGroups: [[Int]] = []
    var cursorOverrides: [String: String] = [:] {
        didSet { for character in characters.values {
            character.cursorOverrides = cursorOverrides
        }}
    }

    func replaceSurfaceOrder(_ value: String) throws {
        var seen = Set<Int>()
        var groups = [[Int]]()
        for group in value.split(separator: ";") {
            let fields = group.split(separator: ",", omittingEmptySubsequences: false)
            let scopes = fields.compactMap { Int($0) }
            guard scopes.count >= 2, fields.count == scopes.count, scopes.allSatisfy({ $0 >= 0 && seen.insert($0).inserted }) else { throw PropertySystemError.readOnlyProperty("currentghost.seriko.zorder") }
            groups.append(scopes)
        }
        zOrderGroups = groups
        applyZOrder()
    }

    private var renderingBatchID: UUID?

    func beginRenderingBatch() -> UUID {
        let id = UUID()
        renderingBatchID = id
        for character in characters.values {
            character.setRenderingBatched(true)
        }
        return id
    }

    func endRenderingBatch(_ id: UUID) {
        guard renderingBatchID == id else { return }
        renderingBatchID = nil
        for character in characters.values {
            character.setRenderingBatched(false)
        }
        for character in characters.values {
            character.startPresentedOverlayTimers()
        }
    }

    private var enabledBindGroups: [Int: Set<Int>] = [:]
    private var isSuspended = false
    private var presentationHidden = false
    private var startupPresentationHidden = false

    private var displayScale: CGFloat = 1
    private var automaticallyFitsLargeSurfaces = true
    private var locksToDesktopBottom = true
    private var keepsOnScreen = true
    private var stayOnTop = true
    private var stickyGroups: [Set<Int>] = []
    private var osuwariTasks: [Int: Task<Void, Never>] = [:]
    private var scriptMoves: [Int: ScriptMove] = [:]
    private var scriptMoveGeneration = UUID()
    private var collisionMode = (enabled: false, showsNames: true)
    private var displayHandoverTracker = DisplayHandoverTracker()

    public var isCollisionModeEnabled: Bool {
        collisionMode.enabled
    }

    public var showsCollisionNames: Bool {
        collisionMode.showsNames
    }

    public var onMouseClick: (@MainActor (Int, String?) -> Void)?
    public var onMouseEvent: (@MainActor (GhostMouseEvent) -> Void)?
    public var onMouseGesture: (@MainActor (GhostMouseGestureEvent) -> Void)?
    public var onSurfaceChange: (@MainActor (Int, Int?, Int) -> Void)?
    public var onWindowMove: (@MainActor (Int, NSPoint) -> Void)?
    public var onScriptMoveFrame: (@MainActor (_ finalFrame: Bool) -> Void)?
    public var onDisplayHandover: (@MainActor (DisplayHandoverEvent) -> Void)?
    var onPresentationMove: (@MainActor (Int, NSPoint, PresentationItemMoveReason) -> Void)?
    public var onNarDrop: (@MainActor (Int, [URL]) -> Void)?
    public var onFileDropping: (@MainActor (Int, [URL]) -> Void)?
    public var onFileDrop: (@MainActor (Int, [URL]) -> Void)?
    public var onURLDropping: (@MainActor (Int, URL) -> Void)?
    public var onURLDrop: (@MainActor (Int, URL) -> Void)?
    public var onTextDrop: (@MainActor (Int, String) -> Void)?
    public var contextMenuAppearance: (@MainActor () -> SurfaceMenuAppearance?)?
    public var prepareContextMenu: (@MainActor () async -> Void)?
    public var contextMenuItems: (@MainActor (Int) -> [SurfaceContextMenuItem])?
    public var onUserDressupChange: (@MainActor ([DressupChange]) -> Void)?

    public init(
        positionStore: WindowPositionStore = WindowPositionStore(),
        dressupSelectionStore: DressupSelectionStore = DressupSelectionStore(),
        geometryProvider: any PresentationGeometryProviding = SystemPresentationGeometryProvider()
    ) {
        self.positionStore = positionStore
        self.dressupSelectionStore = dressupSelectionStore
        self.geometryProvider = geometryProvider
        presentationHost = DesktopPresentationHost(geometryProvider: geometryProvider)
        interactionHoverDelay = 1
    }

    public init(
        positionStore: WindowPositionStore = WindowPositionStore(),
        dressupSelectionStore: DressupSelectionStore = DressupSelectionStore(),
        presentationSession: GhostPresentationSession
    ) {
        self.positionStore = positionStore
        self.dressupSelectionStore = dressupSelectionStore
        geometryProvider = presentationSession.geometryProvider
        presentationHost = presentationSession.presentationHost
        interactionHoverDelay = 1
    }

    init(
        positionStore: WindowPositionStore = WindowPositionStore(),
        dressupSelectionStore: DressupSelectionStore = DressupSelectionStore(),
        presentationHost: any PresentationHosting
    ) {
        self.positionStore = positionStore
        self.dressupSelectionStore = dressupSelectionStore
        geometryProvider = presentationHost.geometryProvider
        self.presentationHost = presentationHost
        interactionHoverDelay = 1
    }

    init(
        positionStore: WindowPositionStore = WindowPositionStore(),
        dressupSelectionStore: DressupSelectionStore = DressupSelectionStore(),
        geometryProvider: any PresentationGeometryProviding = SystemPresentationGeometryProvider(),
        interactionHoverDelay: TimeInterval
    ) {
        self.positionStore = positionStore
        self.dressupSelectionStore = dressupSelectionStore
        self.geometryProvider = geometryProvider
        presentationHost = DesktopPresentationHost(geometryProvider: geometryProvider)
        self.interactionHoverDelay = interactionHoverDelay
    }

    deinit {
        MainActor.assumeIsolated {
            for task in osuwariTasks.values {
                task.cancel()
            }
            for move in scriptMoves.values {
                move.task?.cancel()
            }
            for character in characters.values {
                character.discard()
            }
        }
    }

    public func setStayOnTop(_ stayOnTop: Bool) {
        self.stayOnTop = stayOnTop
        for character in characters.values {
            character.setStayOnTop(stayOnTop)
        }
    }

    public func setCollisionMode(_ enabled: Bool, showsNames: Bool = true) {
        collisionMode = (enabled, showsNames)
        for character in characters.values {
            character.setCollisionMode(enabled, showsNames: showsNames)
        }
    }

    public func setPositionContentID(_ contentID: URL?) {
        positionStore.setContentID(contentID)
        dressupSelectionStore.setContentID(contentID)
    }

    /// Cache suspension is independent of fullscreen/startup visibility.
    func cachedRegionBytes(scope: Int) -> Int {
        characters[scope]?.cachedRegionBytes ?? 0
    }

    func cachedImageCount(scope: Int) -> Int {
        characters[scope]?.cachedImageCount ?? 0
    }

    public func setSuspended(_ suspended: Bool) {
        isSuspended = suspended
        for character in characters.values {
            character.setSuspended(suspended)
        }
    }

    public func setPresentationHidden(_ hidden: Bool) {
        presentationHidden = hidden
        if ProcessInfo.processInfo.environment["UTATANE_NIJIGENERATE_DIAGNOSTICS"] != nil {
            NSLog(
                "Utatane nijigenerate visibility request: source=presentation hidden=%d startupHidden=%d effectiveHidden=%d",
                hidden,
                startupPresentationHidden,
                hidden || startupPresentationHidden
            )
        }
        for character in characters.values {
            character.setPresentationHidden(hidden || startupPresentationHidden)
        }
        if !hidden {
            applyZOrder()
        }
    }

    public func setStartupPresentationHidden(_ hidden: Bool) {
        startupPresentationHidden = hidden
        if ProcessInfo.processInfo.environment["UTATANE_NIJIGENERATE_DIAGNOSTICS"] != nil {
            NSLog(
                "Utatane nijigenerate visibility request: source=startup hidden=%d presentationHidden=%d effectiveHidden=%d",
                hidden,
                presentationHidden,
                hidden || presentationHidden
            )
        }
        setPresentationHidden(presentationHidden)
    }

    public func setDisplayScale(_ scale: Double) {
        displayScale = CGFloat(min(max(scale, 0.5), 2))
        for character in characters.values {
            character.setDisplayScale(displayScale)
        }
    }

    @discardableResult
    public func setNijigenerateParameter(
        _ name: String,
        valueX: Double,
        valueY: Double = 0,
        scope: Int = 0
    ) -> Bool {
        characters[scope]?.setNijigenerateParameter(name, valueX: valueX, valueY: valueY) ?? false
    }

    public func setAutomaticallyFitsLargeSurfaces(_ enabled: Bool) {
        automaticallyFitsLargeSurfaces = enabled
        for character in characters.values {
            character.setAutomaticallyFitsLargeSurfaces(enabled)
        }
    }

    public func dressupContextMenuItem(title: String) -> SurfaceContextMenuItem? {
        let infos = dressupInfo().filter { info in
            shell?.hiddenBindMenuScopes.contains(info.scope) != true
        }
        guard !infos.isEmpty else { return nil }
        let grouped = Dictionary(grouping: infos) { "\($0.scope)\u{0}\($0.group.category)" }
        let categories = grouped.values.sorted {
            ($0.first?.scope ?? 0, $0.first?.group.category ?? "")
                < ($1.first?.scope ?? 0, $1.first?.group.category ?? "")
        }.map { categoryInfos in
            let category = categoryInfos.first?.group.category ?? ""
            let scope = categoryInfos.first?.scope ?? 0
            var remaining = Dictionary(uniqueKeysWithValues: categoryInfos.map { ($0.group.id, $0) })
            var orderedInfos: [(DressupInfo?, String?)] = []
            var lastWasSeparator = false
            for menuItem in shell?.bindMenuItems[scope] ?? [] {
                switch menuItem {
                case let .group(id, title):
                    guard let info = remaining.removeValue(forKey: id), info.group.category == category else {
                        continue
                    }
                    orderedInfos.append((info, title))
                    lastWasSeparator = false
                case .separator:
                    guard !orderedInfos.isEmpty, !lastWasSeparator else { continue }
                    orderedInfos.append((nil, nil))
                    lastWasSeparator = true
                }
            }
            if lastWasSeparator {
                orderedInfos.removeLast()
            }
            orderedInfos.append(contentsOf: remaining.values.sorted { $0.group.id < $1.group.id }.map { ($0, nil) })
            let items = orderedInfos.map { info, title -> SurfaceContextMenuItem in
                guard let info else { return .separator }
                let selectedCount = categoryInfos.count(where: \.enabled)
                return SurfaceContextMenuItem.action(
                    title: title ?? info.group.part,
                    isSelected: info.enabled,
                    isEnabled: !(info.enabled && info.options.mustSelect && selectedCount == 1),
                    handler: { [weak self] in
                        guard let self else { return }
                        let changes = changeBind(
                            scope: info.scope,
                            category: info.group.category,
                            part: info.group.part,
                            enabled: nil
                        )
                        if !changes.isEmpty {
                            onUserDressupChange?(changes)
                        }
                    }
                )
            }
            return SurfaceContextMenuItem.submenu(title: category, items: items)
        }
        return .submenu(title: title, items: categories)
    }

    @discardableResult
    public func showDressupExplorer(scope: Int = 0) -> Bool {
        guard case let .submenu(_, categories)? = dressupContextMenuItem(title: "") else {
            return false
        }
        let menu = SurfaceContextMenuBuilder().build(from: categories)
        return (characters[scope] ?? characters.values.first)?.popUp(menu: menu) ?? false
    }

    public func setPlacement(locksToDesktopBottom: Bool, keepsOnScreen: Bool) {
        self.locksToDesktopBottom = locksToDesktopBottom
        self.keepsOnScreen = keepsOnScreen
        for character in characters.values {
            character.setPlacement(
                locksToDesktopBottom: locksToDesktopBottom,
                keepsOnScreen: keepsOnScreen
            )
        }
    }

    public func setDesktopAlignment(_ alignment: SurfaceDesktopAlignment, scope: Int) {
        osuwariTasks.removeValue(forKey: scope)?.cancel()
        characters[scope]?.setFollowingWindow(false)
        if alignment == .defaultValue, let shell {
            characters[scope]?.setDesktopAlignment(desktopAlignment(for: scope, in: shell))
        } else {
            characters[scope]?.setDesktopAlignment(alignment)
        }
    }

    func startOsuwari(options: [String], scope: Int) {
        let placement = OsuwariPlacement(options: options)
        setDesktopAlignment(.free, scope: scope)
        characterController(for: scope).setFollowingWindow(true)
        for key in scriptMoves.compactMap({ $0.value.scopes.contains(scope) ? $0.key : nil }) {
            cancelScriptMove(scope: key)
        }
        osuwariTasks[scope] = Task { [weak self] in
            var previousWindow: CGWindowID?
            while !Task.isCancelled {
                if let self {
                    updateOsuwari(placement, scope: scope, previousWindow: &previousWindow)
                } else {
                    return
                }
                do { try await Task.sleep(for: .milliseconds(placement.interval)) } catch { return }
            }
        }
    }

    private func updateOsuwari(_ placement: OsuwariPlacement, scope: Int, previousWindow: inout CGWindowID?) {
        if isSuspended || geometryProvider.coordinateSpace != .desktop {
            return
        }
        guard let frame = characters[scope]?.visibleWindowFrame else { return }
        let followers = stickyMoveScopes(for: scope)
        guard followers.min() == scope else { return }
        let screens = geometryProvider.screens
        guard let primary = geometryProvider.mainScreen else { return }
        let window = placement.window(primaryTop: primary.frame.maxY, previousID: previousWindow)
        previousWindow = window?.id
        let reference = window?.frame ?? frame
        let screen = screens.max { lhs, rhs in
            let left = lhs.frame.intersection(reference), right = rhs.frame.intersection(reference)
            let leftArea = left.isNull ? 0 : left.width * left.height
            let rightArea = right.isNull ? 0 : right.width * right.height
            return leftArea < rightArea
        } ?? primary
        let origin = placement.origin(size: frame.size, target: window?.frame, screen: screen, screens: screens)
        if origin != frame.origin {
            setScriptMoveOrigin(origin, scope: scope, followers: followers.subtracting([scope]))
        }
    }

    private func stopOsuwari() {
        for task in osuwariTasks.values {
            task.cancel()
        }
        osuwariTasks.removeAll()
        for character in characters.values {
            character.setFollowingWindow(false)
        }
    }

    public var windowFrame: NSRect? {
        windowFrame(for: 0)
    }

    public var visibleScopes: [Int] {
        characters.compactMap { scope, character in
            character.visibleWindowFrame == nil ? nil : scope
        }.sorted()
    }

    func isImageAnimationEnabled(for scope: Int = 0) -> Bool {
        characters[scope]?.isImageAnimationEnabled ?? false
    }

    public func windowFrame(for scope: Int) -> NSRect? {
        characters[scope]?.windowFrame
    }

    public var layoutPresetPositions: [Int: CGPoint] {
        characters.compactMapValues { $0.windowFrame?.origin }
    }

    public func restoreLayoutPresetPositions(_ positions: [Int: CGPoint]) {
        for (scope, origin) in positions {
            guard let character = characters[scope], let frame = character.windowFrame,
                  origin.x.isFinite, origin.y.isFinite
            else { continue }
            let visible = geometryProvider.visibleFrames
            let target = visible.first { $0.intersects(CGRect(origin: origin, size: frame.size)) } ?? visible.first
            let constrained: CGPoint = if let target {
                CGPoint(
                    x: min(max(origin.x, target.minX), max(target.minX, target.maxX - frame.width)),
                    y: min(max(origin.y, target.minY), max(target.minY, target.maxY - frame.height))
                )
            } else {
                origin
            }
            character.setOrigin(constrained)
            positionStore.save(
                constrained,
                for: .surface,
                scope: scope,
                coordinateSpace: geometryProvider.coordinateSpace,
                anchorOffset: character.basePositionOffset
            )
        }
    }

    public func defaultSurfaceID(for scope: Int) -> Int? {
        defaultSurfaceIDs[scope]
    }

    public func setDefaultSurfaceID(_ id: Int, scope: Int) {
        defaultSurfaceIDs[scope] = id
    }

    public func hasAnimation(_ identifier: String, scope: Int) -> Bool {
        characters[scope]?.hasAnimation(identifier) ?? false
    }

    public func hasSurface(_ identifier: String, scope: Int) -> Bool {
        guard let shell, let id = shell.resolveSurface(identifier, scope: scope) else { return false }
        return shell.surfaces[id] != nil || (try? ShellLoader().loadSurface(id: id, from: shell.directory)) != nil
    }

    public func runningAnimationIDs(for scope: Int) -> [Int] {
        characters[scope]?.runningAnimationIDs ?? []
    }

    public var stickyWindowGroups: [[Int]] {
        stickyGroups.map { $0.sorted() }
    }

    public func replaceStickyWindowGroups(_ groups: [[Int]]) {
        var used: Set<Int> = []
        stickyGroups = groups.compactMap { group in
            let scopes = Set(group)
            guard scopes.count >= 2, scopes.allSatisfy({ $0 >= 0 }), used.isDisjoint(with: scopes) else { return nil }
            used.formUnion(scopes)
            return scopes
        }
    }

    public func surfaceID(for scope: Int) -> Int? {
        characters[scope]?.currentSurfaceID
    }

    public var serikoInspectorSnapshots: [SERIKOInspectorSnapshot] {
        characters.keys.sorted().compactMap { characters[$0]?.serikoInspectorSnapshot }
    }

    public var windowNumbers: [Int] {
        characters.keys.sorted().compactMap { characters[$0]?.windowNumber }
    }

    public func displayHandoverInitializationEvents() -> [DisplayHandoverEvent] {
        visibleScopes.compactMap { scope in
            guard let frame = windowFrame(for: scope) else { return nil }
            return displayHandoverTracker.initialize(
                scope: scope,
                windowFrame: frame,
                screens: geometryProvider.screens
            )
        }
    }

    public func renderedImage(for scope: Int = 0) -> NSImage? {
        characters[scope]?.renderedImage
    }

    public func speechHistoryThumbnailPNGData(for scope: Int) -> Data? {
        characters[scope]?.speechHistoryThumbnailPNGData
    }

    /// Reuse the static compositor without showing a window or starting a ghost.
    public static func dumpOffline(shell: ShellDefinition, scope: Int = 0, surfaces: String, to directory: URL) throws -> Int {
        let controller = SurfaceWindowController()
        controller.shell = shell
        let character = controller.characterController(for: scope)
        character.prepareOffline(shell)
        return try controller.dumpSurfaceImages(to: directory, scope: scope, surfaceList: surfaces)
    }

    public func dumpSurfaceImages(
        to directory: URL,
        scope: Int,
        surfaceList: String?,
        prefix: String = "surface",
        cropsFromZero: Bool = false,
        animationID: String? = nil
    ) throws -> Int {
        guard let shell, let character = characters[scope] else { return 0 }
        guard !prefix.isEmpty,
              prefix != ".", prefix != "..",
              !prefix.contains("/"), !prefix.contains("\\"), !prefix.contains(":")
        else { throw CocoaError(.fileWriteInvalidFileName) }
        let ids = dumpSurfaceIDs(surfaceList, shell: shell, currentSurfaceID: character.currentSurfaceID ?? 0)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var count = 0
        for id in ids {
            guard let image = try? character.dumpImage(surfaceID: id, cropsFromZero: cropsFromZero),
                  let tiffData = image.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: tiffData),
                  let pngData = bitmap.representation(using: NSBitmapImageRep.FileType.png, properties: [:])
            else { continue }
            try pngData.write(
                to: directory.appending(path: "\(prefix)\(id).png"),
                options: Data.WritingOptions.atomic
            )
            count += 1
            if let animationID {
                count += try character.dumpAnimationFrames(surfaceID: id, identifier: animationID, cropsFromZero: cropsFromZero) { frame, image in
                    guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
                          let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
                    try png.write(to: directory.appending(path: String(format: "%@%d_%04d.png", prefix, id, frame)), options: .atomic)
                }
            }
        }
        return count
    }

    private func dumpSurfaceIDs(
        _ selector: String?,
        shell: ShellDefinition,
        currentSurfaceID: Int
    ) -> [Int] {
        guard let selector, !selector.isEmpty else { return [currentSurfaceID] }
        if selector.caseInsensitiveCompare("__system_surface_defined__") == .orderedSame {
            return shell.surfaces.keys.sorted()
        }
        if selector.caseInsensitiveCompare("__system_surface_all__") == .orderedSame {
            let fileIDs = (try? FileManager.default.contentsOfDirectory(
                at: shell.directory,
                includingPropertiesForKeys: nil
            ))?.compactMap { url -> Int? in
                let name = url.deletingPathExtension().lastPathComponent.lowercased()
                guard name.hasPrefix("surface") else { return nil }
                return Int(name.dropFirst("surface".count))
            } ?? []
            return Set(shell.surfaces.keys).union(fileIDs).sorted()
        }

        var included = Set<Int>()
        var excluded = Set<Int>()
        for rawPart in selector.split(separator: ",", omittingEmptySubsequences: true) {
            var part = rawPart.trimmingCharacters(in: .whitespaces)
            let isExcluded = part.hasPrefix("!")
            if isExcluded {
                part.removeFirst()
            }
            if part.lowercased().hasPrefix("surface") {
                part.removeFirst("surface".count)
            }
            let bounds = part.split(separator: "-", omittingEmptySubsequences: false)
            let ids: [Int] = if bounds.count == 1, let id = Int(bounds[0]) {
                [id]
            } else if bounds.count == 2, let start = Int(bounds[0]), let end = Int(bounds[1]) {
                start <= end ? Array(start ... end) : Array(end ... start)
            } else {
                []
            }
            if isExcluded {
                excluded.formUnion(ids)
            } else {
                included.formUnion(ids)
            }
        }
        return included.subtracting(excluded).sorted()
    }

    public func balloonOffset(for scope: Int) -> NSPoint {
        characters[scope]?.balloonOffset ?? .zero
    }

    public func show(shell: ShellDefinition, surfaceID: Int) throws {
        try show(shell: shell, scope: 0, surfaceID: surfaceID)
    }

    public struct ReloadPresentation {
        fileprivate let surfaces: [Int: Int]
        fileprivate let bindings: [Int: Set<Int>]
        fileprivate let zOrderGroups: [[Int]]
    }

    public func captureReloadPresentation() -> ReloadPresentation {
        ReloadPresentation(
            surfaces: characters.compactMapValues { $0.visibleWindowFrame == nil ? -1 : $0.currentSurfaceID },
            bindings: enabledBindGroups,
            zOrderGroups: zOrderGroups
        )
    }

    public func show(shell: ShellDefinition, defaultSurfaceIDs: [Int: Int], restoring presentation: ReloadPresentation? = nil) throws {
        stopOsuwari()
        hideAll()
        self.shell = shell
        stickyGroups = shell.stickyWindowScopes.isEmpty ? [] : [Set(shell.stickyWindowScopes)]
        self.defaultSurfaceIDs = defaultSurfaceIDs
        zOrderGroups = presentation?.zOrderGroups ?? []
        enabledBindGroups = presentation?.bindings
            ?? dressupSelectionStore.restore(for: shell)
            ?? shell.defaultBindGroups

        let surfaces = defaultSurfaceIDs.merging(presentation?.surfaces ?? [:]) { _, restored in restored }
        for scope in characters.keys.filter({ surfaces[$0] == nil }) {
            characters.removeValue(forKey: scope)?.discard()
        }
        for (scope, surfaceID) in surfaces.sorted(by: { $0.key < $1.key }) {
            do {
                let character = characterController(for: scope)
                character.setDesktopAlignment(osuwariTasks[scope] == nil ? desktopAlignment(for: scope, in: shell) : .free)
                character.setPresentationHidden(presentationHidden || startupPresentationHidden)
                character.setBindGroups(enabledBindGroups[scope] ?? [], redraw: false)
                try character.show(shell: shell, surfaceID: surfaceID < 0 ? (defaultSurfaceIDs[scope] ?? 0) : surfaceID)
                if surfaceID < 0 {
                    try character.changeSurface(to: surfaceID)
                }
                character.setPresentationHidden(presentationHidden || startupPresentationHidden)
                placeInitialWindow(for: scope)
            } catch where scope != 0 {
                characters.removeValue(forKey: scope)?.discard()
            }
        }
        if !shell.zOrder.isEmpty {
            setZOrder(shell.zOrder.map(String.init))
        }
        applyZOrder()
    }

    public func show(shell: ShellDefinition, scope: Int, surfaceID: Int) throws {
        self.shell = shell
        defaultSurfaceIDs[scope] = defaultSurfaceIDs[scope] ?? surfaceID
        if enabledBindGroups[scope] == nil {
            enabledBindGroups[scope] = dressupSelectionStore.restore(for: shell)?[scope]
                ?? shell.defaultBindGroups[scope]
                ?? []
        }
        let character = characterController(for: scope)
        character.setDesktopAlignment(osuwariTasks[scope] == nil ? desktopAlignment(for: scope, in: shell) : .free)
        character.setBindGroups(enabledBindGroups[scope] ?? [], redraw: false)
        try character.show(shell: shell, surfaceID: surfaceID)
        placeInitialWindow(for: scope)
        applyZOrder()
    }

    public func playAnimation(
        id: Int,
        scope: Int = 0,
        minimumFrameDurationMilliseconds: Int = 0
    ) {
        characters[scope]?.playAnimation(
            id: id,
            minimumFrameDurationMilliseconds: minimumFrameDurationMilliseconds
        )
    }

    public func playAnimationAndWait(
        id: Int,
        scope: Int = 0,
        minimumFrameDurationMilliseconds: Int = 0
    ) async {
        await characters[scope]?.playAnimationAndWait(
            id: id,
            minimumFrameDurationMilliseconds: minimumFrameDurationMilliseconds
        )
    }

    public func playAnimation(identifier: String, scope: Int = 0, owner: String? = nil) {
        characters[scope]?.playAnimation(identifier: identifier, owner: owner)
    }

    /// Remove timed effects from a finished display event, preserving static UI layers.
    public func stopTransientAnimations(owner: String) {
        for character in characters.values {
            character.stopTransientAnimations(owner: owner)
        }
    }

    @discardableResult
    public func playTalkAnimation(scope: Int = 0) -> Bool {
        characters[scope]?.playTalkAnimation() ?? false
    }

    @discardableResult
    public func playIntervalAnimation(_ interval: String, scope: Int = 0) -> Bool {
        characters[scope]?.playIntervalAnimation(interval) ?? false
    }

    public func playIntervalAnimationAndWait(_ interval: String, scope: Int = 0) async {
        await characters[scope]?.playIntervalAnimationAndWait(interval)
    }

    public func playAnimationAndWait(identifier: String, scope: Int = 0) async {
        await characters[scope]?.playAnimationAndWait(identifier: identifier)
    }

    public func stopAnimation(id: Int, scope: Int = 0) {
        characters[scope]?.stopAnimation(id: id)
    }

    public func pauseAnimation(id: Int, scope: Int = 0) {
        characters[scope]?.pauseAnimation(id: id)
    }

    public func resumeAnimation(id: Int, scope: Int = 0) {
        characters[scope]?.resumeAnimation(id: id)
    }

    public func waitForAnimation(id: Int, scope: Int = 0) async {
        await characters[scope]?.waitForAnimation(id: id)
    }

    public func stopAnimation(identifier: String, scope: Int = 0) {
        characters[scope]?.stopAnimation(identifier: identifier)
    }

    public func pauseAnimation(identifier: String, scope: Int = 0) {
        characters[scope]?.pauseAnimation(identifier: identifier)
    }

    public func resumeAnimation(identifier: String, scope: Int = 0) {
        characters[scope]?.resumeAnimation(identifier: identifier)
    }

    public func waitForAnimation(identifier: String, scope: Int = 0) async {
        await characters[scope]?.waitForAnimation(identifier: identifier)
    }

    public func setAnimationOffset(identifier: String, x: Int, y: Int, scope: Int = 0) {
        characters[scope]?.setAnimationOffset(identifier: identifier, x: x, y: y)
    }

    public func addAnimation(_ addition: SakuraScriptAnimationAddition, scope: Int = 0) {
        characters[scope]?.addScriptAnimation(addition)
    }

    public func setRepaintLocked(_ locked: Bool, scope: Int) {
        characters[scope]?.setRepaintLocked(locked)
    }

    public func setAlpha(
        _ alpha: Double?,
        scope: Int,
        durationMilliseconds: Int = 0
    ) async {
        await characters[scope]?.setAlpha(
            alpha.map { CGFloat($0) },
            durationMilliseconds: durationMilliseconds
        )
    }

    func alpha(for scope: Int) -> Double? {
        characters[scope].map { Double($0.surfaceAlpha) }
    }

    func dragPosition(for scope: Int) -> SurfaceDragPosition? {
        characters[scope]?.dragFeedback.position
    }

    public func setRuntimeScale(
        horizontal: Double,
        vertical: Double,
        scope: Int,
        durationMilliseconds: Int = 0
    ) async {
        await characters[scope]?.setRuntimeScale(
            horizontal: CGFloat(horizontal),
            vertical: CGFloat(vertical),
            durationMilliseconds: durationMilliseconds
        )
    }

    public func runtimeScale(for scope: Int) -> NSSize? {
        characters[scope].map {
            NSSize(width: $0.runtimeScaleX, height: $0.runtimeScaleY)
        }
    }

    public func moveSurface(
        scope: Int = 0,
        x: Int?,
        y: Int?,
        time: Int,
        isAsync: Bool,
        options: [String] = [],
        onCompletion: (@MainActor (String, [String]) async -> Void)? = nil
    ) async {
        if isAsync, options.first?.lowercased() == "cancel" {
            cancelScriptMove(scope: scope)
            return
        }
        let eventID = options.last(where: {
            let option = $0.lowercased()
            return option.hasPrefix("--event=") || option.hasPrefix("--async=")
        }).map { String($0.dropFirst(8)) } ?? ""
        guard let character = characters[scope], let currentFrame = character.windowFrame else {
            await reportScriptMove(
                scope: scope, eventID: eventID, completed: false, target: nil, frame: nil, elapsed: 0, send: onCompletion
            )
            return
        }
        let targetOrigin: NSPoint
        let anchorsToScope: Bool
        if options.isEmpty {
            // Native callers use presentation coordinates directly.
            targetOrigin = NSPoint(x: x.map(CGFloat.init) ?? currentFrame.minX,
                                   y: y.map(CGFloat.init) ?? currentFrame.minY)
            anchorsToScope = false
        } else {
            guard let move = scriptMoveOrigin(scope: scope, x: x, y: y, options: options) else { return }
            targetOrigin = move.origin
            anchorsToScope = move.anchorsToScope
        }
        character.setScriptRelativePlacement(anchorsToScope)

        let ignoresSticky = options.contains { $0.lowercased() == "--option=ignore-sticky-window" }
        let scopes = ignoresSticky ? Set([scope]) : stickyMoveScopes(for: scope)
        for movingScope in Array(scriptMoves.keys) {
            if let move = scriptMoves[movingScope], !move.scopes.isDisjoint(with: scopes) {
                cancelScriptMove(scope: movingScope)
            }
        }
        if time <= 0 || currentFrame.origin == targetOrigin {
            setScriptMoveOrigin(targetOrigin, scope: scope, followers: scopes.subtracting([scope]))
            await reportScriptMove(
                scope: scope, eventID: eventID, completed: true, target: targetOrigin,
                frame: character.windowFrame, elapsed: 0, send: onCompletion
            )
            return
        }
        let move = ScriptMove(
            scopes: scopes, eventID: eventID,
            forcesLayoutEvents: options.contains { $0.lowercased() == "--option=force-overlap-events" }
        )
        let easing = ScriptMoveEasing(options: options)
        let followers = scopes.subtracting([scope])
        let generation = scriptMoveGeneration
        let task = Task { @MainActor [weak self] in
            defer { move.task = nil }
            while !Task.isCancelled, let self, let character = characters[scope], character.windowFrame != nil {
                let fraction = min(1, move.elapsedMilliseconds / Double(time))
                let progress = easing.progress(at: fraction)
                setScriptMoveOrigin(NSPoint(
                    x: currentFrame.minX + (targetOrigin.x - currentFrame.minX) * progress,
                    y: currentFrame.minY + (targetOrigin.y - currentFrame.minY) * progress
                ), scope: scope, followers: followers)
                onScriptMoveFrame?(fraction >= 1)
                if fraction >= 1 {
                    move.completed = true
                    break
                }
                do { try await Task.sleep(for: .milliseconds(16)) } catch { break }
            }
            guard let self, scriptMoveGeneration == generation else { return }
            if scriptMoves[scope] === move {
                scriptMoves.removeValue(forKey: scope)
            }
            guard !eventID.isEmpty, let onCompletion else { return }
            let frame = move.cancellationTime == nil ? characters[scope]?.windowFrame : move.cancellationFrame
            let elapsed = move.cancellationTime ?? Int(move.elapsedMilliseconds)
            // A canceled motion still reports its outcome to the owning ghost.
            await Task { @MainActor in
                guard scriptMoveGeneration == generation else { return }
                await reportScriptMove(
                    scope: scope, eventID: eventID, completed: move.completed, target: targetOrigin,
                    frame: frame, elapsed: elapsed, send: onCompletion
                )
            }.value
        }
        move.task = task
        scriptMoves[scope] = move
        if !isAsync {
            await task.value
        }
    }

    private func cancelScriptMove(scope: Int) {
        guard let move = scriptMoves[scope], move.cancellationTime == nil else { return }
        move.cancellationFrame = characters[scope]?.windowFrame
        move.cancellationTime = Int(move.elapsedMilliseconds)
        move.task?.cancel()
    }

    private func reportScriptMove(
        scope: Int, eventID: String, completed: Bool, target: NSPoint?, frame: NSRect?, elapsed: Int,
        send: (@MainActor (String, [String]) async -> Void)?
    ) async {
        guard !eventID.isEmpty, let send else { return }
        let primary = geometryProvider.mainScreen?.frame
        let x = frame.map { String(Int($0.minX - (primary?.minX ?? 0))) } ?? ""
        let y = frame.flatMap { rect in primary.map { String(Int($0.maxY - rect.maxY)) } } ?? ""
        let dx = completed ? "0" : frame.flatMap { rect in target.map { String(Int($0.x - rect.minX)) } } ?? ""
        let dy = completed ? "0" : frame.flatMap { rect in target.map { String(Int(rect.minY - $0.y)) } } ?? ""
        await send(eventID.hasPrefix("On") ? eventID : "OnMoveComplete", [
            eventID, String(scope), completed ? "complete" : "canceled", x, y, dx, dy, String(elapsed)
        ])
    }

    private func stickyMoveScopes(for scope: Int) -> Set<Int> {
        var scopes: Set<Int> = [scope]
        var previous: Set<Int> = []
        while scopes != previous {
            previous = scopes
            for group in stickyGroups where !group.isDisjoint(with: scopes) {
                scopes.formUnion(group)
            }
        }
        return scopes
    }

    private func setScriptMoveOrigin(_ origin: NSPoint, scope: Int, followers: Set<Int>) {
        guard let character = characters[scope], let old = character.windowFrame else { return }
        character.setOrigin(origin)
        guard let updated = character.windowFrame else { return }
        let delta = NSPoint(x: updated.minX - old.minX, y: updated.minY - old.minY)
        for follower in followers {
            characters[follower]?.moveBy(delta: delta, reason: .programmatic)
        }
    }

    var activeScriptMoveScopes: Set<Int> {
        Set(scriptMoves.keys.filter { scriptMoves[$0]?.task?.isCancelled == false })
    }

    public var scriptMoveEventIDsByScope: [Int: String] {
        var result: [Int: String] = [:]
        for move in scriptMoves.values where move.task?.isCancelled == false {
            for scope in move.scopes {
                result[scope] = move.eventID
            }
        }
        return result
    }

    public var forcesScriptMoveLayoutEvents: Bool {
        scriptMoves.values.contains { $0.forcesLayoutEvents && $0.task?.isCancelled == false }
    }

    public func windowLayoutEntry(
        for scope: Int, ownerID: String, characterName: String, visibleScreenFrames: [CGRect]
    ) -> WindowLayoutEntry? {
        guard let frame = characters[scope]?.overlapBounds else { return nil }
        return WindowLayoutEntry(
            ownerID: ownerID,
            characterName: characterName,
            scope: scope,
            frame: frame,
            visibleScreenFrames: visibleScreenFrames,
            detectionRatio: shell?.overlapRatios.ratio(for: scope) ?? 80
        )
    }

    private func scriptMoveOrigin(scope: Int, x: Int?, y: Int?, options: [String]) -> (origin: NSPoint, anchorsToScope: Bool)? {
        guard let character = characters[scope], let frame = character.windowFrame else { return nil }
        let positional = options.filter { !$0.hasPrefix("--") }
        func option(_ name: String, position: Int) -> String? {
            let prefix = "--\(name)="
            if let value = options.last(where: { $0.lowercased().hasPrefix(prefix) }) {
                return String(value.dropFirst(prefix.count)).lowercased()
            }
            return positional.indices.contains(position) ? positional[position].lowercased() : nil
        }
        let base = option("base", position: 3) ?? "screen"
        let baseFrame: NSRect
        let basePoint: NSPoint?
        if let baseScope = Int(base), let other = characters[baseScope], let otherFrame = other.windowFrame {
            baseFrame = otherFrame
            basePoint = other.basePositionOffset
        } else if base == "me" {
            baseFrame = frame
            basePoint = character.basePositionOffset
        } else if ["screen", "primaryscreen", "global"].contains(base) {
            let screen = base == "screen"
                ? geometryProvider.screens.first(where: { $0.frame.contains(NSPoint(x: frame.midX, y: frame.midY)) })
                ?? geometryProvider.mainScreen
                : geometryProvider.mainScreen
            guard let screen else { return nil }
            baseFrame = screen.frame
            basePoint = nil
        } else {
            return nil
        }
        func anchor(_ name: String, in rect: NSRect, base: NSPoint?) -> NSPoint? {
            let components = name.split(separator: ".")
            guard components.count == 2 else { return nil }
            let anchorX: CGFloat? = switch components[0] {
            case "left": rect.minX
            case "right": rect.maxX
            case "center": rect.midX
            case "base": base.map { rect.minX + $0.x }
            default: nil
            }
            let anchorY: CGFloat? = switch components[1] {
            case "top": rect.maxY
            case "bottom": rect.minY
            case "center": rect.midY
            case "base": base.map { rect.minY + $0.y }
            default: nil
            }
            guard let anchorX, let anchorY else { return nil }
            return NSPoint(x: anchorX, y: anchorY)
        }
        guard let origin = anchor(option("base-offset", position: 4) ?? "left.top", in: baseFrame, base: basePoint),
              let moving = anchor(option("move-offset", position: 5) ?? "left.top", in: frame, base: character.basePositionOffset)
        else { return nil }
        let targetOrigin = NSPoint(
            x: x.map { origin.x + CGFloat($0) - (moving.x - frame.minX) } ?? frame.minX,
            y: y.map { origin.y - CGFloat($0) - (moving.y - frame.minY) } ?? frame.minY
        )
        return (targetOrigin, Int(base).map { $0 != scope } ?? false)
    }

    public func setFixedPosition(x: Int, y: Int, scope: Int) async {
        guard let character = characters[scope] else { return }
        character.setMovementLocked(true)
        await character.moveOrigin(
            to: NSPoint(x: CGFloat(x), y: CGFloat(y)),
            durationMilliseconds: 0
        )
    }

    public func resetFixedPositions() {
        for character in characters.values {
            character.setMovementLocked(false)
        }
    }

    func isMovementLocked(scope: Int) -> Bool {
        characters[scope]?.isMovementLocked ?? false
    }

    public func separateCharacters(scope: Int = 0) async {
        guard let currentFrame = characters[scope]?.windowFrame else { return }
        let otherScope = scope == 0 ? 1 : 0
        guard let otherFrame = characters[otherScope]?.windowFrame else { return }

        let moveDelta: CGFloat = currentFrame.midX < otherFrame.midX ? -60 : 60
        let targetOrigin = NSPoint(x: currentFrame.minX + moveDelta, y: currentFrame.minY)
        await characters[scope]?.moveOrigin(to: targetOrigin, durationMilliseconds: 300)
    }

    public func approachCharacters(scope: Int = 0) async {
        guard let currentFrame = characters[scope]?.windowFrame else { return }
        let otherScope = scope == 0 ? 1 : 0
        guard let otherFrame = characters[otherScope]?.windowFrame else { return }

        let targetX: CGFloat = if currentFrame.midX < otherFrame.midX {
            otherFrame.minX - currentFrame.width
        } else {
            otherFrame.maxX
        }
        let targetOrigin = NSPoint(x: targetX, y: currentFrame.minY)
        await characters[scope]?.moveOrigin(to: targetOrigin, durationMilliseconds: 300)
    }

    public func setStickyWindows(scopes: [Int]) {
        if scopes.isEmpty {
            stickyGroups = [Set(characters.keys)]
        } else {
            stickyGroups.append(Set(scopes))
        }
    }

    public func resetStickyWindows() {
        stickyGroups.removeAll()
    }

    private func handleWindowDragDelta(scope: Int, delta: NSPoint) {
        for group in stickyGroups where group.contains(scope) {
            for otherScope in group where otherScope != scope {
                characters[otherScope]?.moveBy(delta: delta, reason: .userInteraction)
            }
        }
    }

    public func setZOrder(_ order: [String]) {
        let scopes = order.compactMap { item -> Int? in
            if let directScope = Int(item) {
                return directScope
            } else if item.lowercased().hasPrefix("s") || item.lowercased().hasPrefix("surface") {
                let suffix = item.lowercased().replacingOccurrences(of: "surface", with: "").replacingOccurrences(of: "s", with: "")
                return Int(suffix)
            }
            return nil
        }
        guard scopes.count >= 2, scopes.allSatisfy({ $0 >= 0 }), Set(scopes).count == scopes.count,
              !zOrderGroups.contains(where: { !Set($0).isDisjoint(with: scopes) }) else { return }
        zOrderGroups.append(scopes)
        applyZOrder()
    }

    private func applyZOrder() {
        for group in zOrderGroups {
            var previousCharacter: CharacterSurfaceController?
            // SSP lists the frontmost scope first.
            for scope in group.reversed() {
                guard let character = characters[scope], character.visibleWindowFrame != nil else { continue }
                if let previousCharacter {
                    character.orderAbove(previousCharacter)
                }
                previousCharacter = character
            }
        }
    }

    public func resetZOrder() {
        zOrderGroups.removeAll()
        for (_, character) in characters.sorted(by: { $0.key < $1.key }) {
            character.setStayOnTop(stayOnTop)
        }
    }

    public func unlockRepaint() {
        for character in characters.values {
            character.setRepaintLocked(false)
        }
    }

    public func changeSurface(scope: Int = 0, to surfaceID: Int) throws {
        let resolvedSurfaceID = shell?.resolveSurface(String(surfaceID), scope: scope) ?? surfaceID
        let previousSurfaceID = characters[scope]?.currentSurfaceID
        if let character = characters[scope] {
            try character.changeSurface(to: resolvedSurfaceID)
            applyZOrder()
            if previousSurfaceID != resolvedSurfaceID {
                onSurfaceChange?(scope, previousSurfaceID, resolvedSurfaceID)
            }
            return
        }

        guard resolvedSurfaceID >= 0, let shell else { return }
        let character = characterController(for: scope)
        character.setDesktopAlignment(osuwariTasks[scope] == nil ? desktopAlignment(for: scope, in: shell) : .free)
        try character.show(shell: shell, surfaceID: resolvedSurfaceID)
        placeInitialWindow(for: scope)
        applyZOrder()
        onSurfaceChange?(scope, previousSurfaceID, resolvedSurfaceID)
    }

    public func changeSurface(scope: Int = 0, named identifier: String) throws {
        guard let surfaceID = shell?.resolveSurface(identifier, scope: scope)
            ?? defaultSurfaceIDs[scope]
        else { return }
        try changeSurface(scope: scope, to: surfaceID)
    }

    public func hideAll() {
        for character in characters.values {
            character.hide()
        }
    }

    public func resetContent() {
        stopOsuwari()
        scriptMoveGeneration = UUID()
        for move in scriptMoves.values {
            move.task?.cancel()
        }
        scriptMoves.removeAll()
        zOrderGroups.removeAll()
        for character in characters.values {
            character.discard()
        }
        characters.removeAll()
        displayHandoverTracker.reset()
        shell = nil
        defaultSurfaceIDs.removeAll()
        enabledBindGroups.removeAll()
        stickyGroups.removeAll()
    }

    public func resetToDefaultSurfaces() {
        for (scope, surfaceID) in defaultSurfaceIDs {
            try? characters[scope]?.changeSurface(to: surfaceID)
        }
    }

    public func restoreSurfaces() {
        for character in characters.values {
            character.restore()
            character.setPresentationHidden(presentationHidden || startupPresentationHidden)
        }
    }

    public func resetWindowPositions() {
        for scope in characters.keys.sorted() {
            positionStore.remove(
                for: .surface,
                scope: scope,
                coordinateSpace: geometryProvider.coordinateSpace
            )
            placeInitialWindow(for: scope)
            positionStore.remove(
                for: .surface,
                scope: scope,
                coordinateSpace: geometryProvider.coordinateSpace
            )
        }
    }

    @discardableResult
    public func changeBind(scope: Int, category: String, part: String, enabled: Bool?) -> [DressupChange] {
        guard let shell, let groups = shell.bindGroups[scope] else { return [] }
        let targets = groups.values.filter {
            $0.category == category && (part.isEmpty || $0.part == part)
        }.sorted { $0.id < $1.id }
        guard !targets.isEmpty else { return [] }

        let options = shell.bindOptions[scope]?[category] ?? ShellBindOptions()
        let categoryIDs = Set(groups.values.filter { $0.category == category }.map(\.id))
        var selected = enabledBindGroups[scope] ?? []
        let before = selected
        for target in targets {
            let shouldEnable = enabled ?? !selected.contains(target.id)
            if shouldEnable {
                if !options.multiple {
                    selected.subtract(categoryIDs)
                }
                selected.insert(target.id)
            } else {
                let remaining = selected.intersection(categoryIDs).subtracting([target.id])
                if !options.mustSelect || !remaining.isEmpty {
                    selected.remove(target.id)
                }
            }
        }

        enabledBindGroups[scope] = selected
        dressupSelectionStore.save(enabledBindGroups, for: shell)
        characters[scope]?.setBindGroups(selected, redraw: true)
        return categoryIDs.sorted().compactMap { id in
            guard before.contains(id) != selected.contains(id), let group = groups[id] else { return nil }
            return DressupChange(scope: scope, group: group, enabled: selected.contains(id))
        }
    }

    public func dressupInfo() -> [DressupInfo] {
        guard let shell else { return [] }
        return shell.bindGroups.flatMap { scope, groups in
            groups.values.map { group in
                DressupInfo(
                    scope: scope,
                    group: group,
                    enabled: enabledBindGroups[scope]?.contains(group.id) == true,
                    options: shell.bindOptions[scope]?[group.category] ?? ShellBindOptions()
                )
            }
        }.sorted { ($0.scope, $0.group.id) < ($1.scope, $1.group.id) }
    }

    private func characterController(for scope: Int) -> CharacterSurfaceController {
        if let character = characters[scope] {
            return character
        }

        let character = CharacterSurfaceController(
            scope: scope,
            positionStore: positionStore,
            geometryProvider: geometryProvider,
            presentationHost: presentationHost,
            displayScale: displayScale,
            automaticallyFitsLargeSurfaces: automaticallyFitsLargeSurfaces,
            locksToDesktopBottom: locksToDesktopBottom,
            keepsOnScreen: keepsOnScreen,
            interactionHoverDelay: interactionHoverDelay
        )
        character.cursorOverrides = cursorOverrides
        character.setRenderingBatched(renderingBatchID != nil)
        character.setPresentationHidden(presentationHidden || startupPresentationHidden)
        character.setSuspended(isSuspended)
        character.onMouseClick = { [weak self] region in
            self?.onMouseClick?(scope, region)
        }
        character.onMouseEvent = { [weak self] event in
            self?.onMouseEvent?(event)
        }
        character.onMouseGesture = { [weak self] event in
            self?.onMouseGesture?(event)
        }
        character.onNarDrop = { [weak self] urls in
            self?.onNarDrop?(scope, urls)
        }
        character.onFileDropping = { [weak self] urls in
            self?.onFileDropping?(scope, urls)
        }
        character.onFileDrop = { [weak self] urls in
            self?.onFileDrop?(scope, urls)
        }
        character.onURLDropping = { [weak self] url in self?.onURLDropping?(scope, url) }
        character.onURLDrop = { [weak self] url in self?.onURLDrop?(scope, url) }
        character.onTextDrop = { [weak self] value in self?.onTextDrop?(scope, value) }
        character.onWindowDragDelta = { [weak self] delta in
            self?.handleWindowDragDelta(scope: scope, delta: delta)
        }
        character.onWindowMove = { [weak self] delta, reason in
            guard let self else { return }
            onWindowMove?(scope, delta)
            onPresentationMove?(scope, delta, reason)
            guard let frame = character.windowFrame,
                  let event = displayHandoverTracker.update(
                      scope: scope,
                      windowFrame: frame,
                      screens: geometryProvider.screens
                  )
            else { return }
            onDisplayHandover?(event)
        }
        character.contextMenuAppearance = { [weak self] in self?.contextMenuAppearance?() }
        character.prepareContextMenu = { [weak self] in await self?.prepareContextMenu?() }
        character.contextMenuItems = { [weak self] in
            self?.contextMenuItems?(scope) ?? []
        }
        character.setStayOnTop(stayOnTop)
        character.setCollisionMode(collisionMode.enabled, showsNames: collisionMode.showsNames)
        characters[scope] = character
        return character
    }

    private func placeInitialWindow(for scope: Int) {
        guard let character = characters[scope],
              let frame = character.windowFrame
        else {
            characters[scope]?.center()
            return
        }

        let margin: CGFloat = 40
        let spacing: CGFloat = 24
        if let restoredOrigin = positionStore.restoredOrigin(
            for: .surface,
            scope: scope,
            windowSize: frame.size,
            visibleFrames: geometryProvider.visibleFrames,
            constrainsToVisibleFrame: keepsOnScreen,
            coordinateSpace: geometryProvider.coordinateSpace,
            anchorOffset: character.basePositionOffset
        ) {
            character.setOrigin(restoredOrigin)
            return
        }
        guard let visibleFrame = geometryProvider.mainScreen?.visibleFrame else {
            if let previousFrame = nearestVisibleFrame(before: scope) {
                character.setOrigin(NSPoint(
                    x: previousFrame.minX - frame.width - spacing,
                    y: previousFrame.minY
                ))
            } else {
                character.center()
            }
            return
        }
        let automaticX: CGFloat = if scope == 0 {
            visibleFrame.maxX - frame.width - margin
        } else if let previousFrame = nearestVisibleFrame(before: scope) {
            previousFrame.minX - frame.width - spacing
        } else {
            visibleFrame.maxX - frame.width - margin
        }
        let settings = shell?.presentationSettings[scope]
        let x = settings?.defaultLeft.map { visibleFrame.minX + CGFloat($0) } ?? automaticX
        let automaticY: CGFloat = switch settings?.desktopAlignment ?? shell?.desktopAlignment {
        case .top: visibleFrame.maxY - frame.height
        case .bottom, .free, nil: visibleFrame.minY
        }
        let y = settings?.defaultTop.map { visibleFrame.maxY - CGFloat($0) - frame.height } ?? automaticY

        character.setOrigin(
            NSPoint(
                x: min(max(visibleFrame.minX, x), visibleFrame.maxX - frame.width),
                y: min(max(visibleFrame.minY, y), visibleFrame.maxY - frame.height)
            )
        )
    }

    private func desktopAlignment(for scope: Int, in shell: ShellDefinition) -> SurfaceDesktopAlignment {
        switch shell.presentationSettings[scope]?.desktopAlignment ?? shell.desktopAlignment {
        case .top: .top
        case .bottom: .bottom
        case .free: .free
        case nil: .defaultValue
        }
    }

    private func nearestVisibleFrame(before scope: Int) -> NSRect? {
        stride(from: scope - 1, through: 0, by: -1)
            .compactMap { characters[$0]?.visibleWindowFrame }
            .first
    }
}

@MainActor
private final class CharacterSurfaceController {
    private let scope: Int
    private let positionStore: WindowPositionStore
    private let geometryProvider: any PresentationGeometryProviding
    private let presentationHost: any PresentationHosting
    private let interactionHoverDelay: TimeInterval
    private let imageLoader = SurfaceImageLoader()
    private let shellLoader = ShellLoader()
    private var item: (any PresentationItem)?
    var cursorOverrides: [String: String] = [:] {
        didSet { imageView?.cursorOverrides = cursorOverrides }
    }

    private weak var imageView: SurfaceImageView?
    private weak var nijigenerateView: NSView?
    private var nijigenerateBaseSize: NSSize?
    private var nijigenerateConfiguration = NijigenerateShellConfiguration()
    private var nijigenerateReactionTask: Task<Void, Never>?
    private var nijigeneratePointerTask: Task<Void, Never>?
    private var nijigenerateDragTask: Task<Void, Never>?
    private var nijigenerateDragValue = (x: 0.0, y: 0.0)
    private var nijigenerateReactionParameters: [String: Double] = [:]
    private var nijigenerateParameterValues: [String: Double] = [:]
    private var shell: ShellDefinition? {
        didSet { rebuildAnimationIndex() }
    }

    private var baseSurfaceID: Int? {
        didSet { rebuildAnimationIndex() }
    }

    private var animationsByID: [Int: SurfaceAnimation] = [:]
    private var animationIndexByID: [Int: Int] = [:]
    private var preservesDuplicateAnimationIDs = false
    private var exclusiveAnimations: [SurfaceAnimation] = []
    private var initialAnimationCandidates: [SurfaceAnimation] = []

    private func rebuildAnimationIndex() {
        let animations = currentSurfaceDefinition?.animations ?? []
        animationsByID = Dictionary(animations.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        animationIndexByID = Dictionary(animations.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        preservesDuplicateAnimationIDs = animations.count != animationIndexByID.count
        exclusiveAnimations = animations.filter { isExclusive($0) }
        initialAnimationCandidates = animations.filter {
            let interval = ($0.interval ?? "").lowercased()
            return interval.contains("bind") || interval.contains("runonce")
        }
    }

    private var surfaceBaseImage: NSImage?
    private var baseImage: NSImage?
    private let renderedLayerCache = SurfaceImageCache()
    private let animationClock = SuspensionClock()
    private var animationFrameClocks: [Int: SuspensionClock] = [:]
    var cachedImageCount: Int {
        renderedLayerCache.count
    }

    var cachedRegionBytes: Int {
        imageView?.cachedRegionBytes ?? 0
    }

    private var persistentAnimationLayers: [Int: PersistentAnimationLayer] = [:]
    private var isRenderingBatched = false
    private var needsAnimationRedraw = false
    private var pendingAnimationRedraw: Task<Void, Never>?
    private var needsBaseComposition = false
    private var rawAnimationBase: (source: NSImage, image: NSImage)?
    private var needsViewPresentation = false
    private var pendingSurfaceView: SurfaceImageView?

    func setRenderingBatched(_ batched: Bool) {
        isRenderingBatched = batched
        guard !batched else { return }
        if needsAnimationRedraw {
            redrawActiveAnimationFrames()
        }
        if needsViewPresentation, let imageView, let item {
            let anchor = presentationAnchor
            item.contentView = imageView
            if let image = imageView.image {
                item.setContentSize(displaySize(for: image))
            }
            restorePresentationAnchor(anchor)
            needsViewPresentation = false
            pendingSurfaceView = nil
        }
    }

    private var enabledBindGroups: Set<Int> = []
    private var animationTasks: [Int: Task<Void, Never>] = [:]
    private var animationGenerations: [Int: UInt64] = [:]
    private var nextAnimationGeneration: UInt64 = 0
    private var animationOwners: [Int: String] = [:]
    private var activeAnimationFrames: [Int: ActiveAnimationFrame] = [:]
    private var pendingOverlayDelays: [Int: Duration] = [:]
    private var overlayDeadlines: [Int: Duration] = [:]
    private var pausedOverlayDelays: [Int: Duration] = [:]
    private var overlayWaiters: [Int: [UUID: CheckedContinuation<Void, Never>]] = [:]
    private var overlayTimer: Task<Void, Never>?
    private var overlayTimerDeadline: Duration?
    private var animationBaseExclusions: [Int: Set<Int>] = [:]
    private var activeAnimationScales: [Int: (x: CGFloat, y: CGFloat)] = [:]
    private var activeAnimationPatternOrders: [Int: Int] = [:]
    private var sharedAnimationStartOrders: [Int: Int] = [:]
    private var currentAnimationID: Int?
    private var pausedAnimationIDs: Set<Int> = []
    private var animationOffsets: [Int: SurfacePoint] = [:]
    private var scriptAnimationLayers: [UUID: PersistentAnimationLayer] = [:]
    private var scriptAnimationTasks: [UUID: Task<Void, Never>] = [:]
    private var scriptBaseImage: NSImage?
    private var scriptTranslation = SurfacePoint(x: 0, y: 0)
    private var isRepaintLocked = false
    private var pendingAnimationImage: NSImage?
    private var cachedOverlapBounds: (image: NSImage, normalized: CGRect)?
    private var schedulerTask: Task<Void, Never>?
    private var talkCharacterCount = 0

    private var isAnimating: Bool {
        !animationTasks.isEmpty
    }

    private var effectiveRuntimeScaleX: CGFloat {
        activeAnimationScales.values.reduce(runtimeScaleX) { $0 * $1.x }
    }

    private var effectiveRuntimeScaleY: CGFloat {
        activeAnimationScales.values.reduce(runtimeScaleY) { $0 * $1.y }
    }

    private var displayScale: CGFloat
    private var automaticallyFitsLargeSurfaces: Bool
    private var automaticFitScale: CGFloat = 1
    private(set) var surfaceAlpha: CGFloat = 1
    private(set) var runtimeScaleX: CGFloat = 1
    private(set) var runtimeScaleY: CGFloat = 1
    private var locksToDesktopBottom: Bool
    private var keepsOnScreen: Bool
    private var stayOnTop = true
    private var desktopAlignment: SurfaceDesktopAlignment = .defaultValue
    private var isFollowingWindow = false
    let dragFeedback = SurfaceDragFeedback()
    private var isDragging = false
    private(set) var isMovementLocked = false
    private var collisionMode = (enabled: false, showsNames: true)

    func prepareOffline(_ definition: ShellDefinition) {
        shell = definition
    }

    func dumpImage(surfaceID: Int, cropsFromZero: Bool) throws -> NSImage {
        let result = try dumpCanvas(surfaceID: surfaceID)
        return cropsFromZero ? result.croppedFromZero(loader: imageLoader) : result.image
    }

    private func dumpCanvas(surfaceID: Int, excluded: Set<Int> = []) throws -> SurfaceImageCanvas {
        guard let shell else {
            throw ShellError.missingSurface(id: surfaceID, directory: URL(fileURLWithPath: "/"))
        }
        let definition = shell.surfaces[surfaceID]
        let base: SurfaceImageCanvas = if let elements = definition?.elements, !elements.isEmpty {
            try renderCanvas(elements: elements, shell: shell, expands: true)
        } else if let definition, !definition.animations.isEmpty,
                  (try? shellLoader.loadSurface(id: surfaceID, from: shell.directory)) == nil
        {
            SurfaceImageCanvas(image: NSImage(size: NSSize(width: 1, height: 1)))
        } else {
            try SurfaceImageCanvas(image: imageLoader.load(
                shellLoader.loadSurface(id: surfaceID, from: shell.directory),
                usesSelfAlpha: shell.usesSelfAlpha, usesFullSelfAlpha: shell.usesFullSelfAlpha
            ))
        }
        return try applyInitialAnimationCanvas(to: base, definition: definition, shell: shell,
                                               visited: [surfaceID], excludedAnimationIDs: excluded, expands: true)
    }

    func dumpAnimationFrames(surfaceID: Int, identifier: String, cropsFromZero: Bool,
                             output: (Int, NSImage) throws -> Void) throws -> Int
    {
        guard let shell, let definition = shell.surfaces[surfaceID],
              let animation = definition.animations.first(where: { String($0.id) == identifier || $0.name?.caseInsensitiveCompare(identifier) == .orderedSame }) else { return 0 }
        guard animation.patterns.count <= 10000 else { throw CocoaError(.fileReadTooLarge) }
        let base = try dumpCanvas(surfaceID: surfaceID, excluded: [animation.id])
        for (index, pattern) in animation.patterns.sorted(by: { $0.order < $1.order }).enumerated() {
            let method = pattern.method.lowercased()
            let frame: SurfaceImageCanvas
            if pattern.fileName != nil || ["start", "stop", "alternativestart", "alternativestop", "parallelstart", "parallelstop", "scaling"].contains(method) {
                throw CocoaError(.featureUnsupported)
            } else if method == "move" {
                frame = SurfaceImageCanvas(image: base.image, origin: NSPoint(x: base.origin.x + CGFloat(pattern.x), y: base.origin.y + CGFloat(pattern.y)))
            } else if method == "insert" || pattern.surfaceID < 0 {
                frame = base
            } else if method == "base" {
                frame = try dumpCanvas(surfaceID: pattern.surfaceID, excluded: [animation.id])
            } else if let operation = animationCompositingOperation(for: method) {
                let layer = try pattern.surfaceID == surfaceID ? base : renderLayerCanvas(surfaceID: pattern.surfaceID, shell: shell, visited: [surfaceID],
                                                                                          ignoresTransparency: method == "asis", expands: true)
                frame = try base.compositing(layer, x: pattern.x, y: pattern.y, operation: operation,
                                             clipsToBaseAlpha: surfaceCompositingClipsToBaseAlpha(method), expands: true, loader: imageLoader)
            } else {
                throw CocoaError(.featureUnsupported)
            }
            try output(index, cropsFromZero ? frame.croppedFromZero(loader: imageLoader) : frame.image)
        }
        return animation.patterns.count
    }

    func setStayOnTop(_ stayOnTop: Bool) {
        self.stayOnTop = stayOnTop
        item?.setStaysOnTop(stayOnTop)
    }

    func setCollisionMode(_ enabled: Bool, showsNames: Bool) {
        collisionMode = (enabled, showsNames)
        imageView?.setCollisionMode(enabled, showsNames: showsNames)
    }

    var onMouseClick: (@MainActor (String?) -> Void)?
    var onMouseEvent: (@MainActor (GhostMouseEvent) -> Void)?
    var onMouseGesture: (@MainActor (GhostMouseGestureEvent) -> Void)?
    var onNarDrop: (@MainActor ([URL]) -> Void)?
    var onFileDropping: (@MainActor ([URL]) -> Void)?
    var onFileDrop: (@MainActor ([URL]) -> Void)?
    var onURLDropping: (@MainActor (URL) -> Void)?
    var onURLDrop: (@MainActor (URL) -> Void)?
    var onTextDrop: (@MainActor (String) -> Void)?
    var contextMenuAppearance: (@MainActor () -> SurfaceMenuAppearance?)?
    var prepareContextMenu: (@MainActor () async -> Void)?
    var contextMenuItems: (@MainActor () -> [SurfaceContextMenuItem])?

    init(
        scope: Int,
        positionStore: WindowPositionStore,
        geometryProvider: any PresentationGeometryProviding,
        presentationHost: any PresentationHosting,
        displayScale: CGFloat,
        automaticallyFitsLargeSurfaces: Bool,
        locksToDesktopBottom: Bool,
        keepsOnScreen: Bool,
        interactionHoverDelay: TimeInterval
    ) {
        self.scope = scope
        self.positionStore = positionStore
        self.geometryProvider = geometryProvider
        self.presentationHost = presentationHost
        self.displayScale = displayScale
        self.automaticallyFitsLargeSurfaces = automaticallyFitsLargeSurfaces
        self.locksToDesktopBottom = locksToDesktopBottom
        self.keepsOnScreen = keepsOnScreen
        self.interactionHoverDelay = interactionHoverDelay
    }

    var windowFrame: NSRect? {
        item?.frame
    }

    var visibleWindowFrame: NSRect? {
        guard item?.isVisible == true else { return nil }
        return item?.frame
    }

    var overlapBounds: CGRect? {
        guard let frame = visibleWindowFrame else { return nil }
        guard let image = imageView?.image else { return frame }
        if cachedOverlapBounds?.image !== image {
            cachedOverlapBounds = (image, imageLoader.normalizedOverlapBounds(of: image))
        }
        guard let bounds = cachedOverlapBounds?.normalized else { return frame }
        let x = imageView?.flipsHorizontally == true ? 1 - bounds.maxX : bounds.minX
        let y = imageView?.flipsVertically == true ? 1 - bounds.maxY : bounds.minY
        return CGRect(
            x: frame.minX + frame.width * x,
            y: frame.minY + frame.height * y,
            width: frame.width * bounds.width,
            height: frame.height * bounds.height
        )
    }

    var runningAnimationIDs: [Int] {
        Set(animationTasks.keys).union(timedOverlayIDs).sorted()
    }

    var currentSurfaceID: Int? {
        baseSurfaceID
    }

    var renderedImage: NSImage? {
        imageView?.image
    }

    var speechHistoryThumbnailPNGData: Data? {
        guard let renderedImage else { return nil }
        return SpeechHistoryThumbnail.pngData(
            from: renderedImage,
            iconRect: currentSurfaceDefinition?.iconRect
        )
    }

    var basePositionOffset: NSPoint {
        guard let frame = item?.frame,
              let imageSize = surfaceBaseImage?.size ?? baseImage?.size,
              imageSize.width > 0,
              imageSize.height > 0
        else { return .zero }

        let point = currentSurfaceDefinition?.points["basepos"]
        let sourceX = CGFloat(point?.x ?? Int(imageSize.width / 2))
        let sourceY = CGFloat(point?.y ?? Int(imageSize.height))
        let xRatio = sourceX / imageSize.width
        let yRatio = sourceY / imageSize.height
        return NSPoint(
            x: (effectiveRuntimeScaleX < 0 ? 1 - xRatio : xRatio) * frame.width,
            y: (effectiveRuntimeScaleY < 0 ? yRatio : 1 - yRatio) * frame.height
        )
    }

    func popUp(menu: NSMenu) -> Bool {
        guard let imageView else { return false }
        menu.popUp(
            positioning: nil,
            at: NSPoint(x: imageView.bounds.midX, y: imageView.bounds.midY),
            in: imageView
        )
        return true
    }

    var isImageAnimationEnabled: Bool {
        imageView?.animates ?? false
    }

    var serikoInspectorSnapshot: SERIKOInspectorSnapshot? {
        guard let baseSurfaceID else { return nil }
        return SERIKOInspectorSnapshot(
            scope: scope,
            surfaceID: baseSurfaceID,
            currentAnimationID: currentAnimationID,
            persistentAnimationIDs: persistentAnimationLayers.keys.sorted(),
            pausedAnimationIDs: pausedAnimationIDs.sorted(),
            animationOffsets: animationOffsets,
            isAnimating: isAnimating,
            isRepaintLocked: isRepaintLocked,
            isMovementLocked: isMovementLocked,
            alpha: Double(surfaceAlpha),
            scaleX: Double(effectiveRuntimeScaleX),
            scaleY: Double(effectiveRuntimeScaleY)
        )
    }

    func setMovementLocked(_ locked: Bool) {
        isMovementLocked = locked
        imageView?.isMovementLocked = locked
        item?.setPlacementPolicy(.init(
            edge: locked ? nil : effectiveDesktopEdge,
            keepsOnScreen: keepsOnScreen
        ))
    }

    func show(shell: ShellDefinition, surfaceID: Int) throws {
        setScriptRelativePlacement(false)
        pendingSurfaceView = nil
        needsViewPresentation = false
        cancelAllAnimations()
        schedulerTask?.cancel()
        nijigenerateReactionTask?.cancel()
        nijigeneratePointerTask?.cancel()
        nijigenerateDragTask?.cancel()
        nijigenerateDragValue = (0, 0)
        nijigenerateReactionParameters.removeAll()
        nijigenerateParameterValues.removeAll()
        pausedAnimationIDs.removeAll()
        animationOffsets.removeAll()
        isRepaintLocked = false
        pendingAnimationImage = nil
        renderedLayerCache.removeAll()

        if scope == 0,
           let runtime = NijigenerateShellRuntime.locate(shellDirectory: shell.directory)
        {
            do {
                try showNijigenerate(runtime: runtime, shell: shell, surfaceID: surfaceID)
                return
            } catch {
                NSLog("Utatane nijigenerate renderer failed: %@", String(describing: error))
            }
        }

        let rendered = try render(surfaceID: surfaceID, shell: shell)
        automaticFitScale = automaticallyFitsLargeSurfaces
            ? automaticSurfaceFitScale(
                imageSize: rendered.image.size,
                visibleSize: geometryProvider.mainScreen?.visibleFrame.size
            )
            : 1
        imageView = rendered.view
        updateImageViewCoordinateScale()
        let item = item ?? makePresentationItem()
        item.contentView = rendered.view
        item.setContentSize(displaySize(for: rendered.image))
        item.alphaValue = presentationAlpha
        item.show(activating: true)
        self.item = item
        imageView = rendered.view
        nijigenerateView = nil
        nijigenerateBaseSize = nil
        nijigenerateConfiguration = .init()
        self.shell = shell
        baseSurfaceID = surfaceID
        surfaceBaseImage = rendered.image
        baseImage = rendered.image
        if !animationClock.isSuspended {
            renderedLayerCache[surfaceID, renderedSurface: true] = rendered.image
        }
        persistentAnimationLayers.removeAll()
        scheduleAutomaticAnimations()
    }

    private func showNijigenerate(
        runtime: NijigenerateShellRuntime,
        shell: ShellDefinition,
        surfaceID: Int
    ) throws {
        let baseSize = runtime.configuration.viewport.size
        let size = displaySize(forNijigenerateBaseSize: baseSize)
        let view = try NijigenerateViewFactory.make(runtime: runtime, size: size)
        updateNijigenerateScale(
            on: view,
            contentScale: runtime.configuration.viewport.safeContentScale
        )
        NijigenerateViewFactory.setOffset(
            x: runtime.configuration.viewport.contentOffsetX,
            y: runtime.configuration.viewport.contentOffsetY,
            on: view
        )
        view.autoresizingMask = [.width, .height]
        nijigenerateConfiguration = runtime.configuration
        let interactionView = SurfaceImageView(frame: NSRect(origin: .zero, size: size))
        interactionView.autoresizingMask = [.width, .height]
        interactionView.layer?.isOpaque = false
        interactionView.layer?.backgroundColor = NSColor.clear.cgColor
        configureInteractionView(
            interactionView,
            definition: shell.surfaces[surfaceID],
            shell: shell
        )
        interactionView.coordinateOffsetX = CGFloat(runtime.configuration.viewport.interactionOffsetX)
        interactionView.coordinateOffsetY = CGFloat(runtime.configuration.viewport.interactionOffsetY)
        interactionView.coordinateScaleMultiplierX = CGFloat(runtime.configuration.viewport.interactionScaleX)
        interactionView.coordinateScaleMultiplierY = CGFloat(runtime.configuration.viewport.interactionScaleY)
        updateImageViewCoordinateScale(on: interactionView)
        let containerView = NijigenerateSurfaceContainerView(frame: NSRect(origin: .zero, size: size))
        view.frame = containerView.bounds
        interactionView.frame = containerView.bounds
        containerView.addSubview(view)
        containerView.addSubview(interactionView)
        let item = item ?? makePresentationItem()
        item.contentView = containerView
        item.setContentSize(size)
        item.alphaValue = presentationAlpha
        item.show(activating: true)
        if ProcessInfo.processInfo.environment["UTATANE_NIJIGENERATE_DIAGNOSTICS"] != nil {
            DispatchQueue.main.async {
                NSLog(
                    "Utatane nijigenerate presentation: windowVisible=%d windowAlpha=%.3f windowOpaque=%d content=%@ metalFrame=%@ metalHidden=%d metalAlpha=%.3f layer=%@ superlayer=%@",
                    item.isVisible,
                    item.alphaValue,
                    false,
                    String(describing: type(of: item.contentView!)),
                    NSStringFromRect(view.frame),
                    view.isHidden,
                    view.alphaValue,
                    String(describing: view.layer),
                    String(describing: view.layer?.superlayer)
                )
            }
        }
        self.item = item
        nijigenerateView = view
        NijigenerateViewFactory.setSuspended(animationClock.isSuspended, on: view)
        nijigenerateBaseSize = baseSize
        imageView = interactionView
        self.shell = shell
        baseSurfaceID = surfaceID
        applyNijigenerateParameters(for: surfaceID)
        surfaceBaseImage = nil
        baseImage = nil
        persistentAnimationLayers.removeAll()
    }

    func setBindGroups(_ groups: Set<Int>, redraw: Bool) {
        cancelAllAnimations()
        enabledBindGroups = groups
        schedulerTask?.cancel()
        renderedLayerCache.removeAll()
        if nijigenerateView != nil {
            if let shell, let baseSurfaceID {
                imageView?.collisions = effectiveCollisions(
                    for: shell.surfaces[baseSurfaceID],
                    shell: shell
                )
            }
            return
        }
        guard redraw, let shell, let baseSurfaceID, let item,
              let rendered = try? render(surfaceID: baseSurfaceID, shell: shell)
        else { return }
        let anchor = presentationAnchor
        item.contentView = rendered.view
        item.setContentSize(displaySize(for: rendered.image))
        imageView = rendered.view
        surfaceBaseImage = rendered.image
        baseImage = rendered.image
        if !animationClock.isSuspended {
            renderedLayerCache[baseSurfaceID, renderedSurface: true] = rendered.image
        }
        restorePresentationAnchor(anchor)
        scheduleAutomaticAnimations()
    }

    func playAnimation(id: Int, minimumFrameDurationMilliseconds: Int = 0) {
        if applyInstantPersistentAnimation(id: id)
            || (minimumFrameDurationMilliseconds == 0 && applyTimedOverlay(id: id))
        {
            return
        }
        _ = startAnimation(
            id: id,
            minimumFrameDurationMilliseconds: minimumFrameDurationMilliseconds
        )
    }

    func playAnimation(identifier: String, owner: String? = nil) {
        guard let id = animationID(for: identifier) else { return }
        playAnimation(id: id)
        if animationTasks[id] != nil || hasTimedOverlay(id) {
            animationOwners[id] = owner
        }
    }

    func stopTransientAnimations(owner: String) {
        let ids = animationOwners.keys.filter { animationOwners[$0] == owner }
        guard !ids.isEmpty else { return }
        for id in ids {
            removeTimedOverlay(id)
            animationTasks[id]?.cancel()
            animationTasks[id] = nil
            animationGenerations[id] = nil
            animationOwners[id] = nil
            activeAnimationFrames[id] = nil
            animationBaseExclusions[id] = nil
            activeAnimationScales[id] = nil
            activeAnimationPatternOrders[id] = nil
        }
        if let currentAnimationID, animationTasks[currentAnimationID] == nil {
            self.currentAnimationID = animationTasks.keys.sorted().last
        }
        redrawActiveAnimationFrames()
        refreshAnimationScale()
    }

    @discardableResult
    func playTalkAnimation() -> Bool {
        talkCharacterCount += 1
        let enabled = shell.map { $0.effectiveBindGroups(scope: scope, enabled: enabledBindGroups) } ?? []
        let animations = currentSurfaceDefinition?.animations.filter { animation in
            guard animationTasks[animation.id] == nil else { return false }
            guard !isBlockedByExclusiveAnimation(animation.id) else { return false }
            let components = Set((animation.interval ?? "").lowercased().split(separator: "+").map(String.init))
            guard components.contains("talk") else { return false }
            guard talkCharacterCount.isMultiple(of: max(animation.intervalParameter ?? 1, 1)) else { return false }
            guard components.contains("bind") else { return true }
            return enabled.contains(animation.id) || enabled.contains(animation.id - 1)
        } ?? []
        guard let animation = animations.randomElement() else { return false }
        return startAnimation(id: animation.id, minimumFrameDurationMilliseconds: 0) != nil
    }

    @discardableResult
    func playIntervalAnimation(_ trigger: String) -> Bool {
        if trigger == "starttalk" {
            talkCharacterCount = 0
        }
        guard let animation = animations(forInterval: trigger)
            .filter({ animationTasks[$0.id] == nil && !isBlockedByExclusiveAnimation($0.id) })
            .randomElement()
        else { return false }
        return startAnimation(id: animation.id, minimumFrameDurationMilliseconds: 0) != nil
    }

    func playIntervalAnimationAndWait(_ trigger: String) async {
        guard let animation = animations(forInterval: trigger).randomElement() else { return }
        await playAnimationAndWait(id: animation.id)
    }

    private func animations(forInterval trigger: String) -> [SurfaceAnimation] {
        let enabled = shell.map { $0.effectiveBindGroups(scope: scope, enabled: enabledBindGroups) } ?? []
        return currentSurfaceDefinition?.animations.filter { animation in
            let components = Set((animation.interval ?? "").lowercased().split(separator: "+").map(String.init))
            guard components.contains(trigger) else { return false }
            guard components.contains("bind") else { return true }
            return enabled.contains(animation.id) || enabled.contains(animation.id - 1)
        } ?? []
    }

    func playAnimationAndWait(identifier: String) async {
        guard let id = animationID(for: identifier) else { return }
        await playAnimationAndWait(id: id)
    }

    func playAnimationAndWait(id: Int, minimumFrameDurationMilliseconds: Int = 0) async {
        if minimumFrameDurationMilliseconds == 0, applyTimedOverlay(id: id) {
            await waitForAnimation(id: id)
            return
        }
        let previousTask = animationTasks[id]
        previousTask?.cancel()
        await previousTask?.value
        let task = startAnimation(
            id: id,
            minimumFrameDurationMilliseconds: minimumFrameDurationMilliseconds
        )
        await task?.value
    }

    func stopAnimation(id: Int) {
        animationTasks[id]?.cancel()
        animationOwners[id] = nil
        if removeTimedOverlay(id) {
            scheduleAnimationRedraw()
        }
        if persistentAnimationLayers.removeValue(forKey: id) != nil {
            needsBaseComposition = true
            scheduleAnimationRedraw()
        }
    }

    func pauseAnimation(id: Int) {
        if let remaining = pendingOverlayDelays.removeValue(forKey: id) {
            pausedOverlayDelays[id] = remaining
            return
        }
        if let deadline = overlayDeadlines.removeValue(forKey: id) {
            pausedOverlayDelays[id] = max(.zero, deadline - animationClock.elapsed)
            return
        }
        guard animationTasks[id] != nil else { return }
        pausedAnimationIDs.insert(id)
        animationFrameClocks[id]?.setSuspended(true)
    }

    func resumeAnimation(id: Int) {
        if let remaining = pausedOverlayDelays.removeValue(forKey: id) {
            startOverlayTimer(id: id, delay: remaining)
            return
        }
        pausedAnimationIDs.remove(id)
        animationFrameClocks[id]?.setSuspended(animationClock.isSuspended)
    }

    func waitForAnimation(id: Int) async {
        if hasTimedOverlay(id) {
            let waiter = UUID()
            await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    if Task.isCancelled {
                        continuation.resume()
                    } else {
                        overlayWaiters[id, default: [:]][waiter] = continuation
                    }
                }
            } onCancel: {
                Task { @MainActor [weak self] in
                    self?.overlayWaiters[id]?.removeValue(forKey: waiter)?.resume()
                }
            }
            return
        }
        let task = animationTasks[id]
        await task?.value
    }

    func stopAnimation(identifier: String) {
        guard let id = animationID(for: identifier) else { return }
        stopAnimation(id: id)
    }

    func pauseAnimation(identifier: String) {
        guard let id = animationID(for: identifier) else { return }
        pauseAnimation(id: id)
    }

    func resumeAnimation(identifier: String) {
        guard let id = animationID(for: identifier) else { return }
        resumeAnimation(id: id)
    }

    func waitForAnimation(identifier: String) async {
        guard let id = animationID(for: identifier) else { return }
        await waitForAnimation(id: id)
    }

    func setAnimationOffset(identifier: String, x: Int, y: Int) {
        guard let id = animationID(for: identifier) else { return }
        animationOffsets[id] = SurfacePoint(x: x, y: y)
    }

    func addScriptAnimation(_ addition: SakuraScriptAnimationAddition) {
        guard let shell else { return }
        switch addition {
        case let .move(x, y):
            scriptTranslation = SurfacePoint(x: x, y: y)
            redrawActiveAnimationFrames()
        case let .text(x, y, width, height, text, duration, color, fontSize, fontName):
            let size = NSSize(width: max(1, width), height: max(1, height))
            let image = NSImage(size: size)
            image.lockFocus()
            let font = fontName.flatMap { NSFont(name: $0, size: CGFloat(fontSize ?? 12)) }
                ?? NSFont.systemFont(ofSize: CGFloat(fontSize ?? 12))
            NSAttributedString(
                string: text,
                attributes: [
                    .font: font,
                    .foregroundColor: NSColor(
                        calibratedRed: CGFloat(min(max(color.red, 0), 255)) / 255,
                        green: CGFloat(min(max(color.green, 0), 255)) / 255,
                        blue: CGFloat(min(max(color.blue, 0), 255)) / 255,
                        alpha: 1
                    )
                ]
            ).draw(in: NSRect(origin: .zero, size: size))
            image.unlockFocus()
            let id = UUID()
            scriptAnimationLayers[id] = PersistentAnimationLayer(
                image: image,
                x: x,
                y: y,
                operation: .sourceOver,
                clipsToBaseAlpha: false
            )
            redrawActiveAnimationFrames()
            guard duration > 0 else { return }
            scriptAnimationTasks[id] = Task { [weak self] in
                guard let self, await animationClock.sleep(for: .milliseconds(duration)) else { return }
                scriptAnimationLayers[id] = nil
                scriptAnimationTasks[id] = nil
                redrawActiveAnimationFrames()
            }
        case let .surfaces(method, frames, repeats):
            guard !frames.isEmpty else { return }
            if method == "base", let frame = frames.first,
               let image = try? renderLayer(surfaceID: frame.surfaceID, shell: shell, visited: [])
            {
                scriptBaseImage = image
                redrawActiveAnimationFrames()
                return
            }
            let id = UUID()
            scriptAnimationTasks[id] = Task { [weak self] in
                guard let self else { return }
                var timeline = PlaybackTimeline(startedAt: animationClock.elapsed)
                repeat {
                    for frame in frames {
                        guard await animationClock.waitUntilActive() else { return }
                        guard let image = try? renderLayer(
                            surfaceID: frame.surfaceID,
                            shell: shell,
                            visited: [],
                            ignoresTransparency: false
                        ) else { continue }
                        scriptAnimationLayers[id] = PersistentAnimationLayer(
                            image: image,
                            x: frame.x,
                            y: frame.y,
                            operation: method == "overlayfast" ? .sourceAtop : .sourceOver,
                            clipsToBaseAlpha: method == "overlayfast"
                        )
                        redrawActiveAnimationFrames()
                        let deadline = timeline.advance(by: .milliseconds(max(1, frame.durationMilliseconds)), now: animationClock.elapsed)
                        guard await animationClock.sleep(until: deadline) else { return }
                    }
                } while repeats && !Task.isCancelled
                scriptAnimationTasks[id] = nil
            }
        }
    }

    func setRepaintLocked(_ locked: Bool) {
        isRepaintLocked = locked
        guard !locked, let pendingAnimationImage else { return }
        self.pendingAnimationImage = nil
        setAnimationImage(pendingAnimationImage)
    }

    func hasAnimation(_ identifier: String) -> Bool {
        guard let id = animationID(for: identifier) else { return false }
        return animationsByID[id] != nil
    }

    private func animationID(for identifier: String) -> Int? {
        if let id = Int(identifier) {
            return id
        }
        return currentSurfaceDefinition?.animations.first {
            $0.name?.caseInsensitiveCompare(identifier) == .orderedSame
        }?.id
    }

    private func startAnimation(
        id: Int,
        minimumFrameDurationMilliseconds: Int
    ) -> Task<Void, Never>? {
        guard let animation = animationsByID[id] else {
            return nil
        }
        guard !isBlockedByExclusiveAnimation(id) else { return nil }
        _ = removeTimedOverlay(id)
        if isExclusive(animation) {
            for activeID in animationTasks.keys where activeID != id {
                guard animation.exclusiveAnimationIDs?.contains(activeID) ?? true else { continue }
                animationTasks[activeID]?.cancel()
            }
            for activeID in timedOverlayIDs
                where animation.exclusiveAnimationIDs?.contains(activeID) ?? true
            {
                _ = removeTimedOverlay(activeID)
            }
        }
        animationTasks[id]?.cancel()
        animationFrameClocks[id]?.finish()
        let frameClock = SuspensionClock()
        frameClock.setSuspended(animationClock.isSuspended || pausedAnimationIDs.contains(id))
        animationFrameClocks[id] = frameClock
        animationOwners[id] = nil
        animationBaseExclusions[id] = nil
        activeAnimationScales[id] = nil
        // Keep the last published frame until the replacement produces its
        // first frame. Other layers can redraw while this task is starting.
        currentAnimationID = id
        nextAnimationGeneration &+= 1
        let generation = nextAnimationGeneration
        animationGenerations[id] = generation
        let excludedAnimationIDs = prepareAnimationBase(animation)
        let task = Task<Void, Never> { [weak self] in
            guard let self else { return }
            await run(
                animation,
                minimumFrameDurationMilliseconds: minimumFrameDurationMilliseconds,
                excludedAnimationIDs: excludedAnimationIDs,
                frameClock: frameClock
            )
            guard animationGenerations[id] == generation else { return }
            activeAnimationFrames[id] = nil
            animationBaseExclusions[id] = nil
            activeAnimationScales[id] = nil
            activeAnimationPatternOrders[id] = nil
            frameClock.finish()
            animationFrameClocks[id] = nil
            animationTasks[id] = nil
            animationOwners[id] = nil
            animationGenerations[id] = nil
            if currentAnimationID == id {
                currentAnimationID = animationTasks.keys.sorted().last
            }
            scheduleAnimationRedraw()
            refreshAnimationScale()
        }
        animationTasks[id] = task
        publishImmediateAnimationFrame(animation)
        return task
    }

    /// Include a zero-wait first frame in the same render transaction as its
    /// surface reset and static effects, before the asynchronous player starts.
    private func publishImmediateAnimationFrame(_ animation: SurfaceAnimation) {
        guard !animationClock.isSuspended, let shell,
              let pattern = sharedAnimationStartOrders[animation.id].flatMap({ order in animation.patterns.first { $0.order == order } }) ?? animation.patterns.first,
              pattern.waitMilliseconds == 0, pattern.surfaceID >= 0,
              let operation = animationCompositingOperation(for: pattern.method),
              let overlay = try? renderLayer(surfaceID: pattern.surfaceID, shell: shell, visited: [],
                                             ignoresTransparency: pattern.method.caseInsensitiveCompare("asis") == .orderedSame)
        else { return }
        let offset = animationOffsets[animation.id] ?? SurfacePoint(x: 0, y: 0)
        activeAnimationFrames[animation.id] = .overlay(PersistentAnimationLayer(
            image: overlay, x: pattern.x + offset.x, y: pattern.y + offset.y,
            operation: operation, clipsToBaseAlpha: surfaceCompositingClipsToBaseAlpha(pattern.method)
        ))
        activeAnimationPatternOrders[animation.id] = pattern.order
        scheduleAnimationRedraw()
    }

    func changeSurface(to surfaceID: Int) throws {
        guard let shell, let item else { return }
        let anchor = presentationAnchor
        let sharedResumePoints = Dictionary(uniqueKeysWithValues: (currentSurfaceDefinition?.animations ?? [])
            .filter { $0.options.contains("shared-index") && animationTasks[$0.id] != nil }
            .compactMap { animation in
                activeAnimationPatternOrders[animation.id].map { (animation.id, $0) }
            })
        cancelAllAnimations()
        schedulerTask?.cancel()
        pausedAnimationIDs.removeAll()
        animationOffsets.removeAll()
        isRepaintLocked = false
        pendingAnimationImage = nil

        if nijigenerateView != nil {
            baseSurfaceID = surfaceID
            applyNijigenerateParameters(for: surfaceID)
            if surfaceID < 0 {
                item.hide()
            } else {
                imageView?.collisions = effectiveCollisions(
                    for: shell.surfaces[surfaceID],
                    shell: shell
                )
                if !item.isVisible {
                    item.show(activating: false)
                }
            }
            return
        }

        if surfaceID < 0 {
            item.hide()
            return
        }

        let rendered: (image: NSImage, view: SurfaceImageView) = if let cached = renderedLayerCache[
            surfaceID, renderedSurface: true
        ] {
            (cached, makeSurfaceImageView(image: cached, surfaceID: surfaceID, shell: shell))
        } else {
            try render(surfaceID: surfaceID, shell: shell)
        }
        if isRenderingBatched {
            needsViewPresentation = true
            pendingSurfaceView = rendered.view
        } else {
            item.contentView = rendered.view
            item.setContentSize(displaySize(for: rendered.image))
        }
        if !item.isVisible {
            item.show(activating: false)
        }
        imageView = rendered.view
        baseSurfaceID = surfaceID
        surfaceBaseImage = rendered.image
        baseImage = rendered.image
        if !animationClock.isSuspended {
            renderedLayerCache[surfaceID, renderedSurface: true] = rendered.image
        }
        persistentAnimationLayers.removeAll()
        restorePresentationAnchor(anchor)
        resumeSharedAnimations(from: sharedResumePoints)
        scheduleAutomaticAnimations()
    }

    private func resumeSharedAnimations(from patternOrders: [Int: Int]) {
        guard let definition = currentSurfaceDefinition else { return }
        for (animationID, patternOrder) in patternOrders {
            guard let animation = definition.animations.first(where: { $0.id == animationID }),
                  animation.options.contains("shared-index"),
                  animation.patterns.contains(where: { $0.order == patternOrder })
            else { continue }
            sharedAnimationStartOrders[animationID] = patternOrder
            _ = startAnimation(id: animationID, minimumFrameDurationMilliseconds: 0)
        }
    }

    private func applyInstantPersistentAnimation(id: Int) -> Bool {
        guard let shell,
              surfaceBaseImage != nil,
              let animation = animationsByID[id],
              animation.patterns.count == 1,
              let pattern = animation.patterns.first,
              pattern.waitMilliseconds == 0,
              pattern.surfaceID >= 0,
              let operation = animationCompositingOperation(for: pattern.method),
              let overlay = try? renderLayer(
                  surfaceID: pattern.surfaceID,
                  shell: shell,
                  visited: [],
                  ignoresTransparency: pattern.method.caseInsensitiveCompare("asis") == .orderedSame
              )
        else { return false }
        let offset = animationOffsets[id] ?? SurfacePoint(x: 0, y: 0)
        persistentAnimationLayers[id] = PersistentAnimationLayer(
            image: overlay,
            x: pattern.x + offset.x,
            y: pattern.y + offset.y,
            operation: operation,
            clipsToBaseAlpha: surfaceCompositingClipsToBaseAlpha(pattern.method)
        )
        needsBaseComposition = true
        redrawActiveAnimationFrames()
        return true
    }

    /// An immediate overlay followed by a delayed clear needs only one timer per surface.
    private func applyTimedOverlay(id: Int) -> Bool {
        guard let shell, let animation = animationsByID[id],
              animation.interval == "never", animation.options.isEmpty,
              animationTasks[id] == nil, !isBlockedByExclusiveAnimation(id),
              animation.patterns.count == 2
        else { return false }
        let visible = animation.patterns[0]
        let clear = animation.patterns[1]
        guard visible.method == "overlay", visible.surfaceID >= 0, visible.waitMilliseconds == 0,
              clear.method == "overlay", clear.surfaceID == -1, clear.waitMilliseconds > 0,
              let overlay = try? renderLayer(surfaceID: visible.surfaceID, shell: shell, visited: [])
        else { return false }
        let offset = animationOffsets[id] ?? SurfacePoint(x: 0, y: 0)
        activeAnimationFrames[id] = .overlay(PersistentAnimationLayer(
            image: overlay, x: visible.x + offset.x, y: visible.y + offset.y,
            operation: .sourceOver, clipsToBaseAlpha: false
        ))
        activeAnimationPatternOrders[id] = visible.order
        pausedOverlayDelays[id] = nil
        startOverlayTimer(id: id, delay: .milliseconds(clear.waitMilliseconds))
        scheduleAnimationRedraw()
        return true
    }

    private func startOverlayTimer(id: Int, delay: Duration) {
        if isRenderingBatched {
            overlayDeadlines[id] = nil
            pendingOverlayDelays[id] = delay
            return
        }
        let deadline = animationClock.elapsed + delay
        overlayDeadlines[id] = deadline
        scheduleOverlayExpiry(at: deadline)
    }

    func startPresentedOverlayTimers() {
        guard !pendingOverlayDelays.isEmpty else { return }
        let now = animationClock.elapsed
        for (id, delay) in pendingOverlayDelays {
            overlayDeadlines[id] = now + delay
        }
        pendingOverlayDelays.removeAll(keepingCapacity: true)
        if let nextDeadline = overlayDeadlines.values.min() {
            scheduleOverlayExpiry(at: nextDeadline)
        }
    }

    private func hasTimedOverlay(_ id: Int) -> Bool {
        overlayDeadlines[id] != nil || pendingOverlayDelays[id] != nil || pausedOverlayDelays[id] != nil
    }

    private var timedOverlayIDs: Set<Int> {
        Set(overlayDeadlines.keys).union(pendingOverlayDelays.keys).union(pausedOverlayDelays.keys)
    }

    private func scheduleOverlayExpiry(at deadline: Duration) {
        guard overlayTimerDeadline.map({ deadline < $0 }) ?? true
        else { return }
        overlayTimer?.cancel()
        overlayTimerDeadline = deadline
        overlayTimer = Task { [weak self] in
            guard let self, await animationClock.sleep(until: deadline), !Task.isCancelled else { return }
            overlayTimer = nil
            overlayTimerDeadline = nil
            let now = animationClock.elapsed
            let expired = overlayDeadlines.compactMap { $0.value <= now ? $0.key : nil }
            for id in expired {
                _ = removeTimedOverlay(id)
            }
            if !expired.isEmpty {
                scheduleAnimationRedraw()
            }
            if let nextDeadline = overlayDeadlines.values.min() {
                scheduleOverlayExpiry(at: nextDeadline)
            }
        }
    }

    @discardableResult
    private func removeTimedOverlay(_ id: Int) -> Bool {
        let deadline = overlayDeadlines.removeValue(forKey: id)
        let pending = pendingOverlayDelays.removeValue(forKey: id)
        let paused = pausedOverlayDelays.removeValue(forKey: id)
        guard deadline != nil || pending != nil || paused != nil else { return false }
        animationOwners[id] = nil
        activeAnimationFrames[id] = nil
        activeAnimationPatternOrders[id] = nil
        for waiter in overlayWaiters.removeValue(forKey: id)?.values ?? [:].values {
            waiter.resume()
        }
        return true
    }

    private func composePersistentLayers() {
        guard let surfaceBaseImage else { return }
        let order = if preservesDuplicateAnimationIDs {
            Array((currentSurfaceDefinition?.animations.map(\.id) ?? []).reversed())
        } else {
            persistentAnimationLayers.keys.filter { animationIndexByID[$0] != nil }.sorted {
                animationIndexByID[$0, default: 0] > animationIndexByID[$1, default: 0]
            }
        }
        baseImage = imageLoader.composite(base: surfaceBaseImage, layers: order.compactMap { animationID in
            guard let layer = persistentAnimationLayers[animationID] else { return nil }
            return SurfaceImageLoader.CompositeLayer(image: layer.image, x: layer.x, y: layer.y,
                                                     operation: layer.operation, clipsToBaseAlpha: layer.clipsToBaseAlpha)
        })
        needsBaseComposition = false
    }

    private struct PersistentAnimationLayer {
        let image: NSImage
        let x: Int
        let y: Int
        let operation: NSCompositingOperation
        let clipsToBaseAlpha: Bool
    }

    private enum ActiveAnimationFrame {
        case overlay(PersistentAnimationLayer)
        case base(NSImage)
        case move(x: Int, y: Int)
    }

    private func cancelAllAnimations() {
        overlayTimer?.cancel()
        overlayTimer = nil
        overlayTimerDeadline = nil
        for id in timedOverlayIDs {
            removeTimedOverlay(id)
        }
        rawAnimationBase = nil
        pendingAnimationRedraw?.cancel()
        pendingAnimationRedraw = nil
        for task in animationTasks.values {
            task.cancel()
        }
        animationTasks.removeAll()
        for clock in animationFrameClocks.values {
            clock.finish()
        }
        animationFrameClocks.removeAll()
        animationGenerations.removeAll()
        animationOwners.removeAll()
        activeAnimationFrames.removeAll()
        animationBaseExclusions.removeAll()
        activeAnimationScales.removeAll()
        activeAnimationPatternOrders.removeAll()
        sharedAnimationStartOrders.removeAll()
        currentAnimationID = nil
        pausedAnimationIDs.removeAll()
        for task in scriptAnimationTasks.values {
            task.cancel()
        }
        scriptAnimationTasks.removeAll()
        scriptAnimationLayers.removeAll()
        scriptBaseImage = nil
        scriptTranslation = SurfacePoint(x: 0, y: 0)
        refreshAnimationScale()
    }

    private func scheduleAnimationRedraw() {
        if activeAnimationFrames.count < 8 {
            redrawActiveAnimationFrames()
            return
        }
        guard !isRenderingBatched else { needsAnimationRedraw = true; return }
        guard pendingAnimationRedraw == nil else { return }
        pendingAnimationRedraw = Task { [weak self] in
            await Task.yield()
            guard !Task.isCancelled, let self else { return }
            pendingAnimationRedraw = nil
            redrawActiveAnimationFrames()
        }
    }

    private func redrawActiveAnimationFrames() {
        pendingAnimationRedraw?.cancel()
        pendingAnimationRedraw = nil
        guard !isRenderingBatched else { needsAnimationRedraw = true; return }
        needsAnimationRedraw = false
        if needsBaseComposition {
            composePersistentLayers()
        }
        guard let shell, let baseSurfaceID, let baseImage else { return }
        if activeAnimationFrames.isEmpty, scriptAnimationLayers.isEmpty,
           scriptBaseImage == nil, scriptTranslation.x == 0, scriptTranslation.y == 0
        {
            imageView?.collisions = effectiveCollisions(for: currentSurfaceDefinition, shell: shell)
            setAnimationImage(baseImage)
            return
        }
        let excludedAnimationIDs = animationBaseExclusions.values.reduce(into: Set<Int>()) {
            $0.formUnion($1)
        }
        let animations = currentSurfaceDefinition?.animations ?? []
        let enabled = shell.effectiveBindGroups(scope: scope, enabled: enabledBindGroups)
        let initialIDs = Set(initialAnimationCandidates.filter { animation in
            let interval = (animation.interval ?? "").lowercased()
            return interval.contains("bind") ? enabled.contains(animation.id) : interval.contains("runonce")
        }.map(\.id))
        let interleavesPersistentLayers = scriptBaseImage == nil && !activeAnimationFrames.isEmpty
            && (!persistentAnimationLayers.isEmpty || !initialIDs.isEmpty)
        if interleavesPersistentLayers, let surfaceBaseImage, rawAnimationBase?.source !== surfaceBaseImage {
            let raw = (try? render(surfaceID: baseSurfaceID, shell: shell, excludingInitialAnimations: initialIDs).image) ?? surfaceBaseImage
            rawAnimationBase = (source: surfaceBaseImage, image: raw)
        }
        var result = if interleavesPersistentLayers, let raw = rawAnimationBase?.image {
            raw
        } else if let scriptBaseImage {
            scriptBaseImage
        } else if excludedAnimationIDs.isEmpty {
            interleavesPersistentLayers ? (surfaceBaseImage ?? baseImage) : baseImage
        } else {
            (try? render(
                surfaceID: baseSurfaceID,
                shell: shell,
                excludingInitialAnimations: excludedAnimationIDs
            ).image) ?? baseImage
        }
        for layer in scriptAnimationLayers.values {
            result = imageLoader.composite(
                base: result,
                overlay: layer.image,
                x: layer.x,
                y: layer.y,
                operation: layer.operation,
                clipsToBaseAlpha: layer.clipsToBaseAlpha
            )
        }
        if scriptTranslation.x != 0 || scriptTranslation.y != 0 {
            result = imageLoader.translated(result, x: scriptTranslation.x, y: scriptTranslation.y)
        }
        var layers: [SurfaceImageLoader.CompositeLayer] = []
        func flushLayers() {
            result = imageLoader.composite(base: result, layers: layers)
            layers.removeAll(keepingCapacity: true)
        }
        let activeAnimations = if interleavesPersistentLayers || preservesDuplicateAnimationIDs {
            Array(animations.reversed())
        } else {
            activeAnimationFrames.keys.sorted {
                animationIndexByID[$0, default: 0] > animationIndexByID[$1, default: 0]
            }.compactMap { animationsByID[$0] }
        }
        for animation in activeAnimations {
            let retainedFrame = interleavesPersistentLayers ? persistentAnimationLayers[animation.id].map(ActiveAnimationFrame.overlay) : nil
            guard let frame = activeAnimationFrames[animation.id] ?? retainedFrame else {
                if interleavesPersistentLayers, initialIDs.contains(animation.id), !excludedAnimationIDs.contains(animation.id) {
                    flushLayers()
                    result = (try? applyInitialAnimationCanvas(
                        to: SurfaceImageCanvas(image: result), definition: currentSurfaceDefinition, shell: shell,
                        excludedAnimationIDs: excludedAnimationIDs, includedAnimationIDs: [animation.id], expands: false
                    ).image) ?? result
                }
                continue
            }
            switch frame {
            case let .overlay(layer):
                layers.append(.init(image: layer.image, x: layer.x, y: layer.y,
                                    operation: animation.options.contains("background") ? .destinationOver : layer.operation,
                                    clipsToBaseAlpha: animation.options.contains("background") ? false : layer.clipsToBaseAlpha))
            case let .base(image):
                flushLayers()
                if animation.options.contains("background") {
                    result = imageLoader.composite(base: result, overlay: image, x: 0, y: 0, operation: .destinationOver)
                } else {
                    result = image
                }
            case let .move(x, y):
                flushLayers()
                result = imageLoader.translated(result, x: x, y: y)
            }
        }
        flushLayers()
        let collisions = activeAnimations.reversed()
            .filter { activeAnimationFrames[$0.id] != nil }
            .flatMap(\.collisions)
        imageView?.collisions = effectiveCollisions(for: currentSurfaceDefinition, shell: shell) + collisions
        setAnimationImage(result)
    }

    func hide() {
        imageView?.cancelDrag()
        dragFeedback.hide()
        cancelAllAnimations()
        schedulerTask?.cancel()
        nijigenerateReactionTask?.cancel()
        nijigeneratePointerTask?.cancel()
        nijigenerateDragTask?.cancel()
        nijigenerateDragValue = (0, 0)
        nijigenerateReactionParameters.removeAll()
        if nijigenerateView != nil, let baseSurfaceID {
            applyNijigenerateParameters(for: baseSurfaceID)
        }
        item?.hide()
    }

    func discard() {
        animationClock.finish()
        hide()
        item?.discard()
        item = nil
        imageView = nil
        pendingSurfaceView = nil
        nijigenerateView = nil
        nijigenerateBaseSize = nil
        renderedLayerCache.removeAll()
        surfaceBaseImage = nil
        baseImage = nil
        pendingAnimationImage = nil
        persistentAnimationLayers.removeAll()
        shell = nil
    }

    func restore() {
        item?.show(activating: false)
        setPresentationHidden(false)
    }

    func setSuspended(_ suspended: Bool) {
        animationClock.setSuspended(suspended)
        imageView?.setRegionCacheSuspended(suspended)
        for (id, clock) in animationFrameClocks {
            clock.setSuspended(suspended || pausedAnimationIDs.contains(id))
        }
        if suspended {
            imageView?.cancelDrag()
            renderedLayerCache.removeAll()
            rawAnimationBase = nil
        }
        updateAnimatedImagePlayback()
        NijigenerateViewFactory.setSuspended(suspended, on: nijigenerateView)
        item?.alphaValue = presentationAlpha
    }

    private func updateAnimatedImagePlayback() {
        guard let imageView, let image = imageView.image else { return }
        imageView.animates = !animationClock.isSuspended && imageLoader.frameCount(of: image) > 1
    }

    func setPresentationHidden(_ hidden: Bool) {
        presentationHidden = hidden
        if hidden {
            imageView?.cancelDrag()
        }
        item?.alphaValue = presentationAlpha
        if nijigenerateView != nil,
           ProcessInfo.processInfo.environment["UTATANE_NIJIGENERATE_DIAGNOSTICS"] != nil
        {
            NSLog(
                "Utatane nijigenerate visibility applied: hidden=%d surfaceAlpha=%.3f dragging=%d windowAlpha=%.3f",
                hidden,
                surfaceAlpha,
                isDragging,
                item?.alphaValue ?? -1
            )
        }
    }

    func setAlpha(_ alpha: CGFloat?, durationMilliseconds: Int) async {
        if let alpha {
            surfaceAlpha = min(max(alpha, 0), 1)
        }
        guard let item else { return }
        let target = presentationAlpha
        guard durationMilliseconds > 0 else {
            item.alphaValue = target
            return
        }
        await item.animateAlphaValue(target, duration: Double(durationMilliseconds) / 1000)
        // Dragging or hiding may have changed while the animation was running.
        item.alphaValue = presentationAlpha
    }

    private var presentationHidden = false

    private var presentationAlpha: CGFloat {
        (presentationHidden || animationClock.isSuspended) ? 0 : surfaceAlpha * (isDragging ? 0.5 : 1)
    }

    func setDisplayScale(_ scale: CGFloat) {
        guard displayScale != scale else { return }
        let anchor = presentationAnchor
        displayScale = scale
        if let nijigenerateBaseSize, let item {
            let size = displaySize(forNijigenerateBaseSize: nijigenerateBaseSize)
            item.setContentSize(size)
            updateImageViewCoordinateScale()
            updateNijigenerateScale()
            restorePresentationAnchor(anchor)
            return
        }
        guard let shell, let baseSurfaceID, let item else { return }
        guard let rendered = try? render(surfaceID: baseSurfaceID, shell: shell) else { return }
        item.contentView = rendered.view
        item.setContentSize(displaySize(for: rendered.image))
        imageView = rendered.view
        baseImage = rendered.image
        restorePresentationAnchor(anchor)
        scheduleAutomaticAnimations()
    }

    func setAutomaticallyFitsLargeSurfaces(_ enabled: Bool) {
        let anchor = presentationAnchor
        automaticallyFitsLargeSurfaces = enabled
        guard let baseImage else { return }
        automaticFitScale = enabled
            ? automaticSurfaceFitScale(
                imageSize: baseImage.size,
                visibleSize: geometryProvider.mainScreen?.visibleFrame.size
            )
            : 1
        guard let item else { return }
        item.setContentSize(displaySize(for: baseImage))
        updateImageViewCoordinateScale()
        restorePresentationAnchor(anchor)
    }

    func setRuntimeScale(
        horizontal: CGFloat,
        vertical: CGFloat,
        durationMilliseconds: Int
    ) async {
        let anchor = presentationAnchor
        runtimeScaleX = horizontal
        runtimeScaleY = vertical
        if let nijigenerateBaseSize, let item {
            imageView?.flipsHorizontally = horizontal < 0
            imageView?.flipsVertically = vertical < 0
            updateImageViewCoordinateScale()
            updateNijigenerateScale()
            let targetSize = displaySize(forNijigenerateBaseSize: nijigenerateBaseSize)
            guard durationMilliseconds > 0 else {
                item.setContentSize(targetSize)
                restorePresentationAnchor(anchor)
                return
            }
            await item.animateContentSize(targetSize, duration: Double(durationMilliseconds) / 1000)
            restorePresentationAnchor(anchor)
            return
        }
        guard let shell, let baseSurfaceID, let item,
              let rendered = try? render(surfaceID: baseSurfaceID, shell: shell)
        else { return }
        let oldContentSize = item.contentView?.frame.size ?? item.contentSize
        rendered.view.frame = NSRect(origin: .zero, size: oldContentSize)
        rendered.view.autoresizingMask = [.width, .height]
        item.contentView = rendered.view
        imageView = rendered.view
        baseImage = rendered.image
        let targetSize = displaySize(for: rendered.image)
        guard durationMilliseconds > 0 else {
            item.setContentSize(targetSize)
            restorePresentationAnchor(anchor)
            scheduleAutomaticAnimations()
            return
        }
        await item.animateContentSize(targetSize, duration: Double(durationMilliseconds) / 1000)
        restorePresentationAnchor(anchor)
        scheduleAutomaticAnimations()
    }

    func setPlacement(locksToDesktopBottom: Bool, keepsOnScreen: Bool) {
        self.locksToDesktopBottom = locksToDesktopBottom
        self.keepsOnScreen = keepsOnScreen
        applyPlacementConstraints()
    }

    func setDesktopAlignment(_ alignment: SurfaceDesktopAlignment) {
        desktopAlignment = alignment
        applyPlacementConstraints()
    }

    func setFollowingWindow(_ following: Bool) {
        isFollowingWindow = following
        applyPlacementConstraints()
    }

    private var hasScriptRelativePlacement = false

    func setScriptRelativePlacement(_ relative: Bool) {
        guard hasScriptRelativePlacement != relative else { return }
        hasScriptRelativePlacement = relative
        applyPlacementConstraints()
    }

    private func applyPlacementConstraints() {
        imageView?.locksHorizontalMovement = isFollowingWindow || [.left, .right].contains(desktopAlignment)
        imageView?.locksVerticalMovement = isFollowingWindow || locksToDesktopBottom
            || [.top, .bottom].contains(desktopAlignment)
        item?.setPlacementPolicy(.init(
            edge: effectiveDesktopEdge,
            keepsOnScreen: keepsOnScreen
        ))
    }

    private var effectiveDesktopEdge: FloatingWindowPlacementPolicy.Edge? {
        if isFollowingWindow || (hasScriptRelativePlacement && desktopAlignment == .free) {
            return nil
        }
        if locksToDesktopBottom {
            return .bottom
        }
        return switch desktopAlignment {
        case .top: .top
        case .bottom: .bottom
        case .left: .left
        case .right: .right
        case .free: nil
        case .defaultValue: nil
        }
    }

    private func displaySize(for image: NSImage) -> NSSize {
        NSSize(
            width: max(1, image.size.width * effectiveDisplayScale * abs(effectiveRuntimeScaleX)),
            height: max(1, image.size.height * effectiveDisplayScale * abs(effectiveRuntimeScaleY))
        )
    }

    private func displaySize(forNijigenerateBaseSize size: NSSize) -> NSSize {
        NSSize(
            width: max(1, size.width * effectiveDisplayScale * abs(effectiveRuntimeScaleX)),
            height: max(1, size.height * effectiveDisplayScale * abs(effectiveRuntimeScaleY))
        )
    }

    private func updateNijigenerateScale(
        on view: NSView? = nil,
        contentScale: CGFloat? = nil
    ) {
        let contentInsetScale = contentScale ?? nijigenerateConfiguration.viewport.safeContentScale
        NijigenerateViewFactory.setScale(
            NSSize(
                width: contentInsetScale * effectiveDisplayScale * abs(effectiveRuntimeScaleX),
                height: contentInsetScale * effectiveDisplayScale * abs(effectiveRuntimeScaleY)
            ),
            on: view ?? nijigenerateView
        )
    }

    func setNijigenerateParameter(_ name: String, valueX: Double, valueY: Double) -> Bool {
        let applied = NijigenerateViewFactory.setParameter(
            name,
            valueX: valueX,
            valueY: valueY,
            on: nijigenerateView
        )
        if applied {
            nijigenerateParameterValues[name] = valueX
        }
        return applied
    }

    private func applyNijigenerateParameters(for surfaceID: Int) {
        for (name, value) in nijigenerateConfiguration.parameters(for: surfaceID) {
            _ = setNijigenerateParameter(name, valueX: value, valueY: 0)
        }
        for (name, value) in nijigenerateReactionParameters {
            _ = setNijigenerateParameter(name, valueX: value, valueY: 0)
        }
        if let drag = nijigenerateConfiguration.drag, nijigenerateDragTask == nil {
            nijigenerateDragValue = (0, 0)
            _ = setNijigenerateParameter(drag.parameter, valueX: 0, valueY: 0)
        }
    }

    private func handleNijigenerateReaction(
        kind: GhostMouseEvent.Kind,
        region: String?,
        button: Int
    ) {
        guard nijigenerateView != nil,
              let event = nijigenerateEventName(for: kind),
              let reaction = nijigenerateConfiguration.reactions.first(where: {
                  $0.matches(event: event, region: region, button: button)
              })
        else { return }

        nijigenerateReactionTask?.cancel()
        let duration = max(0, reaction.durationMilliseconds)
        nijigenerateReactionTask = Task { [weak self] in
            guard let self else { return }
            await animateNijigenerateReactionParameters(
                to: reaction.parameters,
                durationMilliseconds: reaction.transitionMilliseconds
            )
            guard !Task.isCancelled else { return }
            guard await animationClock.sleep(for: .milliseconds(duration)) else { return }
            guard !Task.isCancelled, let surfaceID = baseSurfaceID else { return }
            let baseParameters = nijigenerateConfiguration.parameters(for: surfaceID)
            let restoreValues = Dictionary(uniqueKeysWithValues: reaction.parameters.keys.map {
                ($0, baseParameters[$0] ?? 0)
            })
            await animateNijigenerateReactionParameters(
                to: restoreValues,
                durationMilliseconds: reaction.restoreMilliseconds
            )
            guard !Task.isCancelled else { return }
            nijigenerateReactionParameters.removeAll()
            applyNijigenerateParameters(for: surfaceID)
            nijigenerateReactionTask = nil
        }
    }

    private func updateNijigeneratePointer(x: Int, y: Int) {
        guard nijigenerateView != nil, let pointer = nijigenerateConfiguration.pointer else { return }
        nijigeneratePointerTask?.cancel()
        let target = pointer.values(x: x, y: y)
        let response = pointer.safeResponse
        let currentX = nijigenerateParameterValues[pointer.xParameter] ?? 0
        let currentY = nijigenerateParameterValues[pointer.yParameter] ?? 0
        _ = setNijigenerateParameter(
            pointer.xParameter,
            valueX: currentX + (target.x - currentX) * response,
            valueY: 0
        )
        _ = setNijigenerateParameter(
            pointer.yParameter,
            valueX: currentY + (target.y - currentY) * response,
            valueY: 0
        )
    }

    private func restoreNijigeneratePointer() {
        guard nijigenerateView != nil, let pointer = nijigenerateConfiguration.pointer else { return }
        nijigeneratePointerTask?.cancel()
        nijigeneratePointerTask = Task { [weak self] in
            guard let self else { return }
            await animateNijigenerateParameters(
                to: [pointer.xParameter: 0, pointer.yParameter: 0],
                durationMilliseconds: pointer.restoreMilliseconds,
                recordsReaction: false
            )
            guard !Task.isCancelled else { return }
            nijigeneratePointerTask = nil
        }
    }

    private func updateNijigenerateDrag(deltaX: Int, deltaY: Int) {
        guard nijigenerateView != nil, let drag = nijigenerateConfiguration.drag else { return }
        nijigenerateDragTask?.cancel()
        let value = drag.values(deltaX: deltaX, deltaY: deltaY)
        nijigenerateDragValue = value
        _ = setNijigenerateParameter(drag.parameter, valueX: value.x, valueY: value.y)
    }

    private func restoreNijigenerateDrag() {
        guard nijigenerateView != nil, let drag = nijigenerateConfiguration.drag else { return }
        nijigenerateDragTask?.cancel()
        let start = nijigenerateDragValue
        let frameCount = max(1, max(0, drag.restoreMilliseconds) / 16)
        nijigenerateDragTask = Task { [weak self] in
            guard let self else { return }
            var timeline = PlaybackTimeline(startedAt: animationClock.elapsed)
            for frame in 1 ... frameCount {
                guard !Task.isCancelled else { return }
                let remaining = 1 - Double(frame) / Double(frameCount)
                let value = (x: start.x * remaining, y: start.y * remaining)
                nijigenerateDragValue = value
                _ = setNijigenerateParameter(drag.parameter, valueX: value.x, valueY: value.y)
                if frame < frameCount {
                    let deadline = timeline.advance(by: .milliseconds(16), now: animationClock.elapsed)
                    guard await animationClock.sleep(until: deadline) else { return }
                }
            }
            guard !Task.isCancelled else { return }
            nijigenerateDragTask = nil
        }
    }

    private func animateNijigenerateReactionParameters(
        to targetValues: [String: Double],
        durationMilliseconds: Int
    ) async {
        await animateNijigenerateParameters(
            to: targetValues,
            durationMilliseconds: durationMilliseconds,
            recordsReaction: true
        )
    }

    private func animateNijigenerateParameters(
        to targetValues: [String: Double],
        durationMilliseconds: Int,
        recordsReaction: Bool
    ) async {
        let starts = targetValues.mapValues { _ in 0 }
            .merging(nijigenerateParameterValues) { _, current in current }
        let duration = max(0, durationMilliseconds)
        let frameCount = max(1, duration / 16)
        var timeline = PlaybackTimeline(startedAt: animationClock.elapsed)
        for frame in 1 ... frameCount {
            guard !Task.isCancelled else { return }
            let progress = Double(frame) / Double(frameCount)
            for (name, target) in targetValues {
                let start = starts[name] ?? 0
                let value = start + (target - start) * progress
                if recordsReaction {
                    nijigenerateReactionParameters[name] = value
                }
                _ = setNijigenerateParameter(name, valueX: value, valueY: 0)
            }
            if frame < frameCount {
                let deadline = timeline.advance(by: .milliseconds(16), now: animationClock.elapsed)
                guard await animationClock.sleep(until: deadline) else { return }
            }
        }
    }

    private func nijigenerateEventName(for kind: GhostMouseEvent.Kind) -> String? {
        switch kind {
        case .down: "down"
        case .up: "up"
        case .click: "click"
        case .doubleClick: "doubleClick"
        case let .multipleClick(count): "multipleClick:\(count)"
        case .enter: "enter"
        case .leave: "leave"
        case .hover: "hover"
        case .dragStart: "dragStart"
        case .dragEnd: "dragEnd"
        case .move: "move"
        case .enterAll, .leaveAll, .wheel: nil
        }
    }

    private var effectiveDisplayScale: CGFloat {
        automaticFitScale < 1 ? min(displayScale, automaticFitScale) : displayScale
    }

    private func updateImageViewCoordinateScale(on targetView: SurfaceImageView? = nil) {
        guard let targetView = targetView ?? imageView else { return }
        targetView.coordinateScaleX = max(
            .leastNonzeroMagnitude,
            effectiveDisplayScale * abs(effectiveRuntimeScaleX) * targetView.coordinateScaleMultiplierX
        )
        targetView.coordinateScaleY = max(
            .leastNonzeroMagnitude,
            effectiveDisplayScale * abs(effectiveRuntimeScaleY) * targetView.coordinateScaleMultiplierY
        )
    }

    private func refreshAnimationScale() {
        guard let item else { return }
        let anchor = presentationAnchor
        imageView?.flipsHorizontally = effectiveRuntimeScaleX < 0
        imageView?.flipsVertically = effectiveRuntimeScaleY < 0
        updateImageViewCoordinateScale()
        if let nijigenerateBaseSize {
            updateNijigenerateScale()
            item.setContentSize(displaySize(forNijigenerateBaseSize: nijigenerateBaseSize))
        } else if let baseImage {
            item.setContentSize(displaySize(for: baseImage))
        }
        restorePresentationAnchor(anchor)
    }

    private var presentationAnchor: NSPoint? {
        guard let origin = item?.frame.origin else { return nil }
        let offset = basePositionOffset
        return NSPoint(x: origin.x + offset.x, y: origin.y + offset.y)
    }

    private func restorePresentationAnchor(_ anchor: NSPoint?) {
        guard let anchor else { return }
        let offset = basePositionOffset
        item?.setFrameOrigin(NSPoint(x: anchor.x - offset.x, y: anchor.y - offset.y))
    }

    var onWindowDragDelta: ((_ delta: NSPoint) -> Void)?
    var onWindowMove: ((NSPoint, PresentationItemMoveReason) -> Void)?

    var windowNumber: Int? {
        item?.captureWindowNumber
    }

    func orderAbove(_ other: CharacterSurfaceController) {
        guard let item, let otherItem = other.item else { return }
        item.orderAbove(otherItem)
    }

    func moveBy(delta: NSPoint, reason: PresentationItemMoveReason) {
        guard let item else { return }
        let currentOrigin = item.frame.origin
        item.setFrameOrigin(
            NSPoint(x: currentOrigin.x + delta.x, y: currentOrigin.y + delta.y),
            reason: reason
        )
    }

    func center() {
        item?.center()
    }

    func setOrigin(_ origin: NSPoint) {
        item?.setFrameOrigin(origin)
    }

    func moveOrigin(to targetOrigin: NSPoint, durationMilliseconds: Int) async {
        guard let item else { return }
        guard durationMilliseconds > 0 else {
            item.setFrameOrigin(targetOrigin)
            return
        }
        await item.animateFrameOrigin(targetOrigin, duration: Double(durationMilliseconds) / 1000)
    }

    private func render(
        surfaceID: Int,
        shell: ShellDefinition,
        excludingInitialAnimations excludedAnimationIDs: Set<Int> = []
    ) throws -> (image: NSImage, view: SurfaceImageView) {
        let definition = shell.surfaces[surfaceID]
        let image: NSImage
        let isAnimationOnly = definition?.elements.isEmpty == true
            && definition?.animations.isEmpty == false
            && (try? shellLoader.loadSurface(id: surfaceID, from: shell.directory)) == nil
        do {
            if let elements = definition?.elements, !elements.isEmpty {
                image = try render(elements: elements, shell: shell)
            } else if isAnimationOnly {
                image = NSImage(size: NSSize(width: 1, height: 1))
            } else {
                let surface = try shellLoader.loadSurface(id: surfaceID, from: shell.directory)
                image = try imageLoader.load(
                    surface,
                    usesSelfAlpha: shell.usesSelfAlpha,
                    usesFullSelfAlpha: shell.usesFullSelfAlpha
                )
            }
        } catch let error as ShellError {
            guard case .missingSurface = error,
                  let elements = definition?.elements,
                  !elements.isEmpty
            else { throw error }
            image = try render(elements: elements, shell: shell)
        }
        let boundImage = if isAnimationOnly {
            try applyInitialAnimationCanvas(
                to: SurfaceImageCanvas(image: image), definition: definition, shell: shell,
                excludedAnimationIDs: excludedAnimationIDs, expands: true
            ).croppedFromZero(loader: imageLoader)
        } else {
            try applyInitialAnimations(
                to: image, definition: definition, shell: shell,
                excludedAnimationIDs: excludedAnimationIDs
            )
        }
        return (boundImage, makeSurfaceImageView(image: boundImage, surfaceID: surfaceID, shell: shell))
    }

    private func makeSurfaceImageView(image: NSImage, surfaceID: Int, shell: ShellDefinition) -> SurfaceImageView {
        let scaledSize = displaySize(for: image)
        let imageView = SurfaceImageView(frame: NSRect(origin: .zero, size: scaledSize))
        imageView.image = image
        imageView.animates = !animationClock.isSuspended && imageLoader.frameCount(of: image) > 1
        imageView.imageAlignment = .alignCenter
        imageView.imageScaling = .scaleAxesIndependently
        configureInteractionView(imageView, definition: shell.surfaces[surfaceID], shell: shell)
        return imageView
    }

    private func configureInteractionView(
        _ imageView: SurfaceImageView,
        definition: SurfaceDefinition?,
        shell: ShellDefinition
    ) {
        imageView.coordinateScaleX = max(.leastNonzeroMagnitude, effectiveDisplayScale * abs(effectiveRuntimeScaleX))
        imageView.coordinateScaleY = max(.leastNonzeroMagnitude, effectiveDisplayScale * abs(effectiveRuntimeScaleY))
        imageView.flipsHorizontally = effectiveRuntimeScaleX < 0
        imageView.flipsVertically = effectiveRuntimeScaleY < 0
        imageView.locksHorizontalMovement = isFollowingWindow || [.left, .right].contains(desktopAlignment)
        imageView.locksVerticalMovement = isFollowingWindow || locksToDesktopBottom
            || [.top, .bottom].contains(desktopAlignment)
        imageView.isMovementLocked = isMovementLocked
        imageView.hoverDelay = interactionHoverDelay
        imageView.collisions = effectiveCollisions(for: definition, shell: shell)
        imageView.cursorOverrides = cursorOverrides
        imageView.cursorDefinitions = shell.cursorDefinitions[scope] ?? []
        imageView.tooltipDefinitions = shell.tooltips[scope] ?? [:]
        imageView.shellDirectory = shell.directory
        imageView.setRegionCacheSuspended(animationClock.isSuspended)
        imageView.setCollisionMode(collisionMode.enabled, showsNames: collisionMode.showsNames)
        imageView.onMouseClick = { [weak self] region in
            self?.onMouseClick?(region)
        }
        imageView.onMouseEvent = { [weak self] kind, region, x, y, button in
            guard let self else { return }
            handleNijigenerateReaction(kind: kind, region: region, button: button)
            onMouseEvent?(
                GhostMouseEvent(
                    kind: kind,
                    scope: scope,
                    region: region,
                    x: x,
                    y: y,
                    button: button
                )
            )
        }
        imageView.onMouseGesture = { [weak self] gesture in
            guard let self else { return }
            onMouseGesture?(GhostMouseGestureEvent(
                scope: scope,
                x: gesture.x,
                y: gesture.y,
                region: gesture.region,
                startX: gesture.startX,
                startY: gesture.startY,
                startRegion: gesture.startRegion,
                direction: gesture.direction,
                angle: gesture.angle
            ))
        }
        imageView.onPointerMove = { [weak self] x, y in
            self?.updateNijigeneratePointer(x: x, y: y)
        }
        imageView.onPointerExit = { [weak self] in
            self?.restoreNijigeneratePointer()
        }
        imageView.parameterDragRegion = nijigenerateConfiguration.drag?.region
        imageView.onParameterDragUpdate = { [weak self] deltaX, deltaY in
            self?.updateNijigenerateDrag(deltaX: deltaX, deltaY: deltaY)
        }
        imageView.onParameterDragEnd = { [weak self] in
            self?.restoreNijigenerateDrag()
        }
        imageView.contextMenuAppearance = { [weak self] in self?.contextMenuAppearance?() }
        imageView.prepareContextMenu = { [weak self] in await self?.prepareContextMenu?() }
        imageView.contextMenuItems = { [weak self] in
            self?.contextMenuItems?() ?? []
        }
        imageView.onNarDrop = { [weak self] urls in
            self?.onNarDrop?(urls)
        }
        imageView.onFileDropping = { [weak self] urls in
            self?.onFileDropping?(urls)
        }
        imageView.onFileDrop = { [weak self] urls in
            self?.onFileDrop?(urls)
        }
        imageView.onURLDropping = { [weak self] url in self?.onURLDropping?(url) }
        imageView.onURLDrop = { [weak self] url in self?.onURLDrop?(url) }
        imageView.onTextDrop = { [weak self] value in self?.onTextDrop?(value) }
        imageView.onWindowDragDelta = { [weak self] delta in
            self?.onWindowDragDelta?(delta)
        }
        imageView.presentationFrame = { [weak self] in self?.item?.frame }
        imageView.setPresentationOrigin = { [weak self] origin in
            self?.item?.setFrameOrigin(origin, reason: .userInteraction)
        }
        imageView.onDragUpdate = { [weak self] startOrigin, pointer in
            guard let self else { return }
            isDragging = startOrigin != nil
            item?.alphaValue = presentationAlpha
            if let startOrigin, let pointer, let frame = item?.frame, !presentationHidden {
                dragFeedback.show(SurfaceDragPosition(
                    frame: frame, startOrigin: startOrigin,
                    desktopTop: geometryProvider.mainScreen?.frame.maxY ?? 0
                ), near: pointer)
            } else {
                dragFeedback.hide()
            }
        }
    }

    private func render(elements: [SurfaceElement], shell: ShellDefinition) throws -> NSImage {
        try renderCanvas(elements: elements, shell: shell, expands: false).image
    }

    private func renderCanvas(elements: [SurfaceElement], shell: ShellDefinition, expands: Bool) throws -> SurfaceImageCanvas {
        var result: SurfaceImageCanvas?
        for element in elements {
            let ignoresTransparency = element.method.caseInsensitiveCompare("asis") == .orderedSame
            // SSP treats drawing methods that do not apply to element definitions
            // as overlay. `asis` is also overlay, but loads its pixels without alpha.
            let operation = surfaceCompositingOperation(for: element.method) ?? .sourceOver
            let overlay: NSImage
            do {
                let source = try imageLoader.load(
                    shellLoader.loadElement(filename: element.filename, from: shell.directory),
                    usesSelfAlpha: shell.usesSelfAlpha,
                    usesFullSelfAlpha: shell.usesFullSelfAlpha,
                    ignoresTransparency: ignoresTransparency
                )
                overlay = imageLoader.applyingDrawingOptions(to: source, clipping: element.clipping, alpha: element.alpha)
            } catch let error as ShellError {
                guard case .missingElement = error else { throw error }
                continue
            }
            if let base = result {
                result = try base.compositing(
                    SurfaceImageCanvas(image: overlay),
                    x: element.x,
                    y: element.y,
                    operation: operation,
                    clipsToBaseAlpha: surfaceCompositingClipsToBaseAlpha(element.method),
                    expands: true, loader: imageLoader
                )
            } else {
                result = SurfaceImageCanvas(image: overlay, origin: NSPoint(x: element.x, y: element.y))
            }
        }
        guard let result else {
            if let first = elements.first {
                throw ShellError.missingElement(filename: first.filename, directory: shell.directory)
            }
            throw ShellError.missingSurface(id: -1, directory: shell.directory)
        }
        return expands ? result : SurfaceImageCanvas(image: result.croppedFromZero(loader: imageLoader))
    }

    private func applyInitialAnimations(
        to base: NSImage,
        definition: SurfaceDefinition?,
        shell: ShellDefinition,
        visited: Set<Int> = [],
        excludedAnimationIDs: Set<Int> = []
    ) throws -> NSImage {
        try applyInitialAnimationCanvas(to: SurfaceImageCanvas(image: base), definition: definition,
                                        shell: shell, visited: visited, excludedAnimationIDs: excludedAnimationIDs,
                                        expands: false).image
    }

    private func applyInitialAnimationCanvas(
        to base: SurfaceImageCanvas,
        definition: SurfaceDefinition?,
        shell: ShellDefinition,
        visited: Set<Int> = [],
        excludedAnimationIDs: Set<Int> = [],
        includedAnimationIDs: Set<Int>? = nil,
        expands: Bool
    ) throws -> SurfaceImageCanvas {
        guard let definition else { return base }
        let enabled = shell.effectiveBindGroups(scope: scope, enabled: enabledBindGroups)
        let eligibleAnimations = definition.animations.filter { animation in
            guard !excludedAnimationIDs.contains(animation.id) else { return false }
            let interval = animation.interval?.lowercased() ?? ""
            let isBound = interval.contains("bind")
            return (interval.contains("runonce") && !isBound)
                || (isBound && enabled.contains(animation.id))
        }
        let eligibleBindAnimations = Dictionary(uniqueKeysWithValues: eligibleAnimations.compactMap { animation in
            (animation.interval ?? "").lowercased().contains("bind")
                ? (animation.id, animation)
                : nil
        })
        let insertedAnimationIDs = Set(eligibleAnimations.flatMap { animation in
            animation.patterns.flatMap { pattern in
                pattern.method.caseInsensitiveCompare("insert") == .orderedSame
                    ? pattern.targetAnimationIDs
                    : []
            }
        }).intersection(eligibleBindAnimations.keys)

        func composite(
            animation: SurfaceAnimation,
            onto image: SurfaceImageCanvas,
            ancestry: Set<Int>
        ) throws -> SurfaceImageCanvas {
            guard !ancestry.contains(animation.id) else { return image }
            var result = image
            let isBackground = animation.options.contains("background")
            let patterns = animation.patterns.sorted(by: { $0.order < $1.order })
            for (index, pattern) in patterns.enumerated() where pattern.waitMilliseconds == 0 {
                let method = pattern.method.lowercased()
                if method == "insert" {
                    for targetID in pattern.targetAnimationIDs {
                        guard let target = eligibleBindAnimations[targetID] else { continue }
                        result = try composite(
                            animation: target,
                            onto: result,
                            ancestry: ancestry.union([animation.id])
                        )
                    }
                    continue
                }
                guard pattern.surfaceID >= 0 else { continue }
                let operation: NSCompositingOperation
                if method == "base", index == 0 {
                    operation = isBackground ? .destinationOver : .copy
                } else if let compositingOperation = animationCompositingOperation(for: method) {
                    operation = isBackground ? .destinationOver : compositingOperation
                } else {
                    continue
                }
                let overlay: SurfaceImageCanvas
                do {
                    overlay = try renderLayerCanvas(
                        surfaceID: pattern.surfaceID,
                        shell: shell,
                        visited: visited,
                        ignoresTransparency: method == "asis", expands: expands
                    )
                } catch ShellError.missingElement where method != "base" {
                    // An optional layer can itself be composed entirely of missing parts.
                    continue
                }
                if method == "base", index == 0, !isBackground {
                    result = overlay
                    continue
                }
                result = try result.compositing(
                    overlay,
                    x: pattern.x,
                    y: pattern.y,
                    operation: operation,
                    clipsToBaseAlpha: isBackground ? false : surfaceCompositingClipsToBaseAlpha(method),
                    expands: expands, loader: imageLoader
                )
            }
            return result
        }

        var result = base
        // `definition.animations` is ordered from front to back according to
        // animation-sort. Compositing must paint the backmost layer first.
        for animation in eligibleAnimations.reversed() where !insertedAnimationIDs.contains(animation.id)
            && (includedAnimationIDs?.contains(animation.id) ?? true)
        {
            result = try composite(animation: animation, onto: result, ancestry: [])
        }
        return result
    }

    private func renderLayer(
        surfaceID: Int,
        shell: ShellDefinition,
        visited: Set<Int>,
        ignoresTransparency: Bool = false
    ) throws -> NSImage {
        try renderLayerCanvas(surfaceID: surfaceID, shell: shell, visited: visited,
                              ignoresTransparency: ignoresTransparency, expands: false).image
    }

    private func renderLayerCanvas(
        surfaceID: Int, shell: ShellDefinition, visited: Set<Int>,
        ignoresTransparency: Bool = false, expands: Bool
    ) throws -> SurfaceImageCanvas {
        guard !visited.contains(surfaceID) else {
            throw ShellError.missingSurface(id: surfaceID, directory: shell.directory)
        }
        if !expands, let cached = renderedLayerCache[surfaceID, ignoresTransparency] {
            return SurfaceImageCanvas(image: cached)
        }
        // A self-referencing animation can ask for the currently displayed
        // surface after its source file has gone away. Keep using the rendered
        // base, while storing it separately from ordinary source layers.
        if !expands, !ignoresTransparency, surfaceID == baseSurfaceID,
           let rendered = renderedLayerCache[surfaceID, renderedSurface: true]
        {
            return SurfaceImageCanvas(image: rendered)
        }
        let result: SurfaceImageCanvas
        if let asset = try? shellLoader.loadSurface(id: surfaceID, from: shell.directory) {
            result = try SurfaceImageCanvas(image: imageLoader.load(
                asset,
                usesSelfAlpha: shell.usesSelfAlpha,
                usesFullSelfAlpha: shell.usesFullSelfAlpha,
                ignoresTransparency: ignoresTransparency
            ))
        } else {
            guard let definition = shell.surfaces[surfaceID],
                  !definition.elements.isEmpty || !definition.animations.isEmpty
            else {
                throw ShellError.missingSurface(id: surfaceID, directory: shell.directory)
            }
            let base = try definition.elements.isEmpty
                ? SurfaceImageCanvas(image: NSImage(size: NSSize(width: 1, height: 1)))
                : renderCanvas(elements: definition.elements, shell: shell, expands: expands)
            let rendered = try applyInitialAnimationCanvas(
                to: base,
                definition: definition,
                shell: shell,
                visited: visited.union([surfaceID]), expands: expands || definition.elements.isEmpty
            )
            let cropped = definition.elements.isEmpty
                ? SurfaceImageCanvas(image: rendered.croppedFromZero(loader: imageLoader)) : rendered
            result = try ignoresTransparency
                ? SurfaceImageCanvas(image: imageLoader.applyingOpaqueAlpha(to: cropped.image), origin: cropped.origin)
                : cropped
        }
        if !expands, !animationClock.isSuspended {
            renderedLayerCache[surfaceID, ignoresTransparency] = result.image
        }
        return result
    }

    private func makePresentationItem() -> any PresentationItem {
        var previousOrigin: NSPoint?
        let constrainsToVisibleFrame = keepsOnScreen
        let item = presentationHost.makeItem(
            kind: .surface,
            title: "Ghost Surface \(scope)",
            restoredOrigin: { [weak self, positionStore, scope] coordinateSpace, itemSize, visibleFrames in
                positionStore.restoredOrigin(
                    for: .surface,
                    scope: scope,
                    windowSize: itemSize,
                    visibleFrames: visibleFrames,
                    constrainsToVisibleFrame: constrainsToVisibleFrame,
                    coordinateSpace: coordinateSpace,
                    anchorOffset: self?.basePositionOffset
                )
            },
            onMove: { [weak self, positionStore, geometryProvider, scope] origin, reason in
                if reason == .userInteraction {
                    positionStore.save(
                        origin,
                        for: .surface,
                        scope: scope,
                        coordinateSpace: geometryProvider.coordinateSpace,
                        anchorOffset: self?.basePositionOffset
                    )
                }
                let oldOrigin = previousOrigin
                previousOrigin = origin
                if reason != .rehost, let oldOrigin, oldOrigin != origin {
                    self?.onWindowMove?(
                        NSPoint(x: origin.x - oldOrigin.x, y: origin.y - oldOrigin.y),
                        reason
                    )
                }
            },
            onCancel: { [weak self] in self?.imageView?.cancelDrag() }
        )
        item.setPlacementPolicy(.init(edge: effectiveDesktopEdge, keepsOnScreen: keepsOnScreen))
        item.setStaysOnTop(stayOnTop)
        return item
    }

    private var currentSurfaceDefinition: SurfaceDefinition? {
        guard let baseSurfaceID else { return nil }
        return shell?.surfaces[baseSurfaceID]
    }

    var balloonOffset: NSPoint {
        guard let definition = currentSurfaceDefinition else { return .zero }
        let offset = definition.scopeBalloonOffsets[scope] ?? definition.balloonOffset ?? SurfacePoint(x: 0, y: 0)
        return NSPoint(
            x: Double(offset.x) * effectiveDisplayScale * abs(effectiveRuntimeScaleX),
            y: Double(offset.y) * effectiveDisplayScale * abs(effectiveRuntimeScaleY)
        )
    }

    private func scheduleAutomaticAnimations() {
        let enabled = shell.map { $0.effectiveBindGroups(scope: scope, enabled: enabledBindGroups) } ?? []
        let animations = currentSurfaceDefinition?.animations.filter { animation in
            let interval = animation.interval?.lowercased() ?? ""
            let components = Set(interval.split(separator: "+").map(String.init))
            guard !components.isDisjoint(with: ["sometimes", "rarely", "random", "periodic", "always"]) else {
                return false
            }
            guard components.contains("bind") else { return true }
            // SERIKO shells commonly pair a default static group (100) with
            // its automatic blink group (101).
            return enabled.contains(animation.id) || enabled.contains(animation.id - 1)
        } ?? []
        guard !animations.isEmpty else { return }

        schedulerTask = Task { [weak self] in
            var elapsedSeconds: [Int: Int] = [:]
            guard let clock = self?.animationClock else { return }
            var deadline = clock.elapsed + .seconds(1)
            while !Task.isCancelled {
                guard await clock.sleep(until: deadline), let self else { return }
                deadline += .seconds(1)
                if deadline < clock.elapsed {
                    deadline = clock.elapsed + .seconds(1)
                }
                let ready = animations.filter { animation in
                    let components = Set((animation.interval ?? "").lowercased().split(separator: "+").map(String.init))
                    elapsedSeconds[animation.id, default: 0] += 1
                    if components.contains("always") {
                        return true
                    }
                    if let denominator = automaticAnimationRandomDenominator(
                        components: components,
                        parameter: animation.intervalParameter
                    ) {
                        return Int.random(in: 0 ..< denominator) == 0
                    }
                    if components.contains("periodic"),
                       elapsedSeconds[animation.id, default: 0] >= max(animation.intervalParameter ?? 1, 1)
                    {
                        elapsedSeconds[animation.id] = 0
                        return true
                    }
                    return false
                }
                for animation in ready where animationTasks[animation.id] == nil {
                    _ = startAnimation(
                        id: animation.id,
                        minimumFrameDurationMilliseconds: 0
                    )
                }
            }
        }
    }

    private func prepareAnimationBase(_ animation: SurfaceAnimation) -> Set<Int> {
        let stoppedAnimationIDs = Set(animation.patterns.flatMap { pattern in
            ["stop", "alternativestop", "parallelstop"].contains(pattern.method.lowercased())
                ? pattern.targetAnimationIDs
                : []
        })
        let isInitiallyComposited = (animation.interval ?? "").lowercased().split(separator: "+").contains("bind")
        let excludedAnimationIDs = stoppedAnimationIDs.union([animation.id])
        animationBaseExclusions[animation.id] = stoppedAnimationIDs.isEmpty && !isInitiallyComposited
            ? []
            : excludedAnimationIDs
        return excludedAnimationIDs
    }

    private func run(
        _ animation: SurfaceAnimation,
        minimumFrameDurationMilliseconds: Int = 0,
        excludedAnimationIDs: Set<Int>,
        frameClock: SuspensionClock
    ) async {
        guard !Task.isCancelled, let shell,
              imageView != nil
        else { return }

        let startOrder = sharedAnimationStartOrders.removeValue(forKey: animation.id)
        let patterns = if let startOrder,
                          let startIndex = animation.patterns.firstIndex(where: { $0.order == startOrder })
        {
            Array(animation.patterns[startIndex...])
        } else {
            animation.patterns
        }
        var timeline = PlaybackTimeline(startedAt: frameClock.elapsed)
        for pattern in patterns {
            guard await frameClock.waitUntilActive() else { return }
            activeAnimationPatternOrders[animation.id] = pattern.order
            let offset = animationOffsets[animation.id] ?? SurfacePoint(x: 0, y: 0)
            let method = pattern.method.lowercased()

            if method == "import", let fileName = pattern.fileName {
                guard await waitForAnimationFrame(
                    milliseconds: max(pattern.waitMilliseconds, minimumFrameDurationMilliseconds),
                    clock: frameClock,
                    timeline: &timeline
                ) else { return }
                do {
                    let url = try shellLoader.loadAnimation(filename: fileName, from: shell.directory)
                    let imported = try imageLoader.importAnimation(at: url)
                    activeAnimationFrames[animation.id] = .overlay(PersistentAnimationLayer(
                        image: imported.image,
                        x: pattern.x + offset.x,
                        y: pattern.y + offset.y,
                        operation: .sourceOver,
                        clipsToBaseAlpha: false
                    ))
                    scheduleAnimationRedraw()
                    // Imported media must retain its full playback duration after decoding.
                    timeline = PlaybackTimeline(startedAt: frameClock.elapsed)
                    guard await waitForAnimationFrame(
                        milliseconds: imported.durationMilliseconds,
                        clock: frameClock,
                        timeline: &timeline
                    ) else { return }
                    activeAnimationFrames[animation.id] = nil
                    scheduleAnimationRedraw()
                } catch {
                    continue
                }
                continue
            } else if method == "start" {
                startControlledAnimations(pattern.targetAnimationIDs.prefix(1), sourceID: animation.id)
            } else if method == "stop" {
                stopControlledAnimations(pattern.targetAnimationIDs.prefix(1), sourceID: animation.id)
            } else if method == "alternativestart" {
                if let id = pattern.targetAnimationIDs.randomElement() {
                    startControlledAnimations([id], sourceID: animation.id)
                }
            } else if method == "alternativestop" {
                if let id = pattern.targetAnimationIDs.randomElement() {
                    stopControlledAnimations([id], sourceID: animation.id)
                }
            } else if method == "parallelstart" {
                startControlledAnimations(pattern.targetAnimationIDs, sourceID: animation.id)
            } else if method == "parallelstop" {
                stopControlledAnimations(pattern.targetAnimationIDs, sourceID: animation.id)
            } else if method == "insert" {
                continue
            } else if method == "scaling" {
                let scaleX = CGFloat(pattern.scaleXPercent ?? Double(pattern.x)) / 100
                let scaleY = CGFloat(pattern.scaleYPercent ?? Double(pattern.y)) / 100
                activeAnimationScales[animation.id] = (x: scaleX, y: scaleY)
                refreshAnimationScale()
            } else if method == "move" {
                activeAnimationFrames[animation.id] = .move(
                    x: pattern.x + offset.x,
                    y: pattern.y + offset.y
                )
                scheduleAnimationRedraw()
            } else if pattern.surfaceID < 0 {
                activeAnimationFrames[animation.id] = nil
                scheduleAnimationRedraw()
            } else if pattern.method.lowercased() == "base" {
                do {
                    let frameBase = try render(
                        surfaceID: pattern.surfaceID,
                        shell: shell,
                        excludingInitialAnimations: excludedAnimationIDs
                    ).image
                    activeAnimationFrames[animation.id] = .base(frameBase)
                    scheduleAnimationRedraw()
                } catch {
                    continue
                }
            } else if let operation = animationCompositingOperation(for: pattern.method) {
                do {
                    let overlay = try renderLayer(
                        surfaceID: pattern.surfaceID,
                        shell: shell,
                        visited: [],
                        ignoresTransparency: pattern.method.caseInsensitiveCompare("asis") == .orderedSame
                    )
                    activeAnimationFrames[animation.id] = .overlay(PersistentAnimationLayer(
                        image: overlay,
                        x: pattern.x + offset.x,
                        y: pattern.y + offset.y,
                        operation: operation,
                        clipsToBaseAlpha: surfaceCompositingClipsToBaseAlpha(pattern.method)
                    ))
                    scheduleAnimationRedraw()
                } catch {
                    continue
                }
            }

            guard await waitForAnimationFrame(
                milliseconds: max(pattern.waitMilliseconds, minimumFrameDurationMilliseconds),
                clock: frameClock,
                timeline: &timeline
            ) else { return }
        }
    }

    private func waitForAnimationFrame(milliseconds: Int, clock: SuspensionClock,
                                       timeline: inout PlaybackTimeline) async -> Bool
    {
        guard milliseconds > 0 else { return await clock.waitUntilActive() }
        let deadline = timeline.advance(by: .milliseconds(milliseconds), now: clock.elapsed)
        return await clock.sleep(until: deadline)
    }

    private func startControlledAnimations(_ ids: some Sequence<Int>, sourceID: Int) {
        for id in Set(ids) where id != sourceID && animationTasks[id] == nil {
            _ = startAnimation(id: id, minimumFrameDurationMilliseconds: 0)
        }
    }

    private func isExclusive(_ animation: SurfaceAnimation) -> Bool {
        animation.options.contains("exclusive")
            && !(animation.interval ?? "").lowercased().split(separator: "+").contains("bind")
    }

    private func isBlockedByExclusiveAnimation(_ animationID: Int) -> Bool {
        exclusiveAnimations.contains { active in
            guard active.id != animationID, animationTasks[active.id] != nil else { return false }
            return active.exclusiveAnimationIDs?.contains(animationID) ?? true
        }
    }

    private func stopControlledAnimations(_ ids: some Sequence<Int>, sourceID: Int) {
        for id in Set(ids) where id != sourceID {
            stopAnimation(id: id)
        }
    }

    private func effectiveCollisions(for definition: SurfaceDefinition?, shell: ShellDefinition) -> [SurfaceCollision] {
        guard let definition else { return [] }
        let enabled = shell.effectiveBindGroups(scope: scope, enabled: enabledBindGroups)
        guard !enabled.isEmpty else { return definition.collisions }
        let bound = definition.animations.filter {
            ($0.interval ?? "").lowercased().split(separator: "+").contains("bind")
                && (enabled.contains($0.id) || enabled.contains($0.id - 1))
        }.flatMap(\.collisions)
        return bound + definition.collisions
    }

    private func setAnimationImage(_ image: NSImage) {
        if isRepaintLocked {
            pendingAnimationImage = image
        } else {
            imageView?.image = image
            imageView?.animates = !animationClock.isSuspended && imageLoader.frameCount(of: image) > 1
        }
    }
}

func surfaceCompositingOperation(for method: String) -> NSCompositingOperation? {
    let method = method.lowercased()
    if method == "overlay-fast" || method == "overlayfast" {
        // SERIKO overlay-fast clips the new layer to the base layer's alpha.
        return .sourceAtop
    }
    let baseMethod = method.hasSuffix("-fast") ? String(method.dropLast("-fast".count)) : method
    return switch baseMethod {
    case "overlay", "auto", "bind", "add":
        .sourceOver
    case "blend-multiply", "overlaymultiply":
        .multiply
    case "blend-screen", "overlayscreen":
        .screen
    case "blend-overlay":
        .overlay
    case "blend-add", "blend-add-glow":
        .plusLighter
    case "blend-soft-light":
        .softLight
    case "blend-hard-light", "blend-vivid-light", "blend-linear-light", "blend-pin-light", "blend-hard-mix":
        .hardLight
    case "blend-color-dodge", "blend-color-dodge-glow":
        .colorDodge
    case "blend-color":
        .color
    case "blend-luminosity":
        .luminosity
    case "blend-hue":
        .hue
    case "blend-saturation":
        .saturation
    case "blend-darken", "blend-darker-color", "blend-linear-burn", "blend-subtract":
        .darken
    case "blend-lighten", "blend-lighter-color", "blend-divide":
        .lighten
    case "blend-color-burn":
        .colorBurn
    case "blend-difference":
        .difference
    case "blend-exclusion":
        .exclusion
    case "replace":
        .copy
    case "interpolate":
        .destinationOver
    case "reduce":
        .destinationIn
    default:
        nil
    }
}

func animationCompositingOperation(for method: String) -> NSCompositingOperation? {
    if method.caseInsensitiveCompare("asis") == .orderedSame {
        return .sourceOver
    }
    return surfaceCompositingOperation(for: method)
}

func surfaceCompositingClipsToBaseAlpha(_ method: String) -> Bool {
    let method = method.lowercased()
    return method == "overlaymultiply" || (method.hasPrefix("blend-") && method.hasSuffix("-fast"))
}

private final class NijigenerateSurfaceContainerView: NSView {
    override var isOpaque: Bool {
        false
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

private struct SurfaceMouseGesture {
    var x: Int
    var y: Int
    var region: String?
    var startX: Int
    var startY: Int
    var startRegion: String?
    var direction: String
    var angle: Int
}

private final class SurfaceImageView: NSImageView {
    var collisions: [SurfaceCollision] = []
    var cursorOverrides: [String: String] = [:]
    var cursorDefinitions: [SurfaceCursorDefinition] = []
    var tooltipDefinitions: [String: String] = [:]
    var shellDirectory: URL? {
        didSet {
            guard shellDirectory != oldValue else { return }
            regionMaskCache.removeAll()
        }
    }

    var coordinateScaleX: CGFloat = 1
    var coordinateScaleY: CGFloat = 1
    var coordinateScaleMultiplierX: CGFloat = 1
    var coordinateScaleMultiplierY: CGFloat = 1
    var coordinateOffsetX: CGFloat = 0
    var coordinateOffsetY: CGFloat = 0
    var flipsHorizontally = false
    var flipsVertically = false
    var onMouseClick: ((String?) -> Void)?
    var onMouseEvent: ((GhostMouseEvent.Kind, String?, Int, Int, Int) -> Void)?
    var onMouseGesture: ((SurfaceMouseGesture) -> Void)?
    var onPointerMove: ((Int, Int) -> Void)?
    var onPointerExit: (() -> Void)?
    var parameterDragRegion: String?
    var onParameterDragUpdate: ((Int, Int) -> Void)?
    var onParameterDragEnd: (() -> Void)?
    var contextMenuAppearance: (@MainActor () -> SurfaceMenuAppearance?)?
    var prepareContextMenu: (@MainActor () async -> Void)?
    var contextMenuItems: (@MainActor () -> [SurfaceContextMenuItem])?
    var onNarDrop: (([URL]) -> Void)?
    var onFileDropping: (([URL]) -> Void)?
    var onFileDrop: (([URL]) -> Void)?
    var onURLDropping: ((URL) -> Void)?
    var onURLDrop: ((URL) -> Void)?
    var onTextDrop: ((String) -> Void)?
    var onWindowDragDelta: ((NSPoint) -> Void)?
    var onDragUpdate: ((NSPoint?, NSPoint?) -> Void)?
    var locksVerticalMovement = true
    var locksHorizontalMovement = false
    var isMovementLocked = false {
        didSet {
            if isMovementLocked {
                cancelDrag()
            }
        }
    }

    private var collisionMode = (enabled: false, showsNames: true)
    private let regionMaskCache = SurfaceRegionMaskCache()
    var cachedRegionBytes: Int {
        regionMaskCache.estimatedBytes
    }

    func setRegionCacheSuspended(_ suspended: Bool) {
        regionMaskCache.setSuspended(suspended)
    }

    private var hoveredRegion: String?
    private var lastStrokePoint: NSPoint?
    private var lastStrokeRegion: String?
    private var dragStartMouseLocation: NSPoint?
    private var dragStartWindowOrigin: NSPoint?
    private var lastDragEvent: NSEvent?
    private var didDrag = false
    private var suppressDragClick = false
    private var parameterDragStart: (x: Int, y: Int)?
    private var didParameterDrag = false
    private var gestureStart: (x: Int, y: Int, region: String?)?
    private var gestureLastPoint: (x: Int, y: Int)?
    private var gestureLastAngle = 0
    private var didGesture = false
    private var hoverWorkItem: DispatchWorkItem?
    var hoverDelay: TimeInterval = 1
    var presentationFrame: (() -> NSRect?)?
    var setPresentationOrigin: ((NSPoint) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        registerForDraggedTypes([.fileURL, .URL, .string])
        NotificationCenter.default.addObserver(
            self, selector: #selector(cancelDrag), name: NSApplication.didResignActiveNotification, object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            cancelDrag()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    @objc func cancelDrag() {
        let endingEvent = didDrag ? lastDragEvent : nil
        suppressDragClick = suppressDragClick || didDrag
        dragStartMouseLocation = nil
        dragStartWindowOrigin = nil
        didDrag = false
        lastDragEvent = nil
        onDragUpdate?(nil, nil)
        if parameterDragStart != nil {
            onParameterDragEnd?()
        }
        parameterDragStart = nil
        didParameterDrag = false
        cancelGesture()
        if let endingEvent {
            sendMouseEvent(.dragEnd, event: endingEvent)
        }
    }

    override func cancelOperation(_ sender: Any?) {
        cancelDrag()
    }

    override func layout() {
        super.layout()
        layer?.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        layer?.position = CGPoint(x: bounds.midX, y: bounds.midY)
        layer?.setAffineTransform(CGAffineTransform(
            scaleX: flipsHorizontally ? -1 : 1,
            y: flipsVertically ? -1 : 1
        ))
    }

    func setCollisionMode(_ enabled: Bool, showsNames: Bool) {
        collisionMode = (enabled, showsNames)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard collisionMode.enabled else { return }
        for collision in collisions {
            NSGraphicsContext.saveGraphicsState()
            NSColor.systemRed.withAlphaComponent(0.85).setStroke()
            NSColor.systemRed.withAlphaComponent(0.14).setFill()
            let path = collisionPath(collision)
            path.lineWidth = 1
            path.fill()
            path.stroke()
            if collisionMode.showsNames {
                let origin = path.bounds.origin
                collision.name.draw(
                    at: NSPoint(x: origin.x + 2, y: origin.y + 1),
                    withAttributes: [
                        .font: NSFont.systemFont(ofSize: 10),
                        .foregroundColor: NSColor.white,
                        .backgroundColor: NSColor.systemRed.withAlphaComponent(0.8)
                    ]
                )
            }
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    private func collisionPath(_ collision: SurfaceCollision) -> NSBezierPath {
        if case let .region(filename, red, green, blue, inverted) = collision.shape,
           let mask = regionMask(filename: filename, red: red, green: green, blue: blue),
           let bounds = mask.bounds(inverted: inverted)
        {
            let first = collisionPoint(x: bounds.minX, y: bounds.minY)
            let second = collisionPoint(x: bounds.maxX + 1, y: bounds.maxY + 1)
            return NSBezierPath(rect: NSRect(
                x: min(first.x, second.x), y: min(first.y, second.y),
                width: abs(second.x - first.x), height: abs(second.y - first.y)
            ))
        }
        if collision.polygon.count >= 3 {
            let path = NSBezierPath()
            for (index, point) in collision.polygon.enumerated() {
                let mapped = collisionPoint(x: point.x, y: point.y)
                index == 0 ? path.move(to: mapped) : path.line(to: mapped)
            }
            path.close()
            return path
        }
        let first = collisionPoint(x: collision.left, y: collision.top)
        let second = collisionPoint(x: collision.right, y: collision.bottom)
        return NSBezierPath(rect: NSRect(
            x: min(first.x, second.x),
            y: min(first.y, second.y),
            width: abs(second.x - first.x),
            height: abs(second.y - first.y)
        ))
    }

    private func collisionPoint(x: Int, y: Int) -> NSPoint {
        NSPoint(
            x: CGFloat(x) * coordinateScaleX + coordinateOffsetX,
            y: bounds.height - CGFloat(y) * coordinateScaleY - coordinateOffsetY
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var mouseDownCanMoveWindow: Bool {
        false
    }

    override func mouseDown(with event: NSEvent) {
        cancelDrag()
        suppressDragClick = false
        let hit = hitTest(event)
        sendMouseEvent(.down, event: event)
        cancelHoverEvent()
        setCursor(.mouseDown, for: hitTest(event).region)
        guard event.buttonNumber == 0, let window else {
            super.mouseDown(with: event)
            return
        }
        if let parameterDragRegion,
           parameterDragRegion.caseInsensitiveCompare(hit.region ?? "") == .orderedSame
        {
            parameterDragStart = (hit.x, hit.y)
            didParameterDrag = false
            return
        }
        dragStartMouseLocation = window.convertPoint(toScreen: event.locationInWindow)
        dragStartWindowOrigin = presentationFrame?()?.origin ?? window.frame.origin
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        if let start = parameterDragStart {
            let hit = hitTest(event)
            let deltaX = hit.x - start.x
            let deltaY = hit.y - start.y
            if !didParameterDrag, hypot(Double(deltaX), Double(deltaY)) >= 2 {
                didParameterDrag = true
                sendMouseEvent(.dragStart, event: event)
            }
            if didParameterDrag {
                onParameterDragUpdate?(deltaX, deltaY)
            }
            return
        }
        guard !isMovementLocked, !suppressDragClick else { return }
        guard let window,
              let startMouseLocation = dragStartMouseLocation,
              let startWindowOrigin = dragStartWindowOrigin
        else {
            super.mouseDragged(with: event)
            return
        }
        let currentMouseLocation = window.convertPoint(toScreen: event.locationInWindow)
        let deltaX = currentMouseLocation.x - startMouseLocation.x
        let deltaY = currentMouseLocation.y - startMouseLocation.y
        lastDragEvent = event
        if !didDrag, hypot(deltaX, deltaY) >= 2 {
            didDrag = true
            sendMouseEvent(.dragStart, event: event)
        }
        guard didDrag else { return }
        let currentOrigin = presentationFrame?()?.origin ?? window.frame.origin
        let newX = locksHorizontalMovement ? startWindowOrigin.x : startWindowOrigin.x + deltaX
        let newY = locksVerticalMovement ? startWindowOrigin.y : startWindowOrigin.y + deltaY
        let newOrigin = NSPoint(x: newX, y: newY)
        if let setPresentationOrigin {
            setPresentationOrigin(newOrigin)
        } else {
            window.setFrameOrigin(newOrigin)
        }
        let appliedOrigin = presentationFrame?()?.origin ?? window.frame.origin
        let moveDelta = NSPoint(x: appliedOrigin.x - currentOrigin.x, y: appliedOrigin.y - currentOrigin.y)
        onDragUpdate?(startWindowOrigin, currentMouseLocation)
        if moveDelta.x != 0 || moveDelta.y != 0 {
            onWindowDragDelta?(moveDelta)
        }
    }

    override func updateTrackingAreas() {
        for trackingArea in trackingAreas {
            removeTrackingArea(trackingArea)
        }
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseEnteredAndExited, .mouseMoved, .cursorUpdate, .inVisibleRect],
            owner: self
        ))
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) {
        let hit = hitTest(event)
        onPointerMove?(hit.x, hit.y)
        onMouseEvent?(.enterAll, hit.region, hit.x, hit.y, buttonNumber(event))
        updateHoveredRegion(with: hit, event: event)
        scheduleHoverEvent(for: hit, event: event)
        super.mouseEntered(with: event)
    }

    override func mouseExited(with event: NSEvent) {
        cancelHoverEvent()
        let hit = hitTest(event)
        if let hoveredRegion {
            onMouseEvent?(.leave, hoveredRegion, hit.x, hit.y, buttonNumber(event))
        }
        onMouseEvent?(.leaveAll, hoveredRegion, hit.x, hit.y, buttonNumber(event))
        hoveredRegion = nil
        lastStrokePoint = nil
        lastStrokeRegion = nil
        NSCursor.arrow.set()
        onPointerExit?()
        super.mouseExited(with: event)
    }

    override func cursorUpdate(with event: NSEvent) {
        updateCursor(for: event)
    }

    override func mouseMoved(with event: NSEvent) {
        let hit = hitTest(event)
        onPointerMove?(hit.x, hit.y)
        updateHoveredRegion(with: hit, event: event)
        scheduleHoverEvent(for: hit, event: event)
        sendStrokeEventIfNeeded(event)
        super.mouseMoved(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        if parameterDragStart != nil {
            let wasDragging = didParameterDrag
            sendMouseEvent(.up, event: event)
            if wasDragging {
                sendMouseEvent(.dragEnd, event: event)
            }
            parameterDragStart = nil
            didParameterDrag = false
            onParameterDragEnd?()
            if !wasDragging {
                let hit = hitTest(event)
                if event.clickCount >= 3 {
                    onMouseEvent?(
                        .multipleClick(count: event.clickCount),
                        hit.region,
                        hit.x,
                        hit.y,
                        buttonNumber(event)
                    )
                } else if event.clickCount == 2 {
                    onMouseEvent?(.doubleClick, hit.region, hit.x, hit.y, buttonNumber(event))
                } else {
                    onMouseClick?(hit.region)
                    onMouseEvent?(.click, hit.region, hit.x, hit.y, buttonNumber(event))
                }
            }
            return
        }
        let wasDragging = dragStartMouseLocation != nil && didDrag
        sendMouseEvent(.up, event: event)
        if wasDragging {
            lastDragEvent = event
        }
        cancelDrag()
        let suppressClick = suppressDragClick
        suppressDragClick = false
        setCursor(.mouseUp, for: hitTest(event).region)
        if wasDragging {
            scheduleHoverEvent(for: hitTest(event), event: event)
            return
        }
        guard !suppressClick else { return }
        let hit = hitTest(event)
        if event.clickCount >= 3 {
            onMouseEvent?(.multipleClick(count: event.clickCount), hit.region, hit.x, hit.y, buttonNumber(event))
        } else if event.clickCount == 2 {
            onMouseEvent?(.doubleClick, hit.region, hit.x, hit.y, buttonNumber(event))
        } else {
            onMouseClick?(hit.region)
            onMouseEvent?(.click, hit.region, hit.x, hit.y, buttonNumber(event))
        }
        super.mouseUp(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        sendMouseEvent(.down, event: event)
        cancelHoverEvent()
        setCursor(.mouseRightDown, for: hitTest(event).region)
        startGesture(event)
    }

    override func rightMouseDragged(with event: NSEvent) {
        updateGesture(event)
    }

    override func rightMouseUp(with event: NSEvent) {
        sendMouseEvent(.up, event: event)
        setCursor(.mouseUp, for: hitTest(event).region)
        if finishGesture(event) {
            scheduleHoverEvent(for: hitTest(event), event: event)
            return
        }
        sendClickEvent(event)
        Task { [weak self] in
            guard let self else { return }
            await prepareContextMenu?()
            guard window != nil else { return }
            if let menu = menu(for: event) {
                NSMenu.popUpContextMenu(menu, with: event, for: self)
            }
        }
    }

    override func otherMouseDown(with event: NSEvent) {
        sendMouseEvent(.down, event: event)
        cancelHoverEvent()
        if buttonNumber(event) == 2 {
            startGesture(event)
        }
        super.otherMouseDown(with: event)
    }

    override func otherMouseDragged(with event: NSEvent) {
        guard buttonNumber(event) == 2 else {
            super.otherMouseDragged(with: event)
            return
        }
        updateGesture(event)
    }

    override func otherMouseUp(with event: NSEvent) {
        sendMouseEvent(.up, event: event)
        if !finishGesture(event) {
            sendClickEvent(event)
        }
        super.otherMouseUp(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = Int(event.scrollingDeltaY.rounded())
        guard delta != 0 else { return }
        setCursor(.mouseWheel, for: hitTest(event).region)
        sendMouseEvent(.wheel(delta: delta), event: event)
        super.scrollWheel(with: event)
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let urls = fileURLs(from: sender)
        if !urls.isEmpty {
            onFileDropping?(urls)
        } else if let url = webURL(from: sender) {
            onURLDropping?(url)
        } else if droppedText(from: sender) == nil {
            return []
        }
        return .copy
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        !fileURLs(from: sender).isEmpty || webURL(from: sender) != nil || droppedText(from: sender) != nil
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let urls = fileURLs(from: sender)
        if !urls.isEmpty {
            onFileDrop?(urls)
            let nars = SurfaceDropPayload.narURLs(from: urls)
            if !nars.isEmpty {
                onNarDrop?(nars)
            }
        } else if let url = webURL(from: sender) {
            onURLDrop?(url)
        } else if let text = droppedText(from: sender) {
            onTextDrop?(text)
        } else {
            return false
        }
        return true
    }

    private func fileURLs(from draggingInfo: any NSDraggingInfo) -> [URL] {
        guard let items = draggingInfo.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL]
        else { return [] }
        return items
    }

    private func webURL(from draggingInfo: any NSDraggingInfo) -> URL? {
        SurfaceDropPayload.webURL(from: draggingInfo.draggingPasteboard)
    }

    private func droppedText(from draggingInfo: any NSDraggingInfo) -> String? {
        draggingInfo.draggingPasteboard.string(forType: .string)
    }

    private func sendMouseEvent(_ kind: GhostMouseEvent.Kind, event: NSEvent) {
        let hit = hitTest(event)
        onMouseEvent?(kind, hit.region, hit.x, hit.y, buttonNumber(event))
    }

    private func sendClickEvent(_ event: NSEvent) {
        let hit = hitTest(event)
        let kind: GhostMouseEvent.Kind = if event.clickCount >= 3 {
            .multipleClick(count: event.clickCount)
        } else if event.clickCount == 2 {
            .doubleClick
        } else {
            .click
        }
        onMouseEvent?(kind, hit.region, hit.x, hit.y, buttonNumber(event))
        scheduleHoverEvent(for: hit, event: event)
    }

    private func startGesture(_ event: NSEvent) {
        let hit = hitTest(event)
        gestureStart = (hit.x, hit.y, hit.region)
        gestureLastPoint = (hit.x, hit.y)
        gestureLastAngle = 0
        didGesture = false
    }

    private func updateGesture(_ event: NSEvent) {
        guard let start = gestureStart, let previous = gestureLastPoint else { return }
        let hit = hitTest(event)
        let deltaX = hit.x - previous.x
        let deltaY = previous.y - hit.y
        guard hypot(Double(deltaX), Double(deltaY)) >= 8 else { return }
        let angle = SurfaceMouseGesturePolicy.angle(deltaX: deltaX, deltaY: deltaY)
        gestureLastPoint = (hit.x, hit.y)
        gestureLastAngle = angle
        didGesture = true
        onMouseGesture?(SurfaceMouseGesture(
            x: hit.x,
            y: hit.y,
            region: hit.region,
            startX: start.x,
            startY: start.y,
            startRegion: start.region,
            direction: SurfaceMouseGesturePolicy.direction(angle: angle),
            angle: angle
        ))
    }

    private func finishGesture(_ event: NSEvent) -> Bool {
        guard let start = gestureStart else { return false }
        let completed = didGesture
        if completed {
            let hit = hitTest(event)
            onMouseGesture?(SurfaceMouseGesture(
                x: hit.x,
                y: hit.y,
                region: hit.region,
                startX: start.x,
                startY: start.y,
                startRegion: start.region,
                direction: "end",
                angle: gestureLastAngle
            ))
        }
        cancelGesture()
        return completed
    }

    private func cancelGesture() {
        gestureStart = nil
        gestureLastPoint = nil
        gestureLastAngle = 0
        didGesture = false
    }

    private func scheduleHoverEvent(
        for hit: (region: String?, x: Int, y: Int),
        event: NSEvent
    ) {
        cancelHoverEvent()
        let button = buttonNumber(event)
        let workItem = DispatchWorkItem { [weak self] in
            self?.onMouseEvent?(.hover, hit.region, hit.x, hit.y, button)
            self?.setCursor(.mouseHover, for: hit.region)
        }
        hoverWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + hoverDelay, execute: workItem)
    }

    private func cancelHoverEvent() {
        hoverWorkItem?.cancel()
        hoverWorkItem = nil
    }

    private func sendStrokeEventIfNeeded(_ event: NSEvent) {
        let hit = hitTest(event)
        guard let region = hit.region else {
            lastStrokePoint = nil
            lastStrokeRegion = nil
            return
        }
        let point = NSPoint(x: hit.x, y: hit.y)
        guard lastStrokeRegion == region, let previous = lastStrokePoint else {
            lastStrokeRegion = region
            lastStrokePoint = point
            return
        }
        let distance = hypot(point.x - previous.x, point.y - previous.y)
        guard distance >= SurfaceStrokeEventPolicy.minimumDistance(for: region) else { return }
        lastStrokePoint = point
        onMouseEvent?(.move, region, hit.x, hit.y, buttonNumber(event))
    }

    private func updateCursor(for event: NSEvent) {
        let hit = hitTest(event)
        updateHoveredRegion(with: hit, event: event)
    }

    private func updateHoveredRegion(
        with hit: (region: String?, x: Int, y: Int),
        event: NSEvent
    ) {
        if hoveredRegion != hit.region {
            if let hoveredRegion {
                onMouseEvent?(.leave, hoveredRegion, hit.x, hit.y, buttonNumber(event))
            }
            if let region = hit.region {
                onMouseEvent?(.enter, region, hit.x, hit.y, buttonNumber(event))
            }
            hoveredRegion = hit.region
        }
        toolTip = tooltip(for: hit.region)
        setCursor(.mouseUp, for: hit.region)
    }

    private func tooltip(for region: String?) -> String? {
        guard let region else { return nil }
        return tooltipDefinitions.first {
            $0.key.caseInsensitiveCompare(region) == .orderedSame
        }?.value
    }

    private func setCursor(_ trigger: SurfaceCursorTrigger, for region: String?) {
        guard let region,
              let name = cursorDefinitions.last(where: {
                  $0.trigger == trigger && $0.region.caseInsensitiveCompare(region) == .orderedSame
              })?.cursor,
              let cursor = configuredCursor(named: name)
        else {
            let style = SurfaceCursorStyle(region: region)
            let role = style == .arrow ? "arrow" : style == .openHand ? "hand" : "finger"
            (cursorOverrides[role].flatMap(configuredCursor(named:)) ?? style.cursor).set()
            return
        }
        cursor.set()
    }

    private func configuredCursor(named name: String) -> NSCursor? {
        switch name.lowercased() {
        case "system:arrow": return .arrow
        case "system:cross": return .crosshair
        case "system:no": return .operationNotAllowed
        case "system:hand": return .openHand
        case "system:grip": return .closedHand
        case "system:finger": return .pointingHand
        case "system:text": return .iBeam
        case "system:move": return .openHand
        case "system:help": return .contextualMenu
        case "system:wait": return .arrow
        default:
            guard let shellDirectory else { return nil }
            let fileURL = shellDirectory.appending(path: name, directoryHint: .notDirectory).standardizedFileURL
            let root = shellDirectory.standardizedFileURL.path(percentEncoded: false) + "/"
            guard fileURL.path(percentEncoded: false).hasPrefix(root), let image = NSImage(contentsOf: fileURL) else {
                return nil
            }
            return NSCursor(image: image, hotSpot: .zero)
        }
    }

    private func hitTest(_ event: NSEvent) -> (region: String?, x: Int, y: Int) {
        let point = convert(event.locationInWindow, from: nil)
        let logicalX = flipsHorizontally ? bounds.width - point.x : point.x
        let logicalY = flipsVertically ? point.y : bounds.height - point.y
        let surfaceX = Int((logicalX - coordinateOffsetX) / coordinateScaleX)
        let surfaceY = Int((logicalY - coordinateOffsetY) / coordinateScaleY)
        let region = collisions.first { collisionContains($0, x: surfaceX, y: surfaceY) }?.name
        return (region, surfaceX, surfaceY)
    }

    private func collisionContains(_ collision: SurfaceCollision, x: Int, y: Int) -> Bool {
        guard case let .region(filename, red, green, blue, inverted) = collision.shape else {
            return collision.contains(x: x, y: y)
        }
        return regionMask(filename: filename, red: red, green: green, blue: blue)?
            .contains(x: x, y: y, inverted: inverted) ?? false
    }

    private func regionMask(filename: String, red: Int, green: Int, blue: Int) -> SurfaceRegionMask? {
        guard let shellDirectory else { return nil }
        let normalized = filename
            .replacingOccurrences(of: "\\", with: "/")
            .replacingOccurrences(of: "¥", with: "/")
        let root = shellDirectory.standardizedFileURL.resolvingSymlinksInPath()
        let url = shellDirectory.appending(path: normalized, directoryHint: .notDirectory)
            .standardizedFileURL.resolvingSymlinksInPath()
        guard url.path.hasPrefix(root.path + "/") else { return nil }
        return regionMaskCache.mask(url: url, red: red, green: green, blue: blue)
    }

    private func buttonNumber(_ event: NSEvent) -> Int {
        let number = Int(event.buttonNumber)
        switch event.type {
        case .otherMouseDown, .otherMouseUp, .otherMouseDragged:
            return max(2, number)
        default:
            return number
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let contextMenuItems else { return nil }
        let items = contextMenuItems()
        guard !items.isEmpty else { return nil }
        if let appearance = contextMenuAppearance?(), let window {
            SurfaceThemedMenuController.shared.show(items: items, appearance: appearance, at: window.convertPoint(toScreen: event.locationInWindow))
            return nil
        }
        return SurfaceContextMenuBuilder().build(from: items)
    }
}

enum SurfaceStrokeEventPolicy {
    static func minimumDistance(for region: String) -> CGFloat {
        region.caseInsensitiveCompare("Head") == .orderedSame ? 2 : 4
    }
}

enum SurfaceMouseGesturePolicy {
    static func angle(deltaX: Int, deltaY: Int) -> Int {
        let degrees = atan2(Double(deltaY), Double(deltaX)) * 180 / .pi
        let rounded = Int(degrees.rounded())
        return (rounded % 360 + 360) % 360
    }

    static func direction(angle: Int) -> String {
        let directions = ["right", "right_up", "up", "left_up", "left", "left_down", "down", "right_down"]
        return directions[Int((Double(angle) + 22.5) / 45) % directions.count]
    }
}

enum SurfaceDropPayload {
    static func webURL(from pasteboard: NSPasteboard) -> URL? {
        if let value = pasteboard.string(forType: .URL),
           let url = URL(string: value), !url.isFileURL
        {
            return url
        }
        // Calendar links copied as plain text have the same drop behavior as URL objects.
        if let value = pasteboard.string(forType: .string),
           let url = URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines)),
           ["webcal", "webcals"].contains(url.scheme?.lowercased() ?? "")
        {
            return url
        }
        return nil
    }

    static func narURLs(from urls: [URL]) -> [URL] {
        archiveURLs(from: urls)
    }

    static func archiveURLs(from urls: [URL]) -> [URL] {
        urls.filter {
            let ext = $0.pathExtension.lowercased()
            return ext == "nar" || ext == "zip"
        }
    }
}

enum SurfaceCursorStyle: Equatable {
    case arrow
    case pointingHand
    case openHand

    init(region: String?) {
        guard let region, !region.isEmpty else {
            self = .arrow
            return
        }
        let normalized = region
            .lowercased()
            .filter { !$0.isNumber && $0 != "_" && $0 != "-" }
        let pettableRegions: Set = [
            "bust", "ear", "face", "hair", "hand", "head", "leg",
            "ponytail", "ribbon", "skirt", "tail"
        ]
        self = pettableRegions.contains(normalized) ? .openHand : .pointingHand
    }

    var cursor: NSCursor {
        switch self {
        case .arrow:
            .arrow
        case .pointingHand:
            .pointingHand
        case .openHand:
            .openHand
        }
    }
}
