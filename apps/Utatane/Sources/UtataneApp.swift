import AppKit
import Sparkle
import SwiftUI
import UniformTypeIdentifiers
import UtataneAI
import UtataneBalloon
import UtataneContent
import UtataneCore
import UtataneFirstNative
import UtataneGhostKit
import UtataneMakoto
import UtataneModuleCatalog
import UtataneModuleHost
import UtataneNativeSaori
import UtataneNetwork
import UtatanePlatformMacOS
import UtatanePlugin
import UtatanePOSIXShiori
import UtataneRealtime
import UtataneRuntime
import UtataneSakuraScript
import UtataneShell
import UtataneShiori
import UtataneWindowsShiori

extension Notification.Name {
    static let showUtataneGhostPicker = Notification.Name("dev.utatane.showGhostPicker")
    static let showUtataneCalendar = Notification.Name("dev.utatane.showCalendar")
    static let showUtataneIPMessenger = Notification.Name("dev.utatane.showIPMessenger")
    static let showUtataneContentExplorer = Notification.Name("dev.utatane.showContentExplorer")
    static let restoreUtataneSurfaces = Notification.Name("dev.utatane.restoreSurfaces")
    static let showUtataneSpeechHistory = Notification.Name("dev.utatane.showSpeechHistory")
    static let showUtataneLayoutPresets = Notification.Name("dev.utatane.showLayoutPresets")
    static let showUtataneSHIORIDiagnostics = Notification.Name("dev.utatane.showSHIORIDiagnostics")
    static let showUtataneConfigurationHelp = Notification.Name("dev.utatane.showConfigurationHelp")
}

@main
struct UtataneApp: App {
    @NSApplicationDelegateAdaptor(UtataneApplicationDelegate.self)
    private var applicationDelegate

    private let model: GhostListModel
    private let shellLoader: ShellLoader
    private let surfaceWindowController: SurfaceWindowController
    private let balloonWindowController: BalloonWindowController
    private let balloonLoader: BalloonLoader
    private let scriptPlayer: SakuraScriptPlayer
    private let speechHistoryStore: SpeechHistoryStore
    private let speechHistoryWindowController: SpeechHistoryWindowController
    private let selectionStore: ContentSelectionStore
    private let sstpServer: SSTPServer
    private let statusWindowController: StatusWindowController
    private let alertController: ApplicationAlertController
    private let menuBarBalloonController: MenuBarBalloonController
    private let basewareUpdateObserver: BasewareUpdateObserver
    private let updaterController: SPUStandardUpdaterController
    private let presentationCoordinator: PresentationCoordinator
    private let mainPresentationSession: GhostPresentationSession
    private let presentationGeometry: any PresentationGeometryProviding
    @StateObject private var networkSettings: UtataneSettingsStore

    init() {
        Self.configureApplicationIcon()
        try? ContentRoot.prepareDirectories()
        try? ContentRoot.installBundledContent()
        let settings = UtataneSettingsStore()
        NSApplication.shared.setActivationPolicy(settings.showsDockIcon ? .regular : .accessory)
        let systemGeometry = SystemPresentationGeometryProvider()
        let presentationCoordinator = PresentationCoordinator(
            mode: settings.windowMode,
            systemGeometry: systemGeometry
        )
        presentationCoordinator.onModeRequest = { [weak settings] mode in
            settings?.windowMode = mode
        }
        presentationCoordinator.onSpeechHistoryIntegrationRequest = { [weak settings] integrates in
            settings?.integratesSpeechHistoryInWindowMode = integrates
        }
        presentationCoordinator.setIntegratesSpeechHistory(
            settings.integratesSpeechHistoryInWindowMode
        )
        let mainPresentationSession = presentationCoordinator.makeSession(title: "Utatane")
        let presentationGeometry = mainPresentationSession.geometryProvider
        let positionStore = WindowPositionStore()
        let surfaceWindowController = SurfaceWindowController(
            positionStore: positionStore,
            presentationSession: mainPresentationSession
        )
        let balloonWindowController = BalloonWindowController(
            positionStore: positionStore,
            presentationSession: mainPresentationSession
        )
        let speechHistoryStore = SpeechHistoryStore()
        let repository = OverlayGhostRepository(repositories: ContentRoot.ghostReadDirectories.map {
            FileSystemGhostRepository(rootDirectory: $0)
        })
        model = GhostListModel(loadGhosts: LoadInstalledGhosts(repository: repository))
        shellLoader = ShellLoader()
        self.surfaceWindowController = surfaceWindowController
        self.balloonWindowController = balloonWindowController
        self.speechHistoryStore = speechHistoryStore
        speechHistoryWindowController = SpeechHistoryWindowController(store: speechHistoryStore)
        balloonLoader = BalloonLoader()
        selectionStore = ContentSelectionStore()
        sstpServer = SSTPServer()
        statusWindowController = StatusWindowController()
        alertController = ApplicationAlertController()
        menuBarBalloonController = MenuBarBalloonController()
        let basewareUpdateObserver = BasewareUpdateObserver()
        self.basewareUpdateObserver = basewareUpdateObserver
        updaterController = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: basewareUpdateObserver,
            userDriverDelegate: nil
        )
        self.presentationCoordinator = presentationCoordinator
        self.mainPresentationSession = mainPresentationSession
        self.presentationGeometry = presentationGeometry
        _networkSettings = StateObject(wrappedValue: settings)
        scriptPlayer = SakuraScriptPlayer(
            surfaceWindowController: surfaceWindowController,
            balloonWindowController: balloonWindowController,
            geometryProvider: presentationGeometry
        )
    }

    private static func configureApplicationIcon() {
        guard
            let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
            let icon = NSImage(contentsOf: iconURL)
        else {
            return
        }
        NSApplication.shared.applicationIconImage = icon
    }

    var body: some Scene {
        Window("Utatane", id: "runtime") {
            UtataneRootView(
                model: model,
                shellLoader: shellLoader,
                surfaceWindowController: surfaceWindowController,
                balloonWindowController: balloonWindowController,
                balloonLoader: balloonLoader,
                scriptPlayer: scriptPlayer,
                speechHistoryStore: speechHistoryStore,
                speechHistoryWindowController: speechHistoryWindowController,
                selectionStore: selectionStore,
                sstpServer: sstpServer,
                statusWindowController: statusWindowController,
                alertController: alertController,
                menuBarBalloonController: menuBarBalloonController,
                basewareUpdateObserver: basewareUpdateObserver,
                presentationCoordinator: presentationCoordinator,
                mainPresentationSession: mainPresentationSession,
                presentationGeometry: presentationGeometry,
                networkSettings: networkSettings,
                appUpdater: updaterController.updater,
                applicationDelegate: applicationDelegate
            )
            .modifier(ModuleSetupOpening())
        }
        Window("モジュールカタログ", id: "module-catalog") {
            ModuleCatalogView(mode: .catalog)
        }
        Window("SHIORIの初期設定", id: "module-setup") {
            ModuleCatalogView(mode: .initialSelection, installedGhosts: model.ghosts)
        }
        Settings {
            UtataneSettingsView(
                settings: networkSettings,
                contentSources: ContentRoot.contentSourceStore,
                headlineDirectories: ContentRoot.headlineReadDirectories,
                balloonDirectories: ContentRoot.balloonReadDirectories,
                appUpdater: updaterController.updater
            )
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("Utataneについて") {
                    showAboutPanel()
                }
            }
            CommandGroup(after: .appInfo) {
                CheckForUpdatesView(updater: updaterController.updater)
            }
            CommandMenu("操作") {
                Button("エクスプローラ") {
                    NotificationCenter.default.post(name: .showUtataneContentExplorer, object: nil)
                }
                .keyboardShortcut("e", modifiers: .command)
                Button("カレンダー") {
                    NotificationCenter.default.post(name: .showUtataneCalendar, object: nil)
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])
                Button("IP Messenger") {
                    NotificationCenter.default.post(name: .showUtataneIPMessenger, object: nil)
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
                Button("ゴーストを変更…") {
                    NotificationCenter.default.post(name: .showUtataneGhostPicker, object: nil)
                }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                Button("Surfaceを再表示") {
                    NotificationCenter.default.post(name: .restoreUtataneSurfaces, object: nil)
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                Button("発話履歴") {
                    NotificationCenter.default.post(name: .showUtataneSpeechHistory, object: nil)
                }
                .keyboardShortcut("h", modifiers: [.command, .shift])
                Picker("ウィンドウモード", selection: $networkSettings.windowMode) {
                    Text("切").tag(GhostWindowMode.off)
                    Text("全ゴーストをまとめて1枚").tag(GhostWindowMode.shared)
                    Text("ゴーストごとに1枚").tag(GhostWindowMode.perGhost)
                }
                Divider()
                Button("配置プリセット…") {
                    NotificationCenter.default.post(name: .showUtataneLayoutPresets, object: nil)
                }
                Button("SHIORI読み込み診断…") {
                    NotificationCenter.default.post(name: .showUtataneSHIORIDiagnostics, object: nil)
                }
            }
            ModuleCatalogCommands()
            CommandGroup(replacing: .help) {
                Button("Utataneヘルプ") {
                    UtataneHelp.open()
                }
                .keyboardShortcut("?", modifiers: .command)
            }
        }
    }

    private func showAboutPanel() {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let credits = NSAttributedString(
            string: String(localized: "macOS向け伺か互換ベースウェア"),
            attributes: [
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                .foregroundColor: NSColor.secondaryLabelColor,
                .paragraphStyle: paragraph
            ]
        )
        let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-"
        let buildVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "-"
        var options: [NSApplication.AboutPanelOptionKey: Any] = [
            .applicationName: "Utatane",
            .applicationVersion: String(localized: "バージョン \(appVersion)"),
            .version: String(localized: "ビルド \(buildVersion)"),
            .credits: credits
        ]
        if let applicationIcon = NSApplication.shared.applicationIconImage {
            options[.applicationIcon] = applicationIcon
        }
        NSApplication.shared.orderFrontStandardAboutPanel(options: options)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
}

private enum UtataneHelp {
    static func open() {
        guard let url = Bundle.main.url(forResource: "UtataneHelp", withExtension: "html") else {
            NSSound.beep()
            return
        }
        NSWorkspace.shared.open(url)
    }
}

private enum GhostStartup {
    case boot
    case changed(from: InstalledGhost, script: String)
    case vanished(from: InstalledGhost, script: String)
}

private enum GhostContextMenuTarget {
    case primary
    case called(CalledGhostRuntime)
}

private struct GhostSiteMenuResources {
    var recommendations: [GhostSiteMenuEntry] = []
    var portals: [GhostSiteMenuEntry] = []
    var recommendationTitle: String?
    var portalTitle: String?
}

private struct UtataneRootView: View {
    let model: GhostListModel
    let shellLoader: ShellLoader
    let surfaceWindowController: SurfaceWindowController
    let balloonWindowController: BalloonWindowController
    let balloonLoader: BalloonLoader
    let scriptPlayer: SakuraScriptPlayer
    let speechHistoryStore: SpeechHistoryStore
    let speechHistoryWindowController: SpeechHistoryWindowController
    let selectionStore: ContentSelectionStore
    private let recentContentStore = RecentContentStore()
    private let siteMenuParser = GhostSiteMenuParser()
    let sstpServer: SSTPServer
    let statusWindowController: StatusWindowController
    let alertController: ApplicationAlertController
    let menuBarBalloonController: MenuBarBalloonController
    let basewareUpdateObserver: BasewareUpdateObserver
    let presentationCoordinator: PresentationCoordinator
    let mainPresentationSession: GhostPresentationSession
    let presentationGeometry: any PresentationGeometryProviding
    private let weatherProvider = CurrentWeatherProvider()
    private let propertySystem = PropertySystem(configuration: .init(
        basewareName: "Utatane",
        basewareVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    ))
    @ObservedObject var networkSettings: UtataneSettingsStore
    let appUpdater: SPUUpdater
    let applicationDelegate: UtataneApplicationDelegate

    @Environment(\.openSettings) private var openSettings

    @State private var lastClickedRegion: String?
    @State private var balloon: BalloonDefinition?
    @State private var session: GhostSession?
    @State private var selectedGhostID: URL?
    @State private var winePreferredGhostIDs: Set<URL> = []
    @State private var currentGhost: InstalledGhost?
    @State private var selectedShell: InstalledShell?
    @State private var currentShellDefinition: ShellDefinition?
    @State private var installedBalloons: [BalloonDefinition] = []
    @State private var installedHeadlines: [InstalledHeadline] = []
    @State private var installedPlugins: [InstalledPlugin] = []
    private let pluginRuntime = PluginRuntime()
    @State private var randomTalkRunner = CoalescingTaskRunner()
    @State private var secondChangeRunner = CoalescingTaskRunner()
    @State private var pluginSecondChangeRunner = CoalescingTaskRunner()
    @State private var mouseEventCoordinator = MouseEventResponseCoordinator()
    @State private var isUpdatingContent = false
    @State private var contentUpdateTask: Task<Void, Never>?
    @State private var debugWindow: NSWindow?
    @State private var shioriDiagnosticsController: SHIORIDiagnosticsWindowController?
    @State private var diagnosticModuleCatalog: SignedModuleCatalog?
    @State private var isResolvingGhostModules = false
    @State private var shioriActive: Set<URL> = []
    @State private var shioriInitializationResults: [URL: (succeeded: Bool, report: String)] = [:]
    @State private var makotoDisabledGhostIDs: Set<URL> = []
    @StateObject private var layoutPresetStore = LayoutPresetStore()
    @State private var layoutPresetController: LayoutPresetWindowController?
    @State private var isRestoringLayoutPreset = false
    @State private var developerPalettePane: DebugConsoleView.Pane = .logs
    @State private var developerLogLevelFilter: DebugConsoleView.LevelFilter = .all
    @State private var showsOnboarding = false
    @State private var calledGhosts: [URL: CalledGhostRuntime] = [:]
    @State private var cachedCalledGhosts: [URL: CalledGhostRuntime] = [:]
    @State private var otherGhostTalkModes: [URL: SakuraScriptOtherGhostTalkMode] = [:]
    @State private var otherSurfaceChangeObservers: Set<URL> = []
    @State private var pluginInteractionGeneration = UUID()
    @State private var menuAppearanceResources: [URL: [String: String]] = [:]
    @State private var siteMenuResources: [URL: GhostSiteMenuResources] = [:]
    @State private var sstpCookies: [String: [String: String]] = [:]
    @State private var sstpQuietUntil: Date?
    @State private var contentPickerController = ContentPickerWindowController()
    @State private var contentExplorerController = ContentExplorerWindowController()
    @State private var aiGraphWindowController = AIGraphWindowController()
    @State private var firstEyesightWindowController = FIRSTEyesightWindowController()
    @State private var ipMessengerWindowController = IPMessengerWindowController()
    @State private var textInputWindowController = TextInputWindowController()
    @State private var textAreaWindowController = TextInputWindowController()
    private let systemDialogController = SystemDialogController()
    private let screenSelectionController = ScreenSelectionController()
    private let networkStatusMonitor = NetworkStatusMonitor()
    private let recycleBinSampler = MacOSRecycleBinSampler()
    private let nowPlayingReader = MacOSNowPlayingReader()
    private let desktopWallpaperSampler = SystemDesktopWallpaperSampler()
    @State private var isRemovingContentExplorerEntries = false
    @State private var isTransitioningGhost = false
    @State private var isClosingCurrentGhost = false
    @State private var isHiddenForFullScreenApp = false
    private let fullScreenAppDetector = FullScreenAppDetector()
    @State private var weatherTask: Task<Void, Never>?
    @State private var sntpCoordinator: SNTPEventCoordinator?
    @State private var webSocketManager = WebSocketSessionManager()
    @State private var fileWatchManager = SakuraScriptFileWatchManager()
    @State private var lastGhostName: String = ""
    @State private var lastObjectName: String = ""
    @State private var httpRequests = HTTPRequestTracker()
    @State private var rssFeedFingerprints: [String: String] = [:]
    @State private var lastClockMinute: DateComponents?
    @State private var pendingHourTimeSignal = false
    @State private var developerVirtualTimeOffset: TimeInterval?
    @State private var systemLoadSampler = MacOSSystemLoadSampler()
    private let batterySampler = MacOSBatterySampler()
    @State private var batteryTransitionDetector = BatteryTransitionDetector()
    @State private var previousWindowLayoutSnapshot: WindowLayoutSnapshot?
    @State private var lastWindowLayoutSample: ContinuousClock.Instant?
    @State private var previousRecycleBinSnapshot: RecycleBinSnapshot?
    @State private var nowPlayingChangeDetector = NowPlayingChangeDetector()
    @State private var desktopWallpaperChangeDetector = DesktopWallpaperChangeDetector()
    @State private var savedDesktopWallpaperURLs: [String: URL] = [:]
    @State private var nextGhostTransitionRaisesEvent = true
    @State private var lastInstalledContentNames: [String: String] = [:]
    @State private var windowModeChangeDetector = WindowModeChangeDetector()
    @State private var configuredShellScalePercent: Int?
    @State private var configuredBalloonScalePercent: Int?
    @State private var gamepadMonitor = GamepadEventMonitor()
    @State private var systemInputMonitor = SystemInputEventMonitor()
    @State private var systemLoadDetector = SystemLoadTransitionDetector()
    @State private var realtimeVoiceWindowController: RealtimeVoiceWindowController?
    @State private var speechHistoryPresenter: SpeechHistoryPresenter?
    @State private var speechSynthesizer = SpeechSynthesisRouter()
    @State private var localSpeechRecognizer = MacOSSpeechRecognizer()
    @State private var configuredSpeechSynthesisEnabled: Bool?
    @State private var configuredSpeechRecognitionEnabled: Bool?
    @State private var activeSpeechSynthesisCount = 0
    @State private var usageWindowController = GhostUsageWindowController()
    @State private var calendarWindowController = CalendarWindowController(
        storeURL: ContentRoot.calendarSchedulesURL,
        skinDirectories: ContentRoot.calendarSkinReadDirectories
    )

    var body: some View {
        // Only the presentation depends on visibility; runtime work belongs to the app.
        ZStack {
            ModuleSetupCompletionListener {
                guard selectedGhostID == nil else { return }
                selectStartupGhost()
            }
            if showsOnboarding {
                WelcomeView(
                    installNar: selectAndInstallNar,
                    importSSP: selectAndImportSSPDirectory,
                    showContentFolder: showContentFolder
                )
            } else if networkSettings.showsDebugWindow {
                DebugConsoleView(
                    model: model,
                    selectedGhostID: $selectedGhostID,
                    pane: $developerPalettePane,
                    levelFilter: $developerLogLevelFilter,
                    virtualTimeOffset: $developerVirtualTimeOffset,
                    lastClickedRegion: lastClickedRegion,
                    isSessionAvailable: session != nil,
                    isReloadDisabled: currentGhost == nil || isTransitioningGhost,
                    onPlayRandomTalk: { sendEvent(.randomTalk) },
                    onAdvanceScript: { scriptPlayer.advance() },
                    onCancelScript: { scriptPlayer.cancel() },
                    onReloadGhost: { reloadCurrentGhost() },
                    onInstallNar: selectAndInstallNar,
                    onPlaySlowAnimation: {
                        surfaceWindowController.playAnimation(
                            id: 0,
                            minimumFrameDurationMilliseconds: 3000
                        )
                    },
                    onExecuteScript: { source in
                        guard let balloon else { return }
                        scriptPlayer.play(SakuraScript(rawValue: source), balloon: balloon)
                    },
                    showsCollisions: surfaceWindowController.isCollisionModeEnabled,
                    showsCollisionNames: surfaceWindowController.showsCollisionNames,
                    onSetCollisionMode: { enabled, showsNames in
                        surfaceWindowController.setCollisionMode(enabled, showsNames: showsNames)
                    },
                    onShowBalloonTest: showBalloonTest,
                    onCheckForUpdates: {
                        Task { await checkCurrentGhostUpdate() }
                    },
                    surfaces: developerSurfaceTestItems,
                    onSelectSurface: { scope, surfaceID in
                        showDeveloperSurface(scope: scope, surfaceID: surfaceID)
                    },
                    onPlayAnimation: { scope, animationID in
                        surfaceWindowController.playAnimation(id: animationID, scope: scope)
                    },
                    serikoInspectorSnapshots: {
                        surfaceWindowController.serikoInspectorSnapshots
                    },
                    onSendSHIORIRequest: { eventID, references in
                        guard let session else {
                            return .failure(String(localized: "起動中のゴーストがありません。"))
                        }
                        do {
                            guard let response = try await session.response(
                                for: .shiori(id: eventID, references: references)
                            ) else {
                                return .failure(String(localized: "SHIORIセッションは停止しています。"))
                            }
                            return .response(
                                script: response.script?.rawValue,
                                references: response.references
                            )
                        } catch {
                            return .failure(error.localizedDescription)
                        }
                    }
                )
            } else {
                // Retain the host window without constructing or observing the debug UI.
                Color.clear
                    .frame(minWidth: 760, minHeight: 500)
            }
        }
        .applicationRuntimeTask(in: applicationDelegate.runtimeTasks, key: "startup") {
            applicationDelegate.fmoPublisher = FMOPublisher(helper: NativeShioriProcessSession.defaultHostURL)
            refreshFMO()
            applicationDelegate.onTerminationRequest = { reason, menuScope, windowScope in
                requestApplicationTermination(
                    reason: reason,
                    menuScope: menuScope,
                    windowScope: windowScope
                )
            }
            menuBarBalloonController.configureMenu(actions: .init(
                currentGhostName: { currentGhost?.name },
                playRandomTalk: { sendEvent(.randomTalk) },
                changeGhost: { showGhostPicker() },
                restoreSurfaces: {
                    NSApplication.shared.unhide(nil)
                    surfaceWindowController.restoreSurfaces()
                },
                showSpeechHistory: { showSpeechHistory() },
                showSettings: { showSettingsPane(.general) },
                showHelp: { UtataneHelp.open() },
                quit: { applicationDelegate.terminate(menuScope: 0, windowScope: 0) }
            ))
            mainPresentationSession.onDisplayChange = { events in sendEvents(events) }
            presentationCoordinator.onCloseRequest = { mode, identifier in
                if mode == .shared {
                    ApplicationTermination.request()
                } else if identifier == mainPresentationSession.identifier {
                    dismissCurrentGhost()
                } else if let runtime = calledGhosts.values.first(where: {
                    $0.ghost.id.path == identifier
                }) {
                    dismissCalledGhost(runtime.ghost)
                }
            }
            applicationDelegate.setOpenNarHandler { urls in
                installNars(from: urls)
            }
            applicationDelegate.setOpenURLHandler { urls in
                for url in urls {
                    _ = handleXUkagakaLink(url)
                }
            }
            basewareUpdateObserver.onWillInstall = { version, detailedVersion in
                broadcastEvent(.shiori(id: "OnBasewareUpdating", references: [
                    0: version, 1: detailedVersion
                ]))
            }
            await model.load()
            showsOnboarding = model.ghosts.isEmpty
            reloadHeadlines()
            await reloadPlugins()
            if !ModuleCatalogConfiguration.requiresInitialSetup {
                selectStartupGhost()
            }
            configurePlayback()
            calendarWindowController.onRead = { schedule, eventID in
                readSchedule(schedule, eventID: eventID)
            }
            calendarWindowController.onCalendarEvent = { eventID, references in
                broadcastEvent(.shiori(id: eventID, references: references))
            }
            calendarWindowController.onTodaySchedulesChange = { references in
                broadcastEvent(.notification(id: "OnScheduleTodayNotify", references: references))
            }
            ipMessengerWindowController.onOpenSettings = {
                showSettingsPane(.network)
            }
            ipMessengerWindowController.onReceiveMessage = { message in
                playIPMessengerMessage(message)
            }
            applyAppearance()
            gamepadMonitor.onEvent = { id, references in
                broadcastEvent(.shiori(id: id, references: references))
            }
            gamepadMonitor.start()
            systemInputMonitor.onEvent = { id, references in
                broadcastEvent(.shiori(id: id, references: references))
            }
            systemInputMonitor.onKeyPress = { references, key in
                let event = GhostEvent.shiori(id: "OnKeyPress", references: references)
                if key.map({ scriptPlayer.keyboardGamepad.hasBinding(for: $0) }) != true {
                    sendEvent(event)
                }
                for runtime in calledGhosts.values where runtime.acceptsKeyboardGamepadInput
                    && key.map({ runtime.player.keyboardGamepad.hasBinding(for: $0) }) != true
                {
                    runtime.send(event)
                }
            }
            systemInputMonitor.focusedGamepad = { window in
                let number = window.windowNumber
                if surfaceWindowController.windowNumbers.contains(number) || balloonWindowController.windowNumbers.contains(number) {
                    return scriptPlayer.keyboardGamepad
                }
                return calledGhosts.values.first(where: {
                    $0.acceptsKeyboardGamepadInput && ($0.surfaceController.windowNumbers.contains(number)
                        || $0.balloonController.windowNumbers.contains(number))
                })?.player.keyboardGamepad
            }
            systemInputMonitor.activeGamepads = {
                [scriptPlayer.keyboardGamepad] + calledGhosts.values.filter(\.acceptsKeyboardGamepadInput).map(\.player.keyboardGamepad)
            }
            systemInputMonitor.start()
            networkStatusMonitor.onChange = { snapshot in
                MacOSPropertySnapshot.network = snapshot
                broadcastEvent(.shiori(id: "OnNetworkStatusChange", references: snapshot.references))
            }
            networkStatusMonitor.start()
            do {
                try sstpServer.start { request in
                    await handleSSTP(request)
                }
            } catch {
                showError(error.localizedDescription)
            }
        }
        .applicationRuntimeTask(in: applicationDelegate.runtimeTasks, key: "playback-settings", id: "\(networkSettings.characterDelayMilliseconds)-\(networkSettings.dialogueDismissalSeconds)") {
            configurePlayback()
        }
        .applicationRuntimeTask(
            in: applicationDelegate.runtimeTasks,
            key: "speech-synthesis-settings",
            id: "\(networkSettings.speechSynthesisEnabled)-\(networkSettings.speechVoiceSettingsByScope)"
        ) {
            configureSpeechSynthesis(notifiesStatusChange: true)
        }
        .applicationRuntimeTask(
            in: applicationDelegate.runtimeTasks,
            key: "speech-recognition-settings",
            id: "\(networkSettings.speechRecognitionEnabled)-\(networkSettings.speechRecognitionLocaleIdentifier)-\(networkSettings.prefersOnDeviceSpeechRecognition)"
        ) {
            await configureSpeechRecognition(notifiesStatusChange: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: .showUtataneGhostPicker)) { _ in
            showGhostPicker()
        }
        .onReceive(NotificationCenter.default.publisher(for: .showUtataneCalendar)) { _ in
            calendarWindowController.showCalendar()
        }
        .onReceive(NotificationCenter.default.publisher(for: .showUtataneIPMessenger)) { _ in
            ipMessengerWindowController.showMessenger()
        }
        .onReceive(NotificationCenter.default.publisher(for: .showUtataneContentExplorer)) { _ in
            showContentExplorer()
        }
        .onReceive(NotificationCenter.default.publisher(for: .restoreUtataneSurfaces)) { _ in
            NSApplication.shared.unhide(nil)
            surfaceWindowController.restoreSurfaces()
        }
        .onReceive(NotificationCenter.default.publisher(for: .showUtataneSpeechHistory)) { _ in
            showSpeechHistory()
        }
        .onReceive(NotificationCenter.default.publisher(for: .showUtataneLayoutPresets)) { _ in showLayoutPresets() }
        .onReceive(NotificationCenter.default.publisher(for: .showUtataneSHIORIDiagnostics)) { _ in showSHIORIDiagnostics(for: .primary) }
        .onReceive(NotificationCenter.default.publisher(for: .showUtataneConfigurationHelp)) { notification in
            let references = notification.userInfo as? [Int: String] ?? [:]
            sendEvent(.shiori(id: "OnConfigurationDialogHelp", references: references))
        }
        .applicationRuntimeTask(in: applicationDelegate.runtimeTasks, key: "display-settings", id: "\(networkSettings.shellScalePercent)-\(networkSettings.automaticallyFitsLargeSurfaces)-\(networkSettings.balloonScalePercent)-\(networkSettings.linksBalloonScale)-\(networkSettings.balloonTextScalePercent)-\(networkSettings.locksShellToDesktopBottom)-\(networkSettings.keepsShellOnScreen)") {
            configureDisplay()
        }
        .applicationRuntimeTask(
            in: applicationDelegate.runtimeTasks,
            key: "ip-messenger",
            id: "\(networkSettings.ipMessengerEnabled)-\(networkSettings.ipMessengerDisplayName)-\(networkSettings.ipMessengerGroupName)-\(networkSettings.ipMessengerPort)-\(networkSettings.ipMessengerBroadcastAddresses)"
        ) {
            ipMessengerWindowController.configure(
                enabled: networkSettings.ipMessengerEnabled,
                configuration: networkSettings.ipMessengerConfiguration
            )
        }
        .applicationRuntimeTask(in: applicationDelegate.runtimeTasks, key: "appearance", id: networkSettings.appearance) {
            applyAppearance()
        }
        .applicationRuntimeTask(in: applicationDelegate.runtimeTasks, key: "dock-icon", id: networkSettings.showsDockIcon) {
            NSApplication.shared.setActivationPolicy(networkSettings.showsDockIcon ? .regular : .accessory)
        }
        .applicationRuntimeTask(
            in: applicationDelegate.runtimeTasks,
            key: "window-level",
            id: networkSettings.windowLevelBehavior
        ) {
            configureWindowLevels()
        }
        .applicationRuntimeTask(
            in: applicationDelegate.runtimeTasks,
            key: "recent-content-limit",
            id: networkSettings.recentContentMaximumCount
        ) {
            recentContentStore.setMaximumCount(networkSettings.recentContentMaximumCount)
            configureContextMenu()
        }
        .applicationRuntimeTask(
            in: applicationDelegate.runtimeTasks,
            key: "window-mode",
            id: "\(networkSettings.windowMode.rawValue)-\(networkSettings.integratesSpeechHistoryInWindowMode)"
        ) {
            let mode = networkSettings.windowMode
            let changeReferences = windowModeChangeDetector.consume(mode)
            let integratesHistory = mode != .off
                && networkSettings.integratesSpeechHistoryInWindowMode
            if !integratesHistory {
                speechHistoryPresenter?.hide()
                calledGhosts.values.forEach { $0.setIntegratesSpeechHistory(false) }
            }
            // Rehosting changes the coordinate space of every presented item.
            // Compare overlap/offscreen state only after the new host settles.
            previousWindowLayoutSnapshot = nil
            presentationCoordinator.setMode(mode)
            presentationCoordinator.setIntegratesSpeechHistory(
                networkSettings.integratesSpeechHistoryInWindowMode
            )
            await propertySystem.register(values: ["baseware.windowmode": mode.sspIdentifier])
            for runtime in calledGhosts.values {
                await runtime.setWindowMode(mode)
            }
            if integratesHistory {
                calledGhosts.values.forEach { $0.setIntegratesSpeechHistory(true) }
            }
            if let changeReferences {
                broadcastWindowModeChange(references: changeReferences)
            }
        }
        .applicationRuntimeTask(in: applicationDelegate.runtimeTasks, key: "random-talk", id: networkSettings.randomTalkIntervalMinutes) {
            let interval = networkSettings.randomTalkIntervalMinutes
            guard interval > 0 else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval * 60))
                guard !Task.isCancelled else { return }
                randomTalkRunner.submit {
                    await sendEventsImmediately([.randomTalk])
                }
            }
        }
        .applicationRuntimeTask(in: applicationDelegate.runtimeTasks, key: "second-change") {
            let taskID = UUID().uuidString
            var tickCount = 0
            var previousDispatchState: String?
            AppLogStore.shared.info("Second-change timer started", category: "Runtime", details: taskID)
            defer {
                AppLogStore.shared.info(
                    "Second-change timer ended",
                    category: "Runtime",
                    details: "id=\(taskID), ticks=\(tickCount), cancelled=\(Task.isCancelled)"
                )
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                tickCount += 1
                refreshFMO()
                let dispatchState = isTransitioningGhost ? "transitioning" : (session == nil ? "no-session" : "ready")
                if dispatchState != previousDispatchState {
                    AppLogStore.shared.info(
                        "Second-change dispatch state: \(dispatchState)",
                        category: "Runtime",
                        details: "id=\(taskID), tick=\(tickCount)",
                        ghostName: currentGhost?.name
                    )
                    previousDispatchState = dispatchState
                }
                let date = DeveloperVirtualClock.date(realDate: Date(), offset: developerVirtualTimeOffset)
                sendSecondChange(at: date)
                sendPluginSecondChange()
                sendClockEvents(at: date)
                dispatchWindowLayoutEvents()
            }
        }
        .applicationRuntimeTask(in: applicationDelegate.runtimeTasks, key: "system-load") {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled, let sample = systemLoadSampler.sample() else { continue }
                dispatchSystemLoadEvents(sample: sample)
            }
        }
        .applicationRuntimeTask(in: applicationDelegate.runtimeTasks, key: "desktop-wallpaper") {
            presentationCoordinator.refreshDesktopWallpapers()
            if let state = desktopWallpaperSampler.sample() {
                _ = desktopWallpaperChangeDetector.consume(state)
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { return }
                presentationCoordinator.refreshDesktopWallpapers()
                guard let state = desktopWallpaperSampler.sample(),
                      let event = desktopWallpaperChangeDetector.consume(state)
                else { continue }
                broadcastEvent(desktopWallpaperGhostEvent(event))
            }
        }
        .applicationRuntimeTask(in: applicationDelegate.runtimeTasks, key: "battery") {
            dispatchBatteryEvents(snapshot: batterySampler.sample())
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { return }
                dispatchBatteryEvents(snapshot: batterySampler.sample())
            }
        }
        .applicationRuntimeTask(in: applicationDelegate.runtimeTasks, key: "recycle-bin") {
            while !Task.isCancelled {
                if let snapshot = recycleBinSampler.sample(), snapshot != previousRecycleBinSnapshot {
                    broadcastEvent(.shiori(
                        id: "OnRecycleBinStatusUpdate",
                        references: snapshot.references(previous: previousRecycleBinSnapshot)
                    ))
                    previousRecycleBinSnapshot = snapshot
                }
                try? await Task.sleep(for: .seconds(5))
            }
        }
        .applicationRuntimeTask(in: applicationDelegate.runtimeTasks, key: "now-playing", id: networkSettings.notifiesNowPlaying) {
            guard networkSettings.notifiesNowPlaying else { return }
            var hasLoggedReadError = false
            while !Task.isCancelled {
                do {
                    let track = try await nowPlayingReader.currentTrack()
                    hasLoggedReadError = false
                    if let changedTrack = nowPlayingChangeDetector.consume(track) {
                        notifyNowPlayingTrack(changedTrack)
                    }
                } catch {
                    if !hasLoggedReadError {
                        AppLogStore.shared.error(
                            "再生中の曲情報を取得できませんでした",
                            category: "NowPlaying",
                            details: error.localizedDescription
                        )
                        hasLoggedReadError = true
                    }
                }
                try? await Task.sleep(for: .seconds(4))
            }
        }
        .applicationRuntimeTask(in: applicationDelegate.runtimeTasks, key: "ghost-selection", id: selectedGhostID) {
            guard !isRestoringLayoutPreset, let selectedGhostID,
                  let ghost = model.ghosts.first(where: { $0.id == selectedGhostID })
            else { return }
            await transition(to: ghost)
        }
        .applicationRuntimeTask(in: applicationDelegate.runtimeTasks, key: "content-update", id: "\(selectedGhostID?.path ?? "")-\(balloon?.directory.path ?? "")-\(networkSettings.automaticContentUpdate)-\(networkSettings.contentUpdateIntervalDays)") {
            guard networkSettings.automaticContentUpdate else { return }
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            if let ghost = currentGhost,
               allowsAutomaticUpdates(for: ghost),
               networkSettings.shouldAutomaticallyUpdateContent(
                   kind: .ghost,
                   directoryName: ghost.rootDirectory.lastPathComponent
               )
            {
                await updateCurrentGhost(isAutomatic: true)
            }
            guard !Task.isCancelled else { return }
            if let balloon,
               networkSettings.shouldAutomaticallyUpdateContent(
                   kind: .balloon,
                   directoryName: balloon.directory.lastPathComponent
               )
            {
                await updateCurrentBalloon(isAutomatic: true)
            }
        }
        .applicationRuntimeTask(in: applicationDelegate.runtimeTasks, key: "calendar-subscriptions", id: "calendar") {
            while !Task.isCancelled {
                await calendarWindowController.refreshSubscriptions()
                do { try await Task.sleep(for: .seconds(3600)) } catch { break }
            }
        }
        .applicationRuntimeTask(in: applicationDelegate.runtimeTasks, key: "headline-refresh", id: "\(networkSettings.automaticHeadlineRefresh)-\(networkSettings.headlineRefreshIntervalMinutes)") {
            guard networkSettings.automaticHeadlineRefresh else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(networkSettings.headlineRefreshIntervalMinutes * 60))
                guard !Task.isCancelled else { return }
                for headline in installedHeadlines {
                    switch headline.kind {
                    case let .rss(feedURL):
                        await fetchRSS(url: feedURL)
                    case .legacyDLL:
                        await fetchLegacyHeadline(headline)
                    }
                }
            }
        }
        .onDisappear {
            AppLogStore.shared.info("Runtime root disappeared", category: "Runtime")
        }
        .background {
            DebugWindowReader { window in
                debugWindow = window
                applicationDelegate.runtimeWindow.attach(to: window) {
                    networkSettings.showsDebugWindow = false
                }
                updateDebugWindowVisibility()
            }
        }
        .onChange(of: networkSettings.showsDebugWindow) { _, isShown in
            updateDebugWindowVisibility(bringForward: isShown)
        }
        .onChange(of: showsOnboarding) {
            updateDebugWindowVisibility()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { notification in
            guard let closingWindow = notification.object as? NSWindow,
                  closingWindow === debugWindow,
                  !showsOnboarding
            else { return }
            networkSettings.showsDebugWindow = false
        }
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.didChangeScreenParametersNotification
        )) { _ in
            dispatchDisplayChangeEvents()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didHideNotification)) { _ in
            broadcastEvent(.shiori(id: "OnWindowStateMinimize", references: [0: "system"]))
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didUnhideNotification)) { _ in
            broadcastEvent(.shiori(id: "OnWindowStateRestore", references: [0: "system"]))
        }
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.didBecomeActiveNotification
        )) { _ in
            broadcastEvent(.shiori(id: "OnDarkTheme", references: darkThemeReferences()))
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(
            for: NSWorkspace.willSleepNotification
        )) { _ in
            broadcastEvent(.shiori(id: "OnDisplayPowerStatus", references: [0: "0"]))
            broadcastEvent(.shiori(id: "OnSysSuspend", references: [:]))
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(
            for: NSWorkspace.didWakeNotification
        )) { _ in
            broadcastEvent(.shiori(id: "OnDisplayPowerStatus", references: [0: "1"]))
            broadcastEvent(.shiori(id: "OnSysResume", references: [0: "normal"]))
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(
            for: NSWorkspace.didMountNotification
        )) { notification in
            dispatchDeviceEvent(id: "OnDeviceArrival", notification: notification)
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(
            for: NSWorkspace.didUnmountNotification
        )) { notification in
            dispatchDeviceEvent(id: "OnDeviceRemove", notification: notification)
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(
            for: NSWorkspace.activeSpaceDidChangeNotification
        )) { _ in
            broadcastEvent(.shiori(id: "OnVirtualDesktopChanged", references: [0: "current", 1: ""]))
            Task {
                try? await Task.sleep(for: .milliseconds(250))
                refreshFullScreenAppState()
            }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(
            for: NSWorkspace.didActivateApplicationNotification
        )) { _ in
            refreshFullScreenAppState()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(
            for: NSWorkspace.sessionDidResignActiveNotification
        )) { _ in
            broadcastEvent(.shiori(id: "OnSessionLock", references: [:]))
            broadcastEvent(.shiori(id: "OnSessionDisconnect", references: [:]))
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(
            for: NSWorkspace.sessionDidBecomeActiveNotification
        )) { _ in
            broadcastEvent(.shiori(id: "OnSessionUnlock", references: [:]))
            broadcastEvent(.shiori(id: "OnSessionReconnect", references: [:]))
        }
    }

    private func refreshFullScreenAppState() {
        let isFullScreen = fullScreenAppDetector.frontmostApplicationHasFullScreenWindow()
        guard isFullScreen != isHiddenForFullScreenApp else { return }
        isHiddenForFullScreenApp = isFullScreen
        surfaceWindowController.setPresentationHidden(isFullScreen)
        balloonWindowController.setPresentationHidden(isFullScreen)
        broadcastEvent(.shiori(
            id: isFullScreen ? "OnFullScreenAppMinimize" : "OnFullScreenAppRestore",
            references: [0: "fullscreen"]
        ))
    }

    private func sharedListProperties() -> [String: String] {
        let plugins = installedPlugins.map { PropertyLists.Plugin(id: $0.id, name: $0.name, path: $0.directory.path) }
        return PropertyLists.values(recent: recentContentStore.items, plugins: plugins, usage: GhostUsageHistory.propertyRows(model.ghosts))
    }

    private func registerCurrentGhostProperties() async {
        var values = MacOSPropertySnapshot.values(geometryProvider: presentationGeometry)
        values["baseware.windowmode"] = networkSettings.windowMode.sspIdentifier
        values["ghostlist.count"] = String(model.ghosts.count)
        for (index, ghost) in model.ghosts.enumerated() {
            values["ghostlist.index(\(index)).name"] = ghost.name
            values["ghostlist.index(\(index)).sakuraname"] = ghost.characters.first(where: { $0.scope == 0 })?.name ?? ghost.name
            values["ghostlist.index(\(index)).keroname"] = ghost.characters.first(where: { $0.scope == 1 })?.name ?? ""
            values["ghostlist.index(\(index)).path"] = ghost.rootDirectory.path
            values["ghostlist.index(\(index)).index"] = String(index)
            for key in [ghost.name, ghost.rootDirectory.path, ghost.rootDirectory.lastPathComponent] {
                values["ghostlist(\(key)).name"] = ghost.name
                values["ghostlist(\(key)).sakuraname"] = ghost.characters.first(where: { $0.scope == 0 })?.name ?? ghost.name
                values["ghostlist(\(key)).keroname"] = ghost.characters.first(where: { $0.scope == 1 })?.name ?? ""
                values["ghostlist(\(key)).path"] = ghost.rootDirectory.path
                values["ghostlist(\(key)).index"] = String(index)
            }
        }
        values["activeghostlist.count"] = String(1 + calledGhosts.count)
        let activeGhosts = [currentGhost].compactMap(\.self) + calledGhosts.values.map(\.ghost)
        for (index, ghost) in activeGhosts.enumerated() {
            let prefix = "activeghostlist.index(\(index))"
            values["\(prefix).name"] = ghost.name
            values["\(prefix).sakuraname"] = ghost.characters.first(where: { $0.scope == 0 })?.name ?? ghost.name
            values["\(prefix).keroname"] = ghost.characters.first(where: { $0.scope == 1 })?.name ?? ""
            values["\(prefix).path"] = ghost.rootDirectory.path
            values["\(prefix).index"] = String(index)
        }
        values["balloonlist.count"] = String(installedBalloons.count)
        for (index, item) in installedBalloons.enumerated() {
            values["balloonlist.index(\(index)).name"] = item.name
            values["balloonlist.index(\(index)).path"] = item.directory.path
            values["balloonlist.index(\(index)).index"] = String(index)
        }
        values["headlinelist.count"] = String(installedHeadlines.count)
        values.merge(sharedListProperties()) { _, new in new }
        if let currentGhost {
            values["currentghost.name"] = currentGhost.name
            values["currentghost.sakuraname"] = currentGhost.characters.first(where: { $0.scope == 0 })?.name ?? currentGhost.name
            values["currentghost.keroname"] = currentGhost.characters.first(where: { $0.scope == 1 })?.name ?? ""
            values["currentghost.path"] = currentGhost.rootDirectory.path
            values["ghostlist.current.name"] = currentGhost.name
            values["ghostlist.current.path"] = currentGhost.rootDirectory.path
            values["currentghost.status"] = scriptPlayer.executionStatus
            values["currentghost.scope.count"] = String(currentGhost.characters.count)
            for character in currentGhost.characters {
                let scope = character.scope
                let prefix = "currentghost.scope(\(scope))"
                values["\(prefix).name"] = character.name
                values["\(prefix).surface.num"] = String(surfaceWindowController.surfaceID(for: scope) ?? -1)
                if let frame = surfaceWindowController.windowFrame(for: scope) {
                    values["\(prefix).surface.x"] = String(Int(frame.midX))
                    values["\(prefix).surface.y"] = String(Int(frame.minY))
                    values["\(prefix).x"] = String(Int(frame.minX))
                    values["\(prefix).y"] = String(Int(frame.minY))
                    values["\(prefix).rect"] = "\(Int(frame.minX)),\(Int(frame.minY)),\(Int(frame.maxX)),\(Int(frame.maxY))"
                }
                if let scale = surfaceWindowController.runtimeScale(for: scope) {
                    values["\(prefix).scaling"] = "\(Int(scale.width * 100)),\(Int(scale.height * 100))"
                }
                if let frame = balloonWindowController.windowFrame(for: scope) {
                    let balloonPrefix = "currentghost.balloon.scope(\(scope))"
                    values["\(balloonPrefix).x"] = String(Int(frame.minX))
                    values["\(balloonPrefix).y"] = String(Int(frame.minY))
                    values["\(balloonPrefix).rect"] = "\(Int(frame.minX)),\(Int(frame.minY)),\(Int(frame.maxX)),\(Int(frame.maxY))"
                }
            }
            if let balloon {
                values["currentghost.balloon.name"] = balloon.name
                values["currentghost.balloon.path"] = balloon.directory.path
            }
            values["currentghost.shelllist.count"] = String(currentGhost.shells.count)
            for (index, shell) in currentGhost.shells.enumerated() {
                let prefix = "currentghost.shelllist.index(\(index))"
                values["\(prefix).name"] = shell.name
                values["\(prefix).path"] = shell.directory.path
                values["\(prefix).index"] = String(index)
                values["currentghost.shelllist(\(shell.name)).name"] = shell.name
                values["currentghost.shelllist(\(shell.name)).path"] = shell.directory.path
                values["currentghost.shelllist(\(shell.name)).index"] = String(index)
            }
            if let selectedShell {
                values["currentghost.shelllist.current.name"] = selectedShell.name
                values["currentghost.shelllist.current.path"] = selectedShell.directory.path
                values["currentghost.shelllist.current.index"] = String(
                    currentGhost.shells.firstIndex(of: selectedShell) ?? 0
                )
            }
        }
        await propertySystem.replaceSnapshot(values)
    }

    private func sendEvent(_ event: GhostEvent) {
        sendEvents([event])
    }

    private func dispatchMouseEvent(_ event: GhostMouseEvent) {
        let inputAt = ProcessInfo.processInfo.systemUptime
        mouseEventCoordinator.submit(
            event,
            request: { request in
                await requestMouseEvent(request, inputAt: inputAt)
            },
            receive: { response in
                if event.kind == .doubleClick {
                    let elapsed = Int((ProcessInfo.processInfo.systemUptime - inputAt) * 1000)
                    AppLogStore.shared.debug("ダブルクリックから再生開始まで \(elapsed) ms", category: "SHIORI",
                                             ghostName: currentGhost?.name)
                }
                receiveMouseResponse(response, event: event, inputAt: inputAt)
            }
        )
    }

    private func requestMouseEvent(_ event: GhostEvent, inputAt: TimeInterval) async -> PersonalityResponse? {
        guard !isTransitioningGhost, let session else { return nil }
        let requestedAt = ProcessInfo.processInfo.systemUptime
        do {
            let response = try await session.response(for: event)
            if case let .mouse(mouseEvent) = event, mouseEvent.kind == .doubleClick {
                let queued = Int((requestedAt - inputAt) * 1000)
                let processed = Int((ProcessInfo.processInfo.systemUptime - requestedAt) * 1000)
                AppLogStore.shared.debug("ダブルクリック応答: 待機 \(queued) ms・SHIORI \(processed) ms",
                                         category: "SHIORI", ghostName: currentGhost?.name)
            }
            return response
        } catch {
            AppLogStore.shared.error(
                "マウスイベント処理エラー: \(error.localizedDescription)",
                category: "SHIORI",
                details: String(describing: error),
                ghostName: currentGhost?.name
            )
            showError(error.localizedDescription)
            return nil
        }
    }

    private func receiveMouseResponse(_ response: PersonalityResponse, event: GhostMouseEvent, inputAt: TimeInterval) {
        if let script = response.script, !script.rawValue.isEmpty, let balloon {
            if event.kind == .doubleClick {
                let ghostName = currentGhost?.name
                scriptPlayer.play(script, balloon: balloon, context: GhostEvent.mouse(event).playbackContext,
                                  onPresentationReady: {
                                      let elapsed = Int((ProcessInfo.processInfo.systemUptime - inputAt) * 1000)
                                      AppLogStore.shared.debug("ダブルクリックから台詞開始まで \(elapsed) ms",
                                                               category: "SHIORI", ghostName: ghostName)
                                  })
            } else {
                scriptPlayer.play(script, balloon: balloon, context: GhostEvent.mouse(event).playbackContext)
            }
        }
        forwardCommunication(from: currentGhost, response: response)
    }

    private func playIPMessengerMessage(_ message: IPMessengerReceivedMessage) {
        guard !isTransitioningGhost, currentGhost != nil, let balloon else { return }
        scriptPlayer.play(
            SakuraScript(rawValue: message.body),
            balloon: balloon,
            policy: .externalMessage
        )
    }

    private func sendEvents(_ events: [GhostEvent]) {
        Task {
            await sendEventsImmediately(events)
        }
    }

    private func sendEventsImmediately(_ events: [GhostEvent]) async {
        guard !isTransitioningGhost, let session, let balloon else { return }
        do {
            for event in events {
                guard let response = try await session.response(for: event) else { continue }
                guard !Task.isCancelled else { return }
                if let script = response.script, !script.rawValue.isEmpty {
                    scriptPlayer.play(script, balloon: balloon, context: event.playbackContext)
                }
                forwardCommunication(from: currentGhost, response: response)
            }
        } catch {
            AppLogStore.shared.error(
                "SHIORIイベント処理エラー: \(error.localizedDescription)",
                category: "SHIORI",
                details: "Events: \(events)\nError: \(error)",
                ghostName: currentGhost?.name
            )
            showError(error.localizedDescription)
        }
    }

    private func sendAnchorSelection(label: String, id: String, arguments: [String]) {
        guard !isTransitioningGhost, let session, let balloon else { return }
        Task {
            do {
                let extended = try await session.response(for: SHIORIEventFactory.anchorSelectExtended(
                    label: label,
                    id: id,
                    arguments: arguments
                ))
                if let extended {
                    forwardCommunication(from: currentGhost, response: extended)
                    if let script = extended.script, !script.rawValue.isEmpty {
                        scriptPlayer.interrupt(with: script, balloon: balloon)
                        return
                    }
                }

                guard let legacy = try await session.response(for: SHIORIEventFactory.anchorSelect(id: id)) else {
                    return
                }
                if let script = legacy.script, !script.rawValue.isEmpty {
                    scriptPlayer.interrupt(with: script, balloon: balloon)
                }
                forwardCommunication(from: currentGhost, response: legacy)
            } catch {
                AppLogStore.shared.error(
                    "アンカー選択イベント処理エラー: \(error.localizedDescription)",
                    category: "SHIORI",
                    details: "Anchor: \(id)\nError: \(error)",
                    ghostName: currentGhost?.name
                )
                showError(error.localizedDescription)
            }
        }
    }

    private func sendChoiceSelection(label: String, id: String, arguments: [String]) {
        if performBuiltInChoice(id: id) {
            return
        }
        guard !isTransitioningGhost, let session, let balloon else {
            return
        }
        Task {
            do {
                let extended = try await session.response(for: SHIORIEventFactory.choiceSelectExtended(
                    label: label,
                    id: id,
                    arguments: arguments
                ))
                if let extended {
                    forwardCommunication(from: currentGhost, response: extended)
                    if let script = extended.script, !script.rawValue.isEmpty {
                        scriptPlayer.play(script, balloon: balloon)
                        return
                    }
                }

                guard let legacy = try await session.response(for: SHIORIEventFactory.choiceSelect(
                    id: id,
                    arguments: arguments
                )) else { return }
                if let script = legacy.script, !script.rawValue.isEmpty {
                    scriptPlayer.play(script, balloon: balloon)
                }
                forwardCommunication(from: currentGhost, response: legacy)
            } catch {
                AppLogStore.shared.error(
                    "選択肢イベント処理エラー: \(error.localizedDescription)",
                    category: "SHIORI",
                    details: "Choice: \(id)\nError: \(error)",
                    ghostName: currentGhost?.name
                )
                showError(error.localizedDescription)
            }
        }
    }

    private func performBuiltInChoice(id: String) -> Bool {
        if ["configuration", "configurationdialog"].contains(id.lowercased()) {
            networkSettings.selectedPane = .advanced
            openSettings()
        } else if id.caseInsensitiveCompare("ghostexplorer") == .orderedSame {
            showGhostPicker()
        } else if id.caseInsensitiveCompare("shellexplorer") == .orderedSame {
            showShellPicker()
        } else if id.caseInsensitiveCompare("balloonexplorer") == .orderedSame {
            showBalloonPicker()
        } else if id.caseInsensitiveCompare("On_Update") == .orderedSame {
            Task { await updateCurrentGhost() }
        } else if let url = URL(string: id), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) {
            NSWorkspace.shared.open(url)
        } else if id.caseInsensitiveCompare("CANCEL_NOTALK") == .orderedSame {
            scriptPlayer.cancel()
        } else {
            return false
        }
        return true
    }

    private func broadcastEvent(_ event: GhostEvent) {
        sendEvent(event)
        for runtime in calledGhosts.values {
            runtime.send(event)
        }
    }

    private func broadcastWindowModeChange(references: [Int: String]) {
        sendEvents([
            .shiori(id: "OnWindowModeChange", references: references)
        ] + presentationGeometry.displayChangeEvents())
        for runtime in calledGhosts.values {
            runtime.sendWindowModeChange(references: references)
        }
    }

    private func notifyNowPlayingTrack(_ track: NowPlayingTrack) {
        guard !isTransitioningGhost else { return }
        let route = track.sspEventRoute
        if let session, let balloon {
            Task {
                do {
                    let extended = try await session.response(for: .shiori(
                        id: route.extendedEventID,
                        references: track.sspExtendedReferences
                    ))
                    if let extended {
                        forwardCommunication(from: currentGhost, response: extended)
                        if let script = extended.script, !script.rawValue.isEmpty {
                            scriptPlayer.play(script, balloon: balloon)
                            return
                        }
                    }
                    guard let legacyEventID = route.legacyEventID,
                          let legacy = try await session.response(for: .shiori(
                              id: legacyEventID,
                              references: [0: track.title, 1: track.artist]
                          )) else { return }
                    if let script = legacy.script, !script.rawValue.isEmpty {
                        scriptPlayer.play(script, balloon: balloon)
                    }
                    forwardCommunication(from: currentGhost, response: legacy)
                } catch {
                    AppLogStore.shared.error(
                        "再生情報イベント処理エラー: \(error.localizedDescription)",
                        category: "SHIORI",
                        details: "Title: \(track.title)\nError: \(error)",
                        ghostName: currentGhost?.name
                    )
                }
            }
        }
        for runtime in calledGhosts.values {
            runtime.sendNowPlayingTrack(track)
        }
    }

    private func dispatchSystemLoadEvents(sample: SystemLoadPercentages) {
        let transitions = systemLoadDetector.consume(sample)
        if transitions.cpuBecameHigh {
            broadcastEvent(.shiori(id: "OnCPULoadHigh", references: [0: String(sample.cpu)]))
        }
        if transitions.cpuBecameLow {
            broadcastEvent(.shiori(id: "OnCPULoadLow", references: [0: String(sample.cpu)]))
        }
        if transitions.memoryBecameHigh {
            broadcastEvent(.shiori(id: "OnMemoryLoadHigh", references: [0: String(sample.memory)]))
        }
        if transitions.memoryBecameLow {
            broadcastEvent(.shiori(id: "OnMemoryLoadLow", references: [0: String(sample.memory)]))
        }
    }

    private func dispatchBatteryEvents(snapshot: BatterySnapshot) {
        MacOSPropertySnapshot.battery = snapshot
        for eventID in batteryTransitionDetector.consume(snapshot) {
            broadcastEvent(.shiori(id: eventID, references: snapshot.references))
        }
    }

    private func dispatchDisplayChangeEvents() {
        presentationCoordinator.screenParametersDidChange()
    }

    private func dispatchDeviceEvent(id: String, notification: Notification) {
        guard let url = notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
        let values = ["volume", url.lastPathComponent, "", url.path]
        broadcastEvent(.shiori(id: id, references: [0: values.joined(separator: "\u{1}")]))
    }

    private func dispatchWindowLayoutEvents(duringMove: Bool = false, finalFrame: Bool = false) {
        let now = ContinuousClock.now
        if duringMove, !finalFrame, let lastWindowLayoutSample,
           lastWindowLayoutSample.duration(to: now) < .milliseconds(100)
        {
            return
        }
        lastWindowLayoutSample = now
        let screenFrames = presentationGeometry.visibleFrames
        var targets: [(
            id: String,
            name: String,
            controller: SurfaceWindowController,
            send: @MainActor @Sendable (GhostEvent) -> Void
        )] = []
        if let currentGhost {
            let name = currentGhost.characterName(for: 0, shell: selectedShell) ?? currentGhost.name
            targets.append((currentGhost.id.path, name, surfaceWindowController, sendEvent))
        }
        for runtime in calledGhosts.values {
            let name = runtime.ghost.characterName(for: 0, shell: runtime.shell) ?? runtime.ghost.name
            targets.append((runtime.ghost.id.path, name, runtime.surfaceController, runtime.send))
        }
        targets.sort { $0.id < $1.id }
        let entries = targets.flatMap { target in
            target.controller.visibleScopes.compactMap { scope in
                target.controller.windowLayoutEntry(
                    for: scope,
                    ownerID: target.id,
                    characterName: target.name,
                    visibleScreenFrames: screenFrames
                )
            }
        }
        let current = WindowLayoutSnapshot(entries: entries)
        let previous = previousWindowLayoutSnapshot
        guard previous != current else { return }
        previousWindowLayoutSnapshot = current
        guard let previous else { return }
        let moving = Dictionary(uniqueKeysWithValues: targets.map {
            ($0.id, $0.controller.scriptMoveEventIDsByScope)
        })
        let events: [(WindowLayoutSnapshot.Change, String, String, Bool)] = [
            (.overlap, "OnOverlap", "OnOtherOverlap", networkSettings.notifiesWindowOverlap),
            (.offscreen, "OnOffscreen", "OnOtherOffscreen", networkSettings.notifiesWindowOffscreen)
        ]
        for (change, localEvent, globalEvent, enabled) in events {
            for target in targets where enabled || target.controller.forcesScriptMoveLayoutEvents {
                if let references = current.references(
                    for: change, previous: previous, receiver: target.id, global: false, moving: moving
                ) {
                    target.send(.shiori(id: localEvent, references: references))
                }
                if let references = current.references(
                    for: change, previous: previous, receiver: target.id, global: true, moving: moving
                ) {
                    target.send(.shiori(id: globalEvent, references: references))
                }
            }
        }
    }

    private func sendFileDropEvents(scope: Int, urls: [URL]) {
        guard !urls.isEmpty, let session, let balloon else { return }
        for event in FileDropEventRouter.directoryEvents(scope: scope, urls: urls) {
            sendEvent(event)
        }
        Task {
            do {
                let responses = try await FileDropEventRouter.responses(scope: scope, urls: urls) {
                    try await session.response(for: $0)
                }
                if !responses.isEmpty {
                    for (index, response) in responses.enumerated() {
                        if let script = response.script {
                            if index == 0 {
                                scriptPlayer.play(script, balloon: balloon)
                            } else {
                                scriptPlayer.enqueue(script, balloon: balloon)
                            }
                        }
                        forwardCommunication(from: currentGhost, response: response)
                    }
                    return
                }
                if urls.count == 1, let url = urls.first, await changeDesktopWallpaper(to: url) {
                    sendEvent(.shiori(id: "OnWallpaperChange", references: [0: url.path]))
                    return
                }
                guard let url = urls.first,
                      let viewerEvent = FileDropEventRouter.viewerOpened(scope: scope, urls: urls),
                      NSWorkspace.shared.open(url)
                else { return }
                sendEvent(viewerEvent)
            } catch {
                AppLogStore.shared.error(
                    "ファイルドロップ処理エラー: \(error.localizedDescription)",
                    category: "SHIORI",
                    details: "Files: \(urls.map(\.path).joined(separator: "\n"))"
                )
            }
        }
    }

    private func changeDesktopWallpaper(to url: URL) async -> Bool {
        guard let contentType = UTType(filenameExtension: url.pathExtension),
              contentType.conforms(to: .image)
        else { return false }
        do {
            for screen in NSScreen.screens {
                try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
            }
            return true
        } catch {
            AppLogStore.shared.warning(
                "壁紙を変更できませんでした",
                category: "Wallpaper",
                details: error.localizedDescription
            )
            return false
        }
    }

    private func setDesktopWallpaper(
        _ command: SakuraScriptWallpaperCommand,
        calledRuntime: CalledGhostRuntime?
    ) async {
        let ghost = calledRuntime?.ghost ?? currentGhost
        let candidates: [URL]
        if let file = command.file, !file.isEmpty {
            let normalized = file.replacingOccurrences(of: "\\", with: "/")
            candidates = [
                ghost?.rootDirectory.appending(path: "ghost/master").appending(path: normalized),
                ghost?.rootDirectory.appending(path: normalized)
            ].compactMap { candidate in
                guard let candidate, let root = ghost?.rootDirectory.standardizedFileURL else { return nil }
                let resolved = candidate.standardizedFileURL
                return resolved.path.hasPrefix(root.path + "/") ? resolved : nil
            }
        } else if let color = command.color.flatMap(desktopWallpaperColor),
                  let solidURL = solidWallpaperURL(color: color)
        {
            candidates = [solidURL]
        } else {
            return
        }
        guard let url = candidates.first(where: { candidate in
            FileManager.default.fileExists(atPath: candidate.standardizedFileURL.path)
        }),
            let contentType = UTType(filenameExtension: url.pathExtension),
            contentType.conforms(to: .image)
        else { return }

        var options: [NSWorkspace.DesktopImageOptionKey: Any] = [:]
        switch command.position {
        case "stretch":
            options[.imageScaling] = NSImageScaling.scaleAxesIndependently.rawValue
            options[.allowClipping] = true
        case "fill", "span", "stretch-x", "stretch-y":
            options[.imageScaling] = NSImageScaling.scaleProportionallyUpOrDown.rawValue
            options[.allowClipping] = true
        case "fit":
            options[.imageScaling] = NSImageScaling.scaleProportionallyDown.rawValue
            options[.allowClipping] = false
        default:
            options[.imageScaling] = NSImageScaling.scaleNone.rawValue
            options[.allowClipping] = command.position == "tile"
        }
        if let color = command.color.flatMap(desktopWallpaperColor) {
            options[.fillColor] = color
        }
        do {
            for screen in NSScreen.screens {
                try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: options)
            }
        } catch {
            AppLogStore.shared.warning(
                "壁紙を変更できませんでした",
                category: "Wallpaper",
                details: error.localizedDescription
            )
        }
    }

    private func solidWallpaperURL(color: NSColor) -> URL? {
        let directory = ContentRoot.contentDirectory.appending(path: "State", directoryHint: .isDirectory)
        let url = directory.appending(path: "sakura-script-wallpaper.png")
        let image = NSImage(size: NSSize(width: 2, height: 2))
        image.lockFocus()
        color.setFill()
        NSRect(x: 0, y: 0, width: 2, height: 2).fill()
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let data = bitmap.representation(using: .png, properties: [:])
        else { return nil }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            AppLogStore.shared.warning(
                "単色壁紙を作成できませんでした",
                category: "Wallpaper",
                details: error.localizedDescription
            )
            return nil
        }
    }

    private func desktopWallpaperColor(_ value: String) -> NSColor? {
        let names: [String: NSColor] = [
            "black": .black, "white": .white, "red": .red, "green": .green,
            "blue": .blue, "yellow": .yellow, "gray": .gray, "grey": .gray,
            "navy": NSColor(calibratedRed: 0, green: 0, blue: 0.5, alpha: 1)
        ]
        let lowercased = value.lowercased()
        if let named = names[lowercased] {
            return named
        }
        if lowercased.hasPrefix("#"), lowercased.count == 7,
           let rgb = Int(lowercased.dropFirst(), radix: 16)
        {
            return NSColor(
                calibratedRed: CGFloat((rgb >> 16) & 0xFF) / 255,
                green: CGFloat((rgb >> 8) & 0xFF) / 255,
                blue: CGFloat(rgb & 0xFF) / 255,
                alpha: 1
            )
        }
        let components = value.split(separator: ",").map(String.init)
        guard components.count == 3 else { return nil }
        let values = components.compactMap { component -> CGFloat? in
            if component.hasSuffix("%"), let percent = Double(component.dropLast()) {
                return CGFloat(min(max(percent, 0), 100) / 100)
            }
            guard let byte = Double(component) else { return nil }
            return CGFloat(min(max(byte, 0), 255) / 255)
        }
        guard values.count == 3 else { return nil }
        return NSColor(calibratedRed: values[0], green: values[1], blue: values[2], alpha: 1)
    }

    private func handleURLDrop(scope: Int, url: URL) {
        if handleXUkagakaLink(url) {
            return
        }
        guard let session, let balloon else { return }
        let isCalendar = CalendarSubscriptionURL.matches(url)
        let plannedAction = isCalendar ? "ical" : (url.pathExtension.caseInsensitiveCompare("nar") == .orderedSame ? "nar" : "unknown")
        let queryReferences = [
            0: url.absoluteString,
            1: String(scope),
            2: isCalendar ? "text/calendar" : FileDropEventRouter.mimeType(url),
            3: plannedAction
        ]
        Task {
            do {
                if let response = try await session.response(for: .shiori(
                    id: "OnURLQuery",
                    references: queryReferences
                )), let script = response.script {
                    scriptPlayer.play(script, balloon: balloon)
                    forwardCommunication(from: currentGhost, response: response)
                    return
                }
                if isCalendar {
                    try await calendarWindowController.subscribe(from: url)
                    return
                }
                guard plannedAction == "nar" else { return }
                sendEvent(.shiori(id: "OnURLDropping", references: [
                    0: url.absoluteString, 1: String(scope)
                ]))
                let localURL = try await downloadDroppedNar(from: url)
                sendEvent(.shiori(id: "OnURLDropped", references: [
                    0: localURL.path, 1: url.absoluteString, 2: String(scope)
                ]))
                installNars(from: [localURL])
            } catch {
                sendEvent(.shiori(id: "OnURLDropFailure", references: [
                    0: "", 1: urlDropFailureReason(error), 2: url.absoluteString, 3: String(scope)
                ]))
            }
        }
    }

    private func handleXUkagakaLink(_ url: URL) -> Bool {
        guard let values = xUkagakaLinkValues(url), let type = values["type"]?.lowercased() else {
            return false
        }
        switch type {
        case "event":
            guard let target = values["ghost"], let info = values["info"] else { return true }
            if let currentGhost, ghost(currentGhost, matches: target) {
                sendEvent(.shiori(id: "OnXUkagakaLinkOpen", references: [0: info]))
            } else if let runtime = calledGhosts.values.first(where: { ghost($0.ghost, matches: target) }) {
                runtime.send(.shiori(id: "OnXUkagakaLinkOpen", references: [0: info]))
            }
        case "install":
            guard let source = values["url"].flatMap(URL.init(string:)), isWebURL(source) else { return true }
            Task {
                do {
                    let localURL = try await downloadDroppedNar(from: source)
                    installNars(from: [localURL])
                } catch {
                    showError(error.localizedDescription)
                }
            }
        case "homeurl":
            guard let homeURL = values["url"].flatMap(URL.init(string:)), isWebURL(homeURL) else { return true }
            Task { await installFromHomeURL(homeURL) }
        default:
            return false
        }
        return true
    }

    private func playSakuraScriptFile(_ file: SakuraScriptFile) async throws {
        var target = currentGhost
        var previous: Task<Void, Never>?
        var playbacks: [Task<Void, Never>] = []
        defer { playbacks.forEach { $0.cancel() } }
        for step in file.steps {
            try Task.checkCancellation()
            switch step {
            case let .ghost(name):
                guard let selected = model.ghosts.first(where: { ghost($0, matches: name) }) else { throw CocoaError(.fileNoSuchFile) }
                if selected.id != currentGhost?.id, calledGhosts[selected.id] == nil {
                    try await startCalledGhost(selected)
                }
                target = selected
            case let .wait(milliseconds): try await Task.sleep(for: .milliseconds(milliseconds))
            case let .script(source, waitsForPrevious):
                if waitsForPrevious {
                    await previous?.value
                }
                let player: SakuraScriptPlayer
                let selectedBalloon: BalloonDefinition
                if let target, let runtime = calledGhosts[target.id] {
                    player = runtime.player; selectedBalloon = runtime.balloon
                } else if target?.id == currentGhost?.id, let balloon {
                    player = scriptPlayer; selectedBalloon = balloon
                } else {
                    throw CocoaError(.fileNoSuchFile)
                }
                let task = Task { await player.playAndWait(SakuraScript(rawValue: source), balloon: selectedBalloon) }
                previous = task
                playbacks.append(task)
            }
        }
        for playback in playbacks {
            await playback.value
        }
    }

    private func installFromHomeURL(_ homeURL: URL) async {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory.appending(
            path: "utatane-homeurl-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        let archive = fileManager.temporaryDirectory.appending(
            path: "utatane-url-drop-\(UUID().uuidString).nar", directoryHint: .notDirectory
        )
        do {
            try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
            defer { try? fileManager.removeItem(at: root) }
            _ = try await ContentNetworkUpdater().update(rootDirectory: root, homeURL: homeURL)
            _ = try ArchiveOperationRunner().compress(
                destinationArchiveURL: archive,
                sourceDirectoryURL: root,
                appliesNarExclusions: false
            )
            installNars(from: [archive])
        } catch {
            try? fileManager.removeItem(at: archive)
            showError(error.localizedDescription)
        }
    }

    private func isWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "https" || scheme == "http"
    }

    private func sendSecondChange(at date: Date) {
        if Calendar.current.component(.second, from: date) == 0 {
            broadcastEvent(.notification(id: "rateofusegraph", references: GhostUsageHistory.references(model.ghosts)))
        }
        calendarWindowController.checkFiveMinuteReminders(at: date)
        guard !isTransitioningGhost else { return }
        let references = secondChangeReferences(for: surfaceWindowController)
        if let session {
            let canTalk = scriptPlayer.canTalk
            var primaryReferences = references
            // UKADOC / SSP standard: 1 for talkable, 0 while dialogue is being played.
            primaryReferences[3] = canTalk ? "1" : "0"
            secondChangeRunner.submit {
                do {
                    guard let response = try await session.response(for: .shiori(
                        id: "OnSecondChange",
                        references: primaryReferences
                    )) else { return }
                    guard !Task.isCancelled, scriptPlayer.canTalk else { return }
                    if let script = response.script, let balloon {
                        scriptPlayer.enqueuePeriodic(script, balloon: balloon, eventID: "OnSecondChange")
                    }
                    forwardCommunication(from: currentGhost, response: response)
                } catch {
                    AppLogStore.shared.error(
                        "OnSecondChangeエラー: \(error.localizedDescription)",
                        category: "SHIORI",
                        details: String(describing: error),
                        ghostName: currentGhost?.name
                    )
                    showError(error.localizedDescription)
                }
            }
        }
        for runtime in calledGhosts.values {
            runtime.sendSecondChange(references: secondChangeReferences(for: runtime.surfaceController))
        }
    }

    private func textInputAppearance(
        style: BalloonInputStyle,
        balloonID: Int? = nil
    ) -> TextInputWindowController.Appearance? {
        guard let balloon else { return nil }
        let id = balloonID ?? style.rawValue
        let effective = balloonLoader.effectiveInputDefinition(for: balloon, id: id)
        return TextInputWindowController.Appearance(
            balloon: effective,
            backgroundImageURL: balloonLoader.inputImageURL(id: id, in: balloon)
        )
    }

    private func readSchedule(_ schedule: UtataneSchedule, eventID: String) {
        guard let session else { return }
        Task {
            let response = try? await session.handle(event: .shiori(id: eventID, references: [
                0: schedule.type,
                1: schedule.caption,
                2: schedule.subtitle,
                3: schedule.script
            ]))
            let fallback = schedule.script.isEmpty
                ? SakuraScript(rawValue: "\\0\(schedule.caption)\\e")
                : SakuraScript(rawValue: schedule.script)
            let script = response ?? fallback
            if let balloon {
                scriptPlayer.play(script, balloon: balloon)
            }
        }
    }

    private func sendPluginSecondChange() {
        pluginSecondChangeRunner.submit {
            for (plugin, response) in await pluginRuntime.secondChangeResponses() {
                guard !Task.isCancelled else { return }
                if let script = await resolvePluginResponse(response, pluginID: plugin.id), let balloon {
                    scriptPlayer.play(script, balloon: balloon)
                }
            }
        }
    }

    private func runningPluginTargets() -> [SSTPTarget] {
        var targets: [SSTPTarget] = []
        if let currentGhost, let session, let balloon, let selectedShell {
            targets.append((currentGhost, session, scriptPlayer, balloon, selectedShell))
        }
        targets += calledGhosts.values.sorted { $0.ghost.id.path < $1.ghost.id.path }.map {
            ($0.ghost, $0.session, $0.player, $0.balloon, $0.shell)
        }
        return targets
    }

    private func isCurrentPluginTarget(_ target: SSTPTarget) -> Bool {
        if currentGhost?.id == target.ghost.id {
            return session === target.session
        }
        return calledGhosts[target.ghost.id]?.session === target.session
    }

    @MainActor
    private func resolvePluginResponse(_ response: PluginResponse, pluginID: String,
                                       callerGhostID: URL? = nil) async -> SakuraScriptPluginPlayback?
    {
        let generation = pluginInteractionGeneration
        let targets = runningPluginTargets()
        let indexed = Dictionary(uniqueKeysWithValues: targets.map { ($0.ghost.id, $0) })
        let caller = callerGhostID ?? currentGhost?.id
        let descriptors = targets.map { target in
            PluginGhostTarget(id: target.ghost.id, names: [target.ghost.name,
                                                           target.ghost.rootDirectory.lastPathComponent,
                                                           SSTPFMORecord.identifier(for: target.ghost.rootDirectory)]
                    + target.ghost.characters.compactMap(\.name)
                    + [target.ghost.characterName(for: 0, shell: target.shell)].compactMap(\.self))
        }
        let replies = await PluginResponseRouter.route(response, callerID: caller, running: descriptors) { id, event, references, notifies in
            guard let target = indexed[id], isCurrentPluginTarget(target) else { return nil }
            let reply = try? await target.session.response(for: notifies
                ? .notification(id: event, references: references)
                : .shiori(id: event, references: references))
            return reply?.script?.rawValue
        }
        guard generation == pluginInteractionGeneration else { return nil }
        var callerReply: SakuraScriptPluginPlayback?
        for reply in replies {
            guard let target = indexed[reply.ghostID], isCurrentPluginTarget(target) else { continue }
            let playback = SakuraScriptPluginPlayback(script: SakuraScript(rawValue: reply.script),
                                                      origin: reply.isPluginScript ? .init(id: pluginID, resourceDirectory: installedPlugins.first { $0.id == pluginID }?.directory, generation: pluginInteractionGeneration) : nil, flags: reply.flags)
            if reply.ghostID == caller {
                callerReply = playback
            } else {
                target.player.play(playback, balloon: target.balloon)
            }
        }
        return callerReply
    }

    @MainActor
    private func showPluginInput(origin: SakuraScriptPluginOrigin, command: SakuraScriptInputCommand,
                                 scope: Int, callerGhostID: URL?) async -> SakuraScriptPluginPlayback?
    {
        guard origin.generation == nil || origin.generation == pluginInteractionGeneration,
              let target = runningPluginTargets().first(where: { $0.ghost.id == callerGhostID }) else { return nil }
        let isCurrent: @MainActor @Sendable () -> Bool = {
            isCurrentPluginTarget(target) && (origin.generation == nil || origin.generation == pluginInteractionGeneration)
        }
        var pendingReply: SakuraScriptPluginPlayback?
        let sendEvent: @MainActor @Sendable (GhostEvent) async -> SakuraScript? = { event in
            guard isCurrent(), case let .shiori(id, references) = event else { return nil }
            let arguments = references.keys.max().map { maximum in (0 ... maximum).map { references[$0] ?? "" } } ?? []
            let reply = await invokePlugin(target: origin.id, event: id, arguments: arguments,
                                           reflectsResponse: true, callerGhostID: target.ghost.id)
            guard isCurrent() else { return nil }
            pendingReply = reply
            return reply?.script
        }
        let playResponse: @MainActor @Sendable (SakuraScript) -> Void = { reply in
            guard isCurrent() else { return }
            if let pendingReply, pendingReply.script == reply {
                target.player.play(pendingReply, balloon: target.balloon)
            }
        }
        let response: SakuraScript?
        if let runtime = calledGhosts[target.ghost.id] {
            response = await runtime.showPluginInput(command: command, scope: scope, ownerID: origin.interactionID, isCurrent: isCurrent, sendEvent: sendEvent, playResponse: playResponse)
        } else {
            let appearance = command.kind == .textArea
                ? TextInputWindowController.Appearance.textArea(balloon: target.balloon, balloonID: command.balloonID,
                                                                scope: scope, surfaceID: balloonWindowController.displayedSurfaceID(for: scope))
                : textInputAppearance(style: .input, balloonID: command.balloonID)
            let controller = command.kind == .textArea ? textAreaWindowController : textInputWindowController
            response = await controller.showScriptInput(command: command, appearance: appearance, ownerID: origin.interactionID, isCurrent: isCurrent, sendEvent: sendEvent, playResponse: playResponse)
        }
        guard isCurrent(), let response, pendingReply?.script == response else { return nil }
        return pendingReply
    }

    @MainActor
    private func resolvePluginSelection(origin: SakuraScriptPluginOrigin, link: BalloonTextLink, label: String,
                                        callerGhostID: URL? = nil) async -> SakuraScriptPluginPlayback?
    {
        guard !isTransitioningGhost, origin.generation == nil || origin.generation == pluginInteractionGeneration,
              let target = runningPluginTargets().first(where: { $0.ghost.id == (callerGhostID ?? currentGhost?.id) })
        else { return nil }
        let activeSession = target.session
        var ghostReply: SakuraScript?
        var pluginReply: SakuraScriptPluginPlayback?
        for event in link.pluginSelectionEvents(label: label) {
            if ghostReply == nil {
                let references = Dictionary(uniqueKeysWithValues: event.arguments.enumerated().map { ($0.offset, $0.element) })
                if let response = try? await activeSession.response(for: .shiori(id: event.id, references: references)) {
                    forwardCommunication(from: target.ghost, response: response)
                    if let script = response.script, !script.rawValue.isEmpty {
                        ghostReply = script
                    }
                }
            }
            if pluginReply == nil {
                pluginReply = await invokePlugin(target: origin.id, event: event.id, arguments: event.arguments, reflectsResponse: true, callerGhostID: target.ghost.id)
            }
        }
        guard isCurrentPluginTarget(target), origin.generation == nil || origin.generation == pluginInteractionGeneration else { return nil }
        return pluginReply ?? ghostReply.map { .init(script: $0) }
    }

    @MainActor
    private func invokePlugin(
        target: String,
        event: String,
        arguments: [String],
        reflectsResponse: Bool,
        callerGhostID: URL? = nil
    ) async -> SakuraScriptPluginPlayback? {
        let caller = runningPluginTargets().first { $0.ghost.id == (callerGhostID ?? currentGhost?.id) }
        if callerGhostID != nil, caller == nil {
            return nil
        }
        let references = Dictionary(uniqueKeysWithValues: arguments.enumerated().map { ($0.offset, $0.element) })
        do {
            let response = try await pluginRuntime.request(
                pluginIDOrName: target,
                method: reflectsResponse ? "GET" : "NOTIFY",
                event: event,
                sender: caller?.ghost.name,
                references: references
            )
            if let caller, !isCurrentPluginTarget(caller) {
                return nil
            }
            guard let response else {
                return await (pluginFailureScript(
                    reason: pluginExists(target) ? "disabled" : "notfound",
                    target: target,
                    event: event,
                    arguments: arguments,
                    reflectsResponse: reflectsResponse,
                    targetSession: caller?.session
                )).map { .init(script: $0) }
            }
            if response.statusCode == 204 {
                return nil
            }
            guard response.statusCode == 200 else {
                return await (pluginFailureScript(
                    reason: String(response.statusCode),
                    target: target,
                    event: event,
                    arguments: arguments,
                    reflectsResponse: reflectsResponse,
                    targetSession: caller?.session
                )).map { .init(script: $0) }
            }
            let pluginID = installedPlugins.first {
                $0.id.caseInsensitiveCompare(target) == .orderedSame || $0.name.caseInsensitiveCompare(target) == .orderedSame
            }?.id ?? target
            return reflectsResponse ? await resolvePluginResponse(response, pluginID: pluginID, callerGhostID: caller?.ghost.id) : nil
        } catch {
            if let caller, !isCurrentPluginTarget(caller) {
                return nil
            }
            AppLogStore.shared.error(
                "プラグイン実行エラー: \(target) / \(event): \(error.localizedDescription)",
                category: "Plugin"
            )
            return await (pluginFailureScript(
                reason: "500",
                target: target,
                event: event,
                arguments: arguments,
                reflectsResponse: reflectsResponse,
                targetSession: caller?.session
            )).map { .init(script: $0) }
        }
    }

    private func pluginExists(_ target: String) -> Bool {
        installedPlugins.contains {
            $0.id.caseInsensitiveCompare(target) == .orderedSame
                || $0.name.caseInsensitiveCompare(target) == .orderedSame
        }
    }

    @MainActor
    private func pluginFailureScript(
        reason: String,
        target: String,
        event: String,
        arguments: [String],
        reflectsResponse: Bool,
        targetSession: GhostSession? = nil
    ) async -> SakuraScript? {
        guard let activeSession = targetSession ?? session else { return nil }
        var references = [0: reason, 1: target, 2: event]
        for (index, argument) in arguments.enumerated() {
            references[index + 3] = argument
        }
        let failureEvent = reflectsResponse ? "OnRaisePluginFailure" : "OnNotifyPluginFailure"
        let script = try? await activeSession.handle(event: .shiori(id: failureEvent, references: references))
        return reflectsResponse ? script : nil
    }

    private func sendClockEvents(at date: Date) {
        calendarWindowController.checkTodayScheduleChanges(at: date)
        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        defer { lastClockMinute = components }
        guard let previous = lastClockMinute else { return }

        let minuteChanged = previous.year != components.year
            || previous.month != components.month
            || previous.day != components.day
            || previous.hour != components.hour
            || previous.minute != components.minute
        if minuteChanged {
            sendTimedEvent(id: "OnMinuteChange", waitsUntilTalkable: false)
        }
        if previous.hour != components.hour {
            pendingHourTimeSignal = true
            for runtime in calledGhosts.values {
                runtime.scheduleHourTimeSignal()
            }
        }
        if pendingHourTimeSignal, scriptPlayer.canTalk {
            pendingHourTimeSignal = false
            sendTimedEvent(id: "OnHourTimeSignal", waitsUntilTalkable: true, includesCalledGhosts: false)
        }
        for runtime in calledGhosts.values {
            runtime.flushHourTimeSignal(references: secondChangeReferences(for: runtime.surfaceController))
        }
    }

    private func sendTimedEvent(
        id: String,
        waitsUntilTalkable: Bool,
        includesCalledGhosts: Bool = true
    ) {
        let canTalk = scriptPlayer.canTalk
        guard !waitsUntilTalkable || canTalk else { return }
        var references = secondChangeReferences(for: surfaceWindowController)
        references[3] = canTalk ? "1" : "0"
        if let session {
            Task {
                guard let response = try? await session.response(for: .shiori(id: id, references: references)) else {
                    return
                }
                guard canTalk else { return }
                if let script = response.script, let balloon {
                    scriptPlayer.play(script, balloon: balloon)
                }
                forwardCommunication(from: currentGhost, response: response)
            }
        }
        guard includesCalledGhosts else { return }
        for runtime in calledGhosts.values {
            runtime.sendTimedEvent(
                id: id,
                references: secondChangeReferences(for: runtime.surfaceController),
                waitsUntilTalkable: waitsUntilTalkable
            )
        }
    }

    private func secondChangeReferences(for controller: SurfaceWindowController) -> [Int: String] {
        let frames = controller.visibleScopes.compactMap { controller.windowFrame(for: $0) }
        let isClipped = frames.contains { frame in
            !presentationGeometry.visibleFrames.contains { $0.contains(frame) }
        }
        let otherControllers = [surfaceWindowController] + calledGhosts.values.map(\.surfaceController)
        let otherFrames = otherControllers.filter { $0 !== controller }.flatMap { other in
            other.visibleScopes.compactMap { other.windowFrame(for: $0) }
        }
        let isOverlapping = frames.contains { frame in
            otherFrames.contains { $0.intersects(frame) }
        }
        return [
            0: String(Int(ProcessInfo.processInfo.systemUptime / 3600)),
            1: isClipped ? "1" : "0",
            2: isOverlapping ? "1" : "0",
            4: String(Int(CGEventSource.secondsSinceLastEventType(
                .combinedSessionState,
                eventType: .null
            )))
        ]
    }

    private func currentSurfaceReferences(for controller: SurfaceWindowController) -> [Int: String] {
        Dictionary(uniqueKeysWithValues: [0, 1].map { scope in
            (scope, String(controller.surfaceID(for: scope) ?? -1))
        })
    }

    private func transition(to ghost: InstalledGhost, forceReload: Bool = false) async {
        guard forceReload || currentGhost?.id != ghost.id else { return }
        if !winePreferredGhostIDs.contains(ghost.id.standardizedFileURL),
           await !offerMissingModules(for: [ghost])
        {
            selectedGhostID = currentGhost?.id
            return
        }
        let previousGhost = currentGhost
        let isReload = forceReload && previousGhost?.id == ghost.id
        let reloadPresentation = isReload
            ? surfaceWindowController.captureReloadPresentation() : nil
        let statusToken = statusWindowController.show("「\(ghost.name)」を起動中…")
        defer { statusWindowController.hide(token: statusToken) }
        httpRequests.cancel(reportFailure: false)
        isTransitioningGhost = true
        defer {
            isTransitioningGhost = false
            if session != nil {
                scriptPlayer.keyboardGamepad.activate()
            }
        }
        if let called = calledGhosts.removeValue(forKey: ghost.id) {
            shioriActive.remove(ghost.id)
            refreshFMO()
            _ = await called.stop()
        }
        let raisesChangingEvent = nextGhostTransitionRaisesEvent
        nextGhostTransitionRaisesEvent = true
        let changeScript = await closeCurrentGhost(reason: raisesChangingEvent
            ? .ghostChangingDetailed(
                name: ghost.characters.first(where: { $0.scope == 0 })?.name ?? ghost.name,
                mode: "manual",
                ghostName: ghost.name,
                path: ghost.rootDirectory.path
            )
            : .silent, isReload: isReload)
        guard !Task.isCancelled else { return }
        let startup: GhostStartup = if let previousGhost {
            .changed(from: previousGhost, script: changeScript)
        } else {
            .boot
        }
        switch await activate(ghost, startup: startup, reloadPresentation: reloadPresentation, isReload: isReload) {
        case .success:
            recentContentStore.record(kind: .ghost, identifier: ghost.rootDirectory.path, name: ghost.name)
            if let balloon {
                recentContentStore.record(
                    kind: .balloon,
                    identifier: balloon.directory.path,
                    name: balloon.name
                )
            }
            configureContextMenu()
            AppLogStore.shared.info("「\(ghost.name)」の起動が完了しました", category: "Ghost", ghostName: ghost.name)
            return
        case let .failure(error):
            AppLogStore.shared.error(
                "「\(ghost.name)」の起動に失敗しました: \(error.localizedDescription)",
                category: "Ghost",
                details: String(describing: error),
                ghostName: ghost.name
            )
            let fallbackCandidates = ([previousGhost].compactMap(\.self) + model.ghosts)
                .reduce(into: [InstalledGhost]()) { result, candidate in
                    guard candidate.id != ghost.id,
                          !result.contains(where: { $0.id == candidate.id })
                    else { return }
                    result.append(candidate)
                }
            for fallback in fallbackCandidates {
                let fallbackToken = statusWindowController.show(
                    "「\(ghost.name)」を起動できなかったため「\(fallback.name)」を起動中…"
                )
                let fallbackResult = await activate(fallback, startup: startup)
                statusWindowController.hide(token: fallbackToken)
                if case .success = fallbackResult {
                    selectedGhostID = fallback.id
                    AppLogStore.shared.warning(
                        "起動失敗のため「\(fallback.name)」へ切り替えました",
                        category: "Ghost",
                        details: "Failed ghost: \(ghost.name)\nError: \(error)",
                        ghostName: ghost.name
                    )
                    showError("「\(ghost.name)」は起動できませんでした。現在は代わりに「\(fallback.name)」を表示しています。\n\n原因: \(error.localizedDescription)")
                    return
                }
            }
            currentGhost = nil
            selectedGhostID = nil
            showError("「\(ghost.name)」を起動できず、代わりに起動できるゴーストも見つからなかった。\n\(error.localizedDescription)")
        }
    }

    private func closeCurrentGhost(reason: GhostStopReason, isReload: Bool = false) async -> String {
        realtimeVoiceWindowController?.close()
        guard let activeSession = session else { return "" }
        if let ghost = currentGhost {
            GhostUsageHistory.store.end(ghost.rootDirectory.path)
        }
        firstEyesightWindowController.close()
        textAreaWindowController.close()

        do {
            if reason == .vanish {
                var finalScript = ""
                if let vanishScript = try await activeSession.handle(event: .shiori(
                    id: "OnVanishSelected",
                    references: [:]
                )) {
                    finalScript = vanishScript.rawValue
                    if let balloon {
                        await scriptPlayer.playAndWait(
                            vanishScript,
                            balloon: balloon,
                            context: .init(eventID: "OnVanishSelected")
                        )
                    }
                    if scriptPlayer.didCancelVanishPlayback {
                        return finalScript
                    }
                }
                randomTalkRunner.cancel()
                secondChangeRunner.cancel()
                pluginSecondChangeRunner.cancel()
                mouseEventCoordinator.cancel()
                fileWatchManager.cancelAll()
                if let currentGhost {
                    _ = await pluginRuntime.broadcast(
                        method: "NOTIFY",
                        event: "OnGhostExit",
                        sender: currentGhost.name,
                        references: pluginGhostReferences(for: currentGhost)
                    )
                }
                httpRequests.cancel(reportFailure: false)
                clearMainSession()
                scriptPlayer.keyboardGamepad.reset()
                configureContextMenu()
                _ = try? await activeSession.handle(event: SHIORIEventFactory.destroy(isReload: isReload))
                await activeSession.shutdown()
                try? await Task.sleep(for: .seconds(1))
                return finalScript
            }

            randomTalkRunner.cancel()
            secondChangeRunner.cancel()
            pluginSecondChangeRunner.cancel()
            mouseEventCoordinator.cancel()
            fileWatchManager.cancelAll()
            if let currentGhost {
                _ = await pluginRuntime.broadcast(
                    method: "NOTIFY",
                    event: "OnGhostExit",
                    sender: currentGhost.name,
                    references: pluginGhostReferences(for: currentGhost)
                )
            }
            httpRequests.cancel(reportFailure: false)
            clearMainSession()
            scriptPlayer.keyboardGamepad.reset()
            configureContextMenu()
            _ = try? await activeSession.handle(event: SHIORIEventFactory.destroy(isReload: isReload))
            guard let closeScript = try await activeSession.stop(reason: reason) else { return "" }
            if let balloon {
                await scriptPlayer.playAndWait(
                    closeScript,
                    balloon: balloon,
                    context: .init()
                )
            }
            guard !Task.isCancelled else { return closeScript.rawValue }
            try? await Task.sleep(for: .seconds(1))
            return closeScript.rawValue
        } catch {
            AppLogStore.shared.warning(
                "ゴースト終了時のイベント処理エラー: \(error.localizedDescription)",
                category: "Ghost",
                details: String(describing: error),
                ghostName: currentGhost?.name
            )
            if !isTransitioningGhost {
                showError(error.localizedDescription)
            }
            return ""
        }
    }

    private func activate(
        _ ghost: InstalledGhost,
        startup: GhostStartup = .boot,
        reloadPresentation: SurfaceWindowController.ReloadPresentation? = nil,
        isReload: Bool = false
    ) async -> Result<Void, any Error> {
        AppLogStore.shared.info("「\(ghost.name)」の起動を開始しました", category: "Ghost", ghostName: ghost.name)
        scriptPlayer.cancel()
        surfaceWindowController.resetContent()
        surfaceWindowController.setStartupPresentationHidden(true)
        speechHistoryPresenter?.discard()
        speechHistoryPresenter = nil
        speechHistoryWindowController.close()
        httpRequests.cancel(reportFailure: false)
        clearMainSession()
        balloon = nil
        currentGhost = ghost
        configureMenuBarIcon(for: ghost)
        siteMenuResources[ghost.id] = GhostSiteMenuResources()
        mainPresentationSession.setTitle(ghost.name)
        mainPresentationSession.setIdentifier(ghost.id.path)
        networkSettings.activateGhost(
            directoryName: ghost.rootDirectory.lastPathComponent,
            displayName: ghost.name
        )
        configureDisplay()
        surfaceWindowController.setPositionContentID(ghost.id)
        balloonWindowController.setPositionContentID(ghost.id)
        selectionStore.rememberGhost(ghost.rootDirectory)

        var awaitsPresentation = false
        defer {
            if !awaitsPresentation {
                surfaceWindowController.setStartupPresentationHidden(false)
                surfaceWindowController.setPresentationHidden(isHiddenForFullScreenApp)
            }
        }
        do {
            guard let shellChoice = selectionStore.resolveShell(for: ghost) else {
                throw AppError.missingResource("shell")
            }
            scriptPlayer.configureShellMenu(ghost.shells, selected: shellChoice.id)
            selectedShell = shellChoice
            try show(shell: shellChoice, restoring: reloadPresentation)
            surfaceWindowController.onScriptMoveFrame = { finalFrame in
                dispatchWindowLayoutEvents(duringMove: true, finalFrame: finalFrame)
            }
            surfaceWindowController.onMouseClick = { scope, region in
                lastClickedRegion = "scope \(scope): \(region ?? "範囲外")"
            }
            surfaceWindowController.onMouseEvent = { event in
                if event.kind == .down {
                    AppLogStore.shared.debug("Surface mouse down: scope=\(event.scope), region=\(event.region ?? "(none)"), x=\(event.x), y=\(event.y), timecritical=\(scriptPlayer.isTimeCritical)",
                                             category: "Input", ghostName: currentGhost?.name)
                }
                guard !scriptPlayer.isTimeCritical else { return }
                if case .click = event.kind {
                    lastClickedRegion = "scope \(event.scope): \(event.region ?? "範囲外")"
                }
                dispatchMouseEvent(event)
            }
            surfaceWindowController.onMouseGesture = { event in
                guard !scriptPlayer.isTimeCritical else { return }
                sendEvent(.shiori(id: "OnMouseGesture", references: event.references))
            }
            surfaceWindowController.onSurfaceChange = { scope, previous, current in
                sendEvent(surfaceWindowController.surfaceChangeEvent(scope: scope, surfaceID: current))
                notifyOtherGhostsSurfaceChange(
                    ghost: ghost,
                    controller: surfaceWindowController,
                    scope: scope,
                    previous: previous,
                    current: current,
                    excluding: ghost.id
                )
            }
            surfaceWindowController.onDisplayHandover = { event in
                sendEvent(.shiori(id: "OnDisplayHandover", references: event.references))
            }
            surfaceWindowController.onNarDrop = { _, urls in
                installNars(from: urls)
            }
            surfaceWindowController.onFileDropping = { scope, urls in
                guard let event = FileDropEventRouter.dropping(scope: scope, urls: urls) else { return }
                sendEvent(event)
            }
            surfaceWindowController.onFileDrop = { scope, urls in
                sendFileDropEvents(scope: scope, urls: urls)
            }
            surfaceWindowController.onURLDropping = { scope, url in
                sendEvent(.shiori(id: "OnURLDragDropping", references: [
                    0: url.absoluteString, 1: String(scope)
                ]))
            }
            surfaceWindowController.onURLDrop = { scope, url in
                handleURLDrop(scope: scope, url: url)
            }
            surfaceWindowController.onTextDrop = { scope, value in
                sendEvent(SHIORIEventFactory.textDrop(value, scope: scope))
            }

            installedBalloons = try balloonLoader.loadInstalled(from: ContentRoot.balloonReadDirectories)
            let loadedBalloon = selectionStore.resolveBalloon(
                for: ghost,
                from: installedBalloons,
                defaultDirectoryName: networkSettings.defaultBalloonDirectoryName
            )
            guard let loadedBalloon else {
                throw AppError.missingResource("balloon")
            }
            balloon = loadedBalloon
            configureContextMenu()
            scriptPlayer.onError = { error in
                AppLogStore.shared.error(
                    "スクリプト実行エラー: \(error.localizedDescription)",
                    category: "Script",
                    details: String(describing: error),
                    ghostName: ghost.name
                )
                showError(error.localizedDescription)
            }
            scriptPlayer.onDialogueContent = {
                surfaceWindowController.setPresentationHidden(false)
                applyWindowLevel(isTalking: true)
            }
            scriptPlayer.onPlaybackFinished = {
                surfaceWindowController.setPresentationHidden(false)
                applyWindowLevel(isTalking: false)
            }
            scriptPlayer.onSurfaceRestore = {
                sendEvent(.shiori(
                    id: "OnSurfaceRestore",
                    references: currentSurfaceReferences(for: surfaceWindowController)
                ))
            }
            scriptPlayer.onBalloonClose = { script in
                sendEvent(.shiori(id: "OnBalloonClose", references: [0: script]))
            }
            scriptPlayer.onBalloonTimeout = { script in
                sendEvent(.shiori(id: "OnBalloonTimeout", references: [0: script, 1: "0"]))
            }
            scriptPlayer.onBalloonBreak = { script, scope, position in
                sendEvent(.shiori(id: "OnBalloonBreak", references: [
                    0: script, 1: String(scope), 2: String(position)
                ]))
            }
            scriptPlayer.onVanishButtonHold = { script, scope, position in
                sendEvent(.shiori(id: "OnVanishButtonHold", references: [
                    0: script, 1: String(scope), 2: String(position)
                ]))
            }
            scriptPlayer.onChoice = { id, arguments in
                if !performBuiltInChoice(id: id) {
                    sendEvent(.choice(id: id, arguments: arguments))
                }
            }
            scriptPlayer.onChoiceSelection = { label, id, arguments in
                sendChoiceSelection(label: label, id: id, arguments: arguments)
            }
            scriptPlayer.onChoiceSelectEx = nil
            scriptPlayer.onAnchorSelectEx = { label, id, arguments in
                sendAnchorSelection(label: label, id: id, arguments: arguments)
            }
            scriptPlayer.onAnchorSelect = nil
            scriptPlayer.onChoiceEnter = { label, id, arguments in
                sendEvent(.shiori(id: "OnChoiceEnter", references: linkEventReferences(label, id, arguments)))
            }
            scriptPlayer.onChoiceHover = { label, id, arguments in
                sendEvent(.shiori(id: "OnChoiceHover", references: linkEventReferences(label, id, arguments)))
            }
            scriptPlayer.onAnchorEnter = { label, id, arguments in
                sendEvent(.shiori(id: "OnAnchorEnter", references: linkEventReferences(label, id, arguments)))
            }
            scriptPlayer.onAnchorHover = { label, id, arguments in
                sendEvent(.shiori(id: "OnAnchorHover", references: linkEventReferences(label, id, arguments)))
            }
            scriptPlayer.onSoundSpectrum = { references in
                guard !isTransitioningGhost, let session, let balloon else { return }
                do {
                    guard let response = try await session.response(for: .shiori(id: "OnSoundSpectrum", references: references)) else { return }
                    guard !Task.isCancelled else { return }
                    if let script = response.script {
                        scriptPlayer.enqueuePeriodic(script, balloon: balloon, eventID: "OnSoundSpectrum")
                    }
                    forwardCommunication(from: currentGhost, response: response)
                } catch {
                    AppLogStore.shared.error("OnSoundSpectrumエラー: \(error.localizedDescription)", category: "SHIORI", ghostName: currentGhost?.name)
                }
            }
            scriptPlayer.onSoundStop = { file, reason in
                sendEvent(.shiori(id: "OnSoundStop", references: [0: file, 1: reason]))
            }
            scriptPlayer.onSoundLoop = { file in
                sendEvent(.shiori(id: "OnSoundLoop", references: [0: file]))
            }
            scriptPlayer.onSoundError = { file, error in
                let nsError = error as NSError
                sendEvent(.shiori(id: "OnSoundError", references: [
                    0: "play", 1: String(nsError.code), 2: file, 3: error.localizedDescription
                ]))
            }
            scriptPlayer.onChoiceTimeout = { script in
                sendEvent(.shiori(id: "OnChoiceTimeout", references: [0: script]))
            }
            scriptPlayer.onOpen = { target in
                if target.lowercased() == "rateofusegraph" {
                    usageWindowController.show(ghosts: model.ghosts); return
                }
                if target.caseInsensitiveCompare("calendar") == .orderedSame {
                    calendarWindowController.showCalendar()
                    return
                }
                if target.caseInsensitiveCompare("messenger") == .orderedSame {
                    ipMessengerWindowController.showMessenger()
                    return
                }
                if target.caseInsensitiveCompare("backlogviewer") == .orderedSame {
                    showSpeechHistory()
                    return
                }
                let masterDirectory = ghost.rootDirectory.appending(
                    path: "ghost/master",
                    directoryHint: .isDirectory
                )
                guard let url = SakuraScriptOpenTargetResolver.resolve(
                    target,
                    relativeTo: masterDirectory
                ) else { return }
                NSWorkspace.shared.open(url)
            }
            scriptPlayer.configure(resourceBaseDirectory: ghost.rootDirectory.appending(
                path: "ghost/master",
                directoryHint: .isDirectory
            ))
            let mainName = ghost.characterName(for: 0, shell: selectedShell) ?? ghost.name
            let historyContext = SpeechHistoryContext(
                ghostIdentifier: ghost.id.path,
                ghostName: ghost.name,
                speakerNames: Dictionary(uniqueKeysWithValues: ghost.characters.compactMap { character in
                    character.name.map { (character.scope, $0) }
                })
            )
            scriptPlayer.configureSpeechHistory(
                store: speechHistoryStore,
                context: historyContext
            )
            speechHistoryPresenter = SpeechHistoryPresenter(
                store: speechHistoryStore,
                context: historyContext,
                presentationSession: mainPresentationSession,
                textScale: CGFloat(networkSettings.balloonTextScalePercent) / 100
            )
            scriptPlayer.configure(environmentVariables: [
                "selfname": mainName,
                "selfname2": ghost.secondaryCharacterName(shell: selectedShell) ?? ghost.name,
                "keroname": ghost.characterName(for: 1, shell: selectedShell) ?? "",
                "lastghostname": lastGhostName,
                "lastobjectname": lastObjectName
            ])
            scriptPlayer.onContentAction = { action in
                handleContentAction(action)
            }
            scriptPlayer.onComponentLifecycle = { component, loads in
                await setScriptComponent(component, loads: loads)
            }
            scriptPlayer.onShioriDebugMode = { enabled in
                setShioriDebugMode(enabled)
            }
            scriptPlayer.onTrayBalloon = { command in
                showMenuBarBalloon(command, session: session, player: scriptPlayer, balloon: balloon)
            }
            scriptPlayer.onTranslate = { script, context in
                guard context.eventID != "OnTranslate" else { return nil }
                let startedAt = ProcessInfo.processInfo.systemUptime
                let translated = try? await session?.handle(event: .shiori(
                    id: "OnTranslate",
                    references: context.translateReferences(script: script)
                ))
                if context.eventID == "OnMouseDoubleClick" {
                    let elapsed = Int((ProcessInfo.processInfo.systemUptime - startedAt) * 1000)
                    AppLogStore.shared.debug("ダブルクリックのOnTranslate \(elapsed) ms",
                                             category: "SHIORI", ghostName: ghost.name)
                }
                guard let translated, !translated.rawValue.isEmpty else { return nil }
                return translated
            }
            scriptPlayer.onOtherGhostTalkModeChange = { mode in
                otherGhostTalkModes[ghost.id] = mode
            }
            scriptPlayer.onOtherSurfaceChangeNotificationsChange = { enabled in
                if enabled {
                    otherSurfaceChangeObservers.insert(ghost.id)
                } else {
                    otherSurfaceChangeObservers.remove(ghost.id)
                }
            }
            scriptPlayer.onTalkPlayback = { phase, script, context in
                notifyOtherGhostsTalk(
                    ghost: ghost,
                    phase: phase,
                    script: script,
                    context: context,
                    excluding: ghost.id
                )
            }
            scriptPlayer.onOtherEvent = { target, id, arguments, reflectsResponse in
                await handleOtherEvent(
                    target: target,
                    id: id,
                    arguments: arguments,
                    reflectsResponse: reflectsResponse,
                    excluding: ghost.id
                )
            }
            scriptPlayer.onEmptyRecycleBin = {
                let references = await emptyRecycleBin(
                    excluding: ghost.id,
                    characterName: mainName
                )
                return try? await session?.handle(event: .shiori(
                    id: "OnRecycleBinEmpty",
                    references: references
                ))
            }
            scriptPlayer.onCheckMail = { account in
                guard let session else { return nil }
                return await checkMail(account: account, session: session)
            }
            scriptPlayer.onSelectRectangle = { scope, enabled in
                guard let event = await selectRectangleEvent(
                    scope: scope,
                    enabled: enabled,
                    originID: ghost.id
                ) else { return nil }
                return try? await session?.handle(event: event)
            }
            scriptPlayer.onOtherGhostTalk = { target, script in
                handleOtherGhostTalk(target: target, script: script, excluding: ghost.id)
            }
            scriptPlayer.onOtherSurfaceChange = { target, scope, surfaceID in
                handleOtherSurfaceChange(target: target, scope: scope, surfaceID: surfaceID, excluding: ghost.id)
            }
            scriptPlayer.onEmbeddedNotification = { id, arguments in
                _ = try? await session?.handle(event: .notification(id: id, references:
                    Dictionary(uniqueKeysWithValues: arguments.enumerated().map { ($0.offset, $0.element) })))
            }
            scriptPlayer.onAsynchronousMoveComplete = { id, arguments in
                sendEvent(.shiori(id: id, references: Dictionary(
                    uniqueKeysWithValues: arguments.enumerated().map { ($0.offset, $0.element) }
                )))
            }
            scriptPlayer.onEmbeddedEvent = { id, arguments in
                guard let embeddedSession = session else { return nil }
                return try? await embeddedSession.handle(event: .shiori(
                    id: id,
                    references: Dictionary(uniqueKeysWithValues: arguments.enumerated().map {
                        ($0.offset, $0.element)
                    })
                ))
            }
            scriptPlayer.additionalImageDirectories = ContentRoot.balloonReadDirectories
            scriptPlayer.onPluginSelection = { origin, link, label in
                await resolvePluginSelection(origin: origin, link: link, label: label)
            }
            scriptPlayer.onPluginEvent = { target, id, arguments, reflectsResponse in
                await invokePlugin(
                    target: target,
                    event: id,
                    arguments: arguments,
                    reflectsResponse: reflectsResponse
                )
            }
            scriptPlayer.onPropertyValue = { property in
                if let value = await activeGhostExtensionProperty(property) {
                    return value
                }
                await registerCurrentGhostProperties()
                return try? await propertySystem.value(for: property)
            }
            scriptPlayer.onGetProperties = { eventID, properties in
                guard let activeSession = session else { return nil }
                await registerCurrentGhostProperties()
                let storedValues = await propertySystem.values(for: properties)
                let values = properties.enumerated().map { index, property in
                    scriptPlayer.runtimePropertyValue(for: property) ?? storedValues[index]
                }
                return try? await activeSession.handle(event: .shiori(
                    id: eventID,
                    references: Dictionary(uniqueKeysWithValues: values.enumerated().map { ($0.offset, $0.element) })
                ))
            }
            scriptPlayer.onSetProperty = { property, value in
                if await setActiveGhostExtensionProperty(property, value: value) {
                    return
                }
                try? await propertySystem.setValue(value, for: property)
            }
            scriptPlayer.onSystemDialog = { command in
                guard let activeSession = session else { return nil }
                let result = systemDialogController.show(command)
                let eventID = command.id.hasPrefix("On")
                    ? command.id
                    : (result.value == nil ? "OnSystemDialogCancel" : "OnSystemDialog")
                var references = [0: command.kind.rawValue, 1: command.id]
                if let value = result.value {
                    references[2] = value
                }
                return try? await activeSession.handle(event: .shiori(
                    id: eventID, references: references
                ))
            }
            scriptPlayer.onCloseSystemDialog = { id in
                systemDialogController.close(id: id)
            }
            scriptPlayer.onPluginInputBox = { origin, command, scope in
                await showPluginInput(origin: origin, command: command, scope: scope, callerGhostID: currentGhost?.id)
            }
            scriptPlayer.onInputBox = { command in
                defer {
                    if command.id.caseInsensitiveCompare("OnEyesightgameInput") == .orderedSame {
                        firstEyesightWindowController.close()
                    }
                }
                guard let activeSession = session else { return nil }
                let autocomplete = try? await activeSession.handle(event: .shiori(
                    id: "inputbox.autocomplete",
                    references: [0: command.inputTypeName, 1: command.id]
                ))
                let autocompleteValues = TextInputWindowController.autocompleteValues(
                    from: autocomplete?.rawValue
                )
                let appearance = textInputAppearance(style: .input, balloonID: command.balloonID)
                if command.keepsOpenAfterSubmit {
                    textInputWindowController.showPersistentInput(
                        id: command.id,
                        title: String(localized: "文字を入力"),
                        initialValue: command.initialValue,
                        maximumLength: command.maximumLength,
                        autocompleteValues: autocompleteValues,
                        appearance: appearance,
                        timeoutMilliseconds: command.timeoutMilliseconds,
                        clearsValueAfterSubmit: !command.keepsValueAfterSubmit,
                        placeholder: command.placeholder,

                        onSubmit: { value in
                            Task {
                                if let response = try? await activeSession.handle(event: SHIORIEventFactory.userInput(
                                    id: command.id,
                                    value: value,
                                    supplementalValue: command.supplementalValue,
                                    additionalReferences: command.references
                                )), !response.rawValue.isEmpty, let balloon {
                                    scriptPlayer.play(response, balloon: balloon)
                                }
                            }
                        },
                        onCancel: { timedOut in
                            Task {
                                let response = try? await activeSession.handle(event: SHIORIEventFactory.userInputCancel(
                                    id: command.id,
                                    timedOut: timedOut
                                ))
                                if let response, !response.rawValue.isEmpty {
                                    if let balloon {
                                        scriptPlayer.play(response, balloon: balloon)
                                    }
                                } else if timedOut,
                                          let fallback = try? await activeSession.handle(event: SHIORIEventFactory.userInput(
                                              id: command.id,
                                              value: "timeout",
                                              supplementalValue: command.supplementalValue,
                                              additionalReferences: command.references
                                          )), !fallback.rawValue.isEmpty
                                {
                                    if let balloon {
                                        scriptPlayer.play(fallback, balloon: balloon)
                                    }
                                }
                            }
                        }
                    )
                    return nil
                }
                let result = await textInputWindowController.showInput(
                    id: command.id,
                    title: String(localized: "文字を入力"),
                    initialValue: command.initialValue,
                    inputKind: .init(command.kind),
                    maximumLength: command.maximumLength,
                    autocompleteValues: autocompleteValues,
                    placeholder: command.placeholder,
                    appearance: appearance,
                    timeoutMilliseconds: command.timeoutMilliseconds
                )
                guard case let .submitted(value) = result else {
                    let timedOut = result == .cancelled(timedOut: true)
                    let response = try? await activeSession.handle(event: SHIORIEventFactory.userInputCancel(
                        id: command.id,
                        timedOut: timedOut
                    ))
                    if timedOut, response?.rawValue.isEmpty != false {
                        return try? await activeSession.handle(event: SHIORIEventFactory.userInput(
                            id: command.id,
                            value: "timeout",
                            supplementalValue: command.supplementalValue,
                            additionalReferences: command.references
                        ))
                    }
                    return response
                }
                return try? await activeSession.handle(event: SHIORIEventFactory.userInput(
                    id: command.id,
                    value: value,
                    supplementalValue: command.supplementalValue,
                    additionalReferences: command.references
                ))
            }
            scriptPlayer.onTextAreaBox = { command, scope in
                guard let activeSession = session else { return nil }
                return await textAreaWindowController.showTextArea(
                    command: command,
                    appearance: balloon.map { .textArea(balloon: $0, balloonID: command.balloonID, scope: scope, surfaceID: balloonWindowController.displayedSurfaceID(for: scope)) },
                    sendEvent: { event in
                        guard !isTransitioningGhost else { return nil }
                        return try? await activeSession.handle(event: event)
                    },
                    playResponse: { response in
                        if !response.rawValue.isEmpty, let balloon {
                            scriptPlayer.play(response, balloon: balloon)
                        }
                    }
                )
            }
            scriptPlayer.onCloseTextAreaBox = { id in
                textAreaWindowController.close(id: id)
            }
            scriptPlayer.onCloseInputBox = { id in
                textInputWindowController.close(id: id)
            }
            scriptPlayer.onCommunicateBox = { initialValue in
                guard let activeSession = session else { return nil }
                let autocomplete = try? await activeSession.handle(event: .shiori(
                    id: "inputbox.autocomplete",
                    references: [0: "communicatebox"]
                ))
                guard let value = await textInputWindowController.showPrompt(
                    title: String(localized: "文字を入力"),
                    initialValue: initialValue,
                    autocompleteValues: TextInputWindowController.autocompleteValues(
                        from: autocomplete?.rawValue
                    ),
                    actionTitle: String(localized: "OK"),
                    appearance: textInputAppearance(style: .communicate)
                ) else {
                    return try? await activeSession.handle(event: SHIORIEventFactory.communicateInputCancel)
                }
                return try? await activeSession.handle(event: .shiori(
                    id: "OnCommunicate",
                    references: [0: "user", 1: value]
                ))
            }
            scriptPlayer.onTeachBox = { initialValue in
                guard let activeSession = session else { return nil }
                return await textInputWindowController.showTeachBox(
                    initialValue: initialValue,
                    appearance: textInputAppearance(style: .teach),
                    isActive: { session === activeSession }
                ) { event in
                    try await activeSession.response(for: event)
                }
            }
            scriptPlayer.onHTTP = { request in
                guard let owner = session else { return nil }
                let task = httpRequests.start(url: request.url) { lease -> SakuraScript? in
                    guard session === owner, lease.isActive, !Task.isCancelled else { return nil }
                    let response = await handleHTTP(request, lease: lease)
                    guard session === owner, lease.isActive, !Task.isCancelled else { return nil }
                    if !request.waitsForCompletion, let response, let balloon, !response.rawValue.isEmpty {
                        scriptPlayer.play(response, balloon: balloon)
                    }
                    return response
                }
                if request.waitsForCompletion {
                    return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
                }
                return nil
            }
            scriptPlayer.onCancelHTTP = { url in
                cancelHTTP(url: url)
            }
            scriptPlayer.onSchedule = { command in
                guard let activeSession = session else { return nil }
                return try? await activeSession.handle(event: calendarWindowController.execute(command))
            }
            scriptPlayer.onFileWatch = { command in
                guard let activeSession = session, let currentGhost else { return nil }
                let master = currentGhost.rootDirectory.appending(path: "ghost/master", directoryHint: .isDirectory)
                guard let event = fileWatchManager.handle(command, masterDirectory: master, notify: { event in
                    sendEvent(event)
                }) else { return nil }
                return try? await activeSession.handle(event: event)
            }
            scriptPlayer.onNetworkDiagnostic = { command in
                await handleNetworkDiagnostic(command)
            }
            scriptPlayer.onWebSocket = { command in
                await handleWebSocket(command)
            }
            scriptPlayer.onArchive = { command in
                await handleArchive(command)
            }
            scriptPlayer.onWeatherGet = { eventID in
                weatherTask?.cancel()
                weatherTask = Task {
                    await fetchWeatherAndPlay(eventID: eventID)
                }
                return nil
            }
            scriptPlayer.onSNTPStart = {
                guard let activeSession = session else { return nil }
                if sntpCoordinator == nil {
                    sntpCoordinator = SNTPEventCoordinator { id, references in
                        try? await activeSession.handle(event: .shiori(id: id, references: references))
                    }
                }
                return await sntpCoordinator?.start()
            }
            scriptPlayer.onSNTPCorrect = {
                await sntpCoordinator?.correct()
            }

            let translators = initialMakotoTranslators(for: ghost)
            let gamepad = KeyboardGamepad()
            scriptPlayer.keyboardGamepad = gamepad
            gamepad.onEvents = { events in sendEvents(events) }
            let ghostSession = try GhostSession(
                personalityEngine: personalityEngine(for: ghost),
                scriptTranslators: translators,
                variableStore: GhostVariableStore(fileURL: ContentRoot.variableStoreURL(for: ghost)),
                logStore: .shared,
                ghostName: ghost.name,
                requestStatus: { [player = scriptPlayer] in await player.executionStatus },
                onNotificationScript: { [weak gamepad] script in await gamepad?.executeNotificationScript(script) }
            )
            session = ghostSession
            refreshFMO()
            configureContextMenu()
            _ = try? await ghostSession.start(event: SHIORIEventFactory.initialize(isReload: isReload))
            GhostUsageHistory.store.begin(GhostUsageHistory.identity(ghost))
            siteMenuResources[ghost.id] = await loadSiteMenuResources(from: ghostSession)
            await refreshMenuAppearanceResources(ghostID: ghost.id, session: ghostSession)
            configureContextMenu()
            let shellDefinition = try shellLoader.load(from: shellChoice.directory)
                .applyingPresentationDefaults(from: ghost)
            for event in startupInformationEvents(
                ghost: ghost,
                shell: shellChoice,
                balloon: loadedBalloon,
                shellDefinition: shellDefinition,
                installedGhosts: model.ghosts,
                installedBalloons: installedBalloons,
                installedHeadlines: installedHeadlines,
                installedPlugins: installedPlugins,
                windowMode: networkSettings.windowMode,
                speechSynthesisEnabled: networkSettings.speechSynthesisEnabled,
                speechRecognitionEnabled: networkSettings.speechRecognitionEnabled,
                configuredBiffNames: networkSettings.mailHost.isEmpty ? [] : [networkSettings.mailAccountName],
                surfaceWindowNumbers: surfaceWindowController.windowNumbers,
                balloonWindowNumbers: balloonWindowController.windowNumbers,
                date: DeveloperVirtualClock.date(realDate: Date(), offset: developerVirtualTimeOffset),
                otherGhosts: calledGhosts.values.map { runtime in
                    [
                        runtime.ghost.characters.first(where: { $0.scope == 0 })?.name ?? runtime.ghost.name,
                        String(runtime.surfaceController.surfaceID(for: 0) ?? -1),
                        String(runtime.surfaceController.surfaceID(for: 1) ?? -1)
                    ].joined(separator: "\u{1}")
                }
            ) {
                _ = try? await ghostSession.handle(event: .notification(
                    id: event.id,
                    references: event.references
                ))
            }
            for event in presentationGeometry.displayChangeEvents(isInitial: true) {
                _ = try? await ghostSession.handle(event: event)
            }
            await scriptPlayer.notifyInitialDressupInfo()
            for event in surfaceWindowController.displayHandoverInitializationEvents() {
                _ = try? await ghostSession.handle(event: .notification(
                    id: "OnDisplayHandover",
                    references: event.references
                ))
            }
            if let event = desktopWallpaperSampler.sample()?.initialEvent() {
                _ = try? await ghostSession.handle(event: desktopWallpaperGhostEvent(event))
            }
            if let event = await MacOSOSUpdateHistorySampler().event() {
                _ = try? await ghostSession.handle(event: event)
            }
            for (plugin, response) in await pluginRuntime.broadcast(
                event: "OnGhostBoot",
                sender: ghost.name,
                references: pluginGhostReferences(for: ghost)
            ) {
                if let script = await resolvePluginResponse(response, pluginID: plugin.id), let balloon {
                    await scriptPlayer.playAndWait(script.script, balloon: balloon, context: script.context)
                }
            }
            let bootEvent = SHIORIEventFactory.boot(shellName: shellChoice.name)
            let startupScript: SakuraScript?
            if let updated = basewareUpdateObserver.consumePendingUpdatedEvent() {
                startupScript = try await ghostSession.handle(
                    event: .shiori(id: "OnBasewareUpdated", references: [
                        0: updated.version, 1: updated.detailedVersion
                    ]),
                    fallingBackTo: bootEvent
                )
            } else if case let .vanished(previous, vanishScript) = startup {
                startupScript = try await ghostSession.handle(
                    event: SHIORIEventFactory.vanished(
                        characterName: previous.characters.first(where: { $0.scope == 0 })?.name ?? previous.name,
                        vanishScript: vanishScript,
                        ghostName: previous.name,
                        shellName: shellChoice.name
                    ),
                    fallingBackTo: bootEvent
                )
            } else {
                let arrivedByGhostChange = if case .changed = startup {
                    true
                } else {
                    false
                }
                switch ghostStartupEventKind(
                    hasBooted: hasBooted(ghost),
                    arrivedByGhostChange: arrivedByGhostChange
                ) {
                case .firstBoot:
                    startupScript = try await ghostSession.handle(
                        event: SHIORIEventFactory.firstBoot(vanishCount: 0),
                        fallingBackTo: bootEvent
                    )
                case .boot:
                    startupScript = try await ghostSession.handle(event: bootEvent)
                case .ghostChanged:
                    guard case let .changed(previous, changeScript) = startup else {
                        startupScript = try await ghostSession.handle(event: bootEvent)
                        break
                    }
                    startupScript = try await ghostSession.handle(
                        event: SHIORIEventFactory.ghostChanged(
                            previousCharacterName: previous.characters.first(where: { $0.scope == 0 })?.name
                                ?? previous.name,
                            previousScript: changeScript,
                            previousGhostName: previous.name,
                            previousGhostPath: previous.rootDirectory.path,
                            shellName: shellChoice.name
                        ),
                        fallingBackTo: bootEvent
                    )
                }
            }
            markBooted(ghost)
            if let script = startupScript {
                awaitsPresentation = true
                scriptPlayer.play(script, balloon: loadedBalloon, onPresentationReady: { [weak ghostSession] in
                    guard let ghostSession, session === ghostSession else { return }
                    surfaceWindowController.setPresentationHidden(isHiddenForFullScreenApp)
                    surfaceWindowController.setStartupPresentationHidden(false)
                })
            }
            return .success(())
        } catch {
            httpRequests.cancel(reportFailure: false)
            clearMainSession()
            balloon = nil
            return .failure(error)
        }
    }

    private func configureMenuBarIcon(for ghost: InstalledGhost) {
        guard let filename = ghost.iconFilename else {
            menuBarBalloonController.setStatusIcon(nil, tooltip: ghost.name)
            return
        }
        let master = ghost.rootDirectory.appending(path: "ghost/master", directoryHint: .isDirectory)
            .resolvingSymlinksInPath().standardizedFileURL
        let normalized = filename.replacingOccurrences(of: "\\", with: "/")
        let candidate = master.appending(path: normalized, directoryHint: .notDirectory)
            .resolvingSymlinksInPath().standardizedFileURL
        guard candidate.path.hasPrefix(master.path + "/"),
              let image = NSImage(contentsOf: candidate)
        else {
            menuBarBalloonController.setStatusIcon(nil, tooltip: ghost.name)
            return
        }
        menuBarBalloonController.setStatusIcon(image, tooltip: ghost.name)
    }

    private func hasBooted(_ ghost: InstalledGhost) -> Bool {
        UserDefaults.standard.bool(forKey: bootMarkerKey(for: ghost))
    }

    private func markBooted(_ ghost: InstalledGhost) {
        UserDefaults.standard.set(true, forKey: bootMarkerKey(for: ghost))
    }

    private func bootMarkerKey(for ghost: InstalledGhost) -> String {
        "utatane.ghost.hasBooted." + Data(ghost.rootDirectory.standardizedFileURL.path.utf8).base64EncodedString()
    }

    private func clearMainSession() {
        session = nil
        if let currentGhost {
            shioriActive.remove(currentGhost.id)
        }
        refreshFMO()
    }

    private func fmoRecords() -> [SSTPFMORecord] {
        var targets: [(InstalledGhost, InstalledShell?, SakuraScriptPlayer)] = []
        if let currentGhost, session != nil {
            targets.append((currentGhost, selectedShell, scriptPlayer))
        }
        targets.append(contentsOf: calledGhosts.values.map { ($0.ghost, $0.shell, $0.player) })
        return targets.sorted { $0.0.rootDirectory.path < $1.0.rootDirectory.path }.map { ghost, shell, player in
            SSTPFMORecord(
                ghostDirectory: ghost.rootDirectory,
                basewareDirectory: ContentRoot.contentDirectory,
                name: ghost.characterName(for: 0, shell: shell) ?? ghost.name,
                partnerName: ghost.characterName(for: 1, shell: shell) ?? "",
                fullName: ghost.name,
                surfaces: Dictionary(uniqueKeysWithValues: [0, 1].compactMap { scope in
                    player.runtimePropertyValue(for: "currentghost.scope(\(scope)).surface.num")
                        .flatMap(Int.init).map { (scope, $0) }
                }), shioriRunning: shioriActive.contains(ghost.id)
            )
        }
    }

    @discardableResult
    private func refreshFMO() -> String {
        let records = fmoRecords()
        let text = SSTPFMORecord.serialize(records)
        FMOSnapshot.current = text
        applicationDelegate.fmoPublisher?.update(records)
        return text
    }

    private func personalityEngine(for ghost: InstalledGhost) throws -> any PersonalityEngine {
        let base: any PersonalityEngine
        do {
            base = try basePersonalityEngine(for: ghost)
            if base is ExternalSHIORIPersonalityEngine || base is POSIXShioriPersonalityEngine || base is ShiolinkPersonalityEngine {
                shioriActive.insert(ghost.id)
            } else {
                shioriActive.remove(ghost.id)
            }
            shioriInitializationResults[ghost.id] = (true, "\(Date().formatted()): OK — \(String(reflecting: type(of: base)))")
        } catch {
            shioriActive.remove(ghost.id)
            shioriInitializationResults[ghost.id] = (false, "\(Date().formatted()): FAILED — \(error.localizedDescription)")
            throw error
        }
        return base
    }

    private func initialMakotoTranslators(for ghost: InstalledGhost) -> [any SakuraScriptTranslator] {
        guard !makotoDisabledGhostIDs.contains(ghost.id) else { return [] }
        do {
            return try makotoTranslators(for: ghost)
        } catch {
            showError(error.localizedDescription)
            return []
        }
    }

    private func makotoTranslators(for ghost: InstalledGhost) throws -> [any SakuraScriptTranslator] {
        try MakotoTranslatorLoader().load(from: ghost.rootDirectory.appending(
            path: "ghost/master", directoryHint: .isDirectory
        ))
    }

    private func selectStartupGhost() {
        let arguments = CommandLine.arguments
        if let option = arguments.firstIndex(of: "--ghost-uuid") {
            if arguments.indices.contains(option + 1),
               let target = model.ghosts.first(where: { SSTPFMORecord.matches(identifier: arguments[option + 1], directory: $0.rootDirectory) })
            {
                selectedGhostID = target.id
                return
            }
            AppLogStore.shared.warning("--ghost-uuid に一致するゴーストが見つからないため、通常の起動設定を使います。", category: "Ghost")
        }
        switch networkSettings.startupBehavior {
        case .restore:
            let previous = selectionStore.previousGhost(in: model.ghosts.map(\.id))
            selectedGhostID = selectedGhostID ?? previous ?? model.ghosts.first?.id
        case .choose:
            if !model.ghosts.isEmpty {
                showGhostPicker(requiresSelection: true, startup: true)
            }
        case .random:
            selectedGhostID = ghostsAllowedForAutomaticSwitching(in: model.ghosts).randomElement()?.id
                ?? model.ghosts.first?.id
        }
    }

    private func reportInternalSaoriCompatibility(_ library: URL) {
        guard let required = ModuleCatalogInventory().internalSaoriUpdateRequired(libraryURL: library) else { return }
        AppLogStore.shared.warning(
            String(localized: "内蔵SAORIには \(required.label) 以降が必要。更新後にゴーストを再読み込みして。"),
            category: "Modules", details: required.moduleID
        )
    }

    private func basePersonalityEngine(for ghost: InstalledGhost) throws -> any PersonalityEngine {
        let ghostID = ghost.id
        let legacy = ExternalSHIORIPersonalityEngine.LegacyContext(version: ghost.shioriVersion, surfaces: {
            var result = [String: String]()
            for record in fmoRecords() where record.ghostDirectory != ghostID {
                if let first = record.surfaces[0], let second = record.surfaces[1] {
                    result[record.name] = "\(first),\(second)"
                    result[record.fullName] = result[record.name]
                }
            }
            return result
        }, receive: { result in
            let runtime = calledGhosts[ghostID]
            guard currentGhost?.id == ghostID || runtime != nil else { return }
            (runtime?.player ?? scriptPlayer).applyLegacyBalloonOffsets(result.offsets)
            let incoming = ExternalSHIORIPersonalityEngine.LegacyContext.conversation
            if let target = result.destination, !target.isEmpty, let age = result.age,
               age > (incoming?.age ?? -1),
               let sentence = result.value, !sentence.isEmpty
            {
                ExternalSHIORIPersonalityEngine.LegacyContext.$conversation.withValue(.init(age: age, external: incoming?.external ?? false)) {
                    deliverCommunication(from: ghost, target: target, sentence: sentence)
                }
            }
        })
        let propertyReader: NativeShioriPropertyReader = { property in
            if let runtime = calledGhosts[ghostID] {
                return await runtime.nativeShioriProperty(property)
            }
            guard currentGhost?.id == ghostID else { return nil }
            if let value = scriptPlayer.runtimePropertyValue(for: property) {
                return value
            }
            await registerCurrentGhostProperties()
            return try? await propertySystem.value(for: property)
        }
        let masterDirectory = ghost.rootDirectory.appending(
            path: "ghost/master",
            directoryHint: .isDirectory
        )
        let stateDirectory = ContentRoot.variableStoreURL(for: ghost).deletingLastPathComponent()
        let saoriRoot = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "Utatane/NativeSaori", directoryHint: .isDirectory)
        if let selection = try GhostShioriSelectionStore().selection(for: ghost.id) {
            let module = try selection.validatedModuleURL()
            reportInternalSaoriCompatibility(module)
            return try ExternalSHIORIPersonalityEngine(legacy: legacy, backend: .dynamicLibrary(
                NativeShioriSession(
                    directoryURL: masterDirectory, selectedModule: selection,
                    stateDirectoryURL: stateDirectory,
                    saoriCaller: nativeSaoriRegistry(for: masterDirectory), saoriRootURL: saoriRoot,
                    onInternalSaoriEvent: internalSaoriEventHandler(for: ghost.id),
                    internalSaoriMediaReader: MacOSMediaInfoReader()
                )
            ), propertyReader: propertyReader)
        }
        if winePreferredGhostIDs.contains(ghost.id.standardizedFileURL),
           let dll = ContentRoot.shioriModuleURL(for: ghost), dll.pathExtension.lowercased() == "dll",
           let configuration = ContentRoot.windowsDLLConfiguration(for: dll, charset: ghost.charset ?? "Shift_JIS", allowBundledHost: true)
        {
            return try ExternalSHIORIPersonalityEngine(legacy: legacy, backend: .windowsDLL(
                WindowsDLLModuleProcessSession(configuration: configuration)
            ))
        }
        // A creator's explicit platform choice must precede dictionary-based engine detection.
        if let filename = ghost.shioriMacOSFilename {
            if ShiolinkPersonalityEngine.supports(shioriFilename: filename) {
                return try ShiolinkPersonalityEngine(masterDirectoryURL: masterDirectory)
            }
            guard let moduleURL = ContentRoot.shioriModuleURL(for: ghost),
                  ["dylib", "so", "bundle"].contains(moduleURL.pathExtension.lowercased())
            else {
                throw AppError.unsupportedShiori(filename)
            }
            if let identifier = ShioriCatalog.descriptor(moduleFilename: filename)?.id.rawValue,
               let kind = POSIXShioriKind(rawValue: identifier)
            {
                return try POSIXShioriPersonalityEngine(masterDirectoryURL: masterDirectory, moduleURL: moduleURL, kind: kind)
            }
            reportInternalSaoriCompatibility(moduleURL)
            return try ExternalSHIORIPersonalityEngine(legacy: legacy, backend: .dynamicLibrary(
                NativeShioriSession(
                    directoryURL: masterDirectory, moduleURL: moduleURL,
                    stateDirectoryURL: stateDirectory,
                    saoriCaller: nativeSaoriRegistry(for: masterDirectory),
                    saoriRootURL: saoriRoot,
                    moduleResolver: .init(allowsFallback: networkSettings.allowsShioriFallback),
                    onInternalSaoriEvent: internalSaoriEventHandler(for: ghost.id),
                    internalSaoriMediaReader: MacOSMediaInfoReader()
                )
            ), propertyReader: propertyReader)
        }
        // Recheck the image on every load, including after a network update.
        if let module = ContentRoot.shioriModuleURL(for: ghost), let settings = emulatedDLLSettings {
            do {
                if let session = try settings.openApprovedShiori(module, masterDirectory: masterDirectory,
                                                                 charset: ghost.charset ?? "Shift_JIS", stateDirectory: stateDirectory)
                {
                    if session.recoveredSave {
                        showError(ghost.name + "\n" + String(localized: "保存データを読み込めなかったため、前回のバックアップを復元しました。"))
                    }
                    let reportFailure: @MainActor @Sendable (String) -> Void = { message in
                        let text = ghost.name + "\n" + String(localized: "保存に失敗しました。前回の記録を保持しています。空き容量と保存先を確認してください。") + "\n" + message
                        AppLogStore.shared.error(text, category: "SHIORI", ghostName: ghost.name)
                        showError(text)
                    }
                    return ExternalSHIORIPersonalityEngine(legacy: legacy, backend: .emulated(session), onSaveFailure: reportFailure) { issue in
                        let detail: String
                        switch issue {
                        case let .stopped(failure):
                            shioriInitializationResults[ghost.id] = (false, "\(Date().formatted()): Windows SHIORI — \(failure)")
                            detail = String(localized: "Windows版の栞が停止しました。前回の保存データは残っています。") + "\n" + Self.windowsDLLGuidance(failure) + "\n" + failure
                        case .deniedSaori:
                            detail = String(localized: "栞からSAORIまたは依存DLLを読み込めませんでした。DLLの許可、栞と同じビット数か、必要な機能が利用できるかを確認してください。")
                        }
                        AppLogStore.shared.error(detail, category: "SHIORI", ghostName: ghost.name)
                        alertController.showError(detail, title: ghost.name + " — SHIORI")
                    }
                }
            } catch {
                let alert = NSAlert()
                alert.messageText = ghost.name + " — " + String(localized: "Windows版の栞を起動できませんでした。")
                alert.informativeText = Self.windowsDLLGuidance(error.localizedDescription) + "\n\n" + error.localizedDescription
                let wine = ContentRoot.windowsDLLConfiguration(for: module, charset: ghost.charset ?? "Shift_JIS", allowBundledHost: true)
                alert.addButton(withTitle: String(localized: "起動しない"))
                if wine != nil {
                    alert.addButton(withTitle: String(localized: "Wineで起動"))
                }
                let saved = ContentRoot.windowsDLLApprovals
                let approval = saved.entries.first { $0.role == .shiori && $0.path == module.resolvingSymlinksInPath().path }
                if approval != nil {
                    alert.addButton(withTitle: String(localized: "許可を取り消す"))
                }
                let choice = alert.runModal()
                if choice == .alertSecondButtonReturn, let wine {
                    let session = try WindowsDLLModuleProcessSession(configuration: wine)
                    winePreferredGhostIDs.insert(ghost.id.standardizedFileURL)
                    return ExternalSHIORIPersonalityEngine(legacy: legacy, backend: .windowsDLL(session))
                }
                if choice.rawValue == NSApplication.ModalResponse.alertFirstButtonReturn.rawValue + (wine == nil ? 1 : 2), let approval {
                    var updated = ContentRoot.windowsDLLApprovals
                    updated.revoke(approval)
                    try UserDefaults.standard.set(updated.encoded(), forKey: WindowsDLLApprovals.preferenceKey)
                }
                throw error
            }
        }
        let detectedShiori = ShioriCatalog.identify(
            masterDirectory: masterDirectory,
            declaredModuleFilename: ghost.shioriFilename
        )
        let kind = ConventionalShioriKind(shioriFilename: ghost.shioriFilename)
            ?? detectedShiori.flatMap(ConventionalShioriKind.init(descriptor:))
        if let kind {
            let resolver = UtataneModuleResolver(allowsFallback: networkSettings.allowsShioriFallback)
            if let module = try resolver.moduleURL(for: kind, masterDirectoryURL: masterDirectory, declaredModuleFilename: ghost.shioriFilename) {
                reportInternalSaoriCompatibility(module)
                return try ExternalSHIORIPersonalityEngine(legacy: legacy, backend: .dynamicLibrary(
                    NativeShioriSession(
                        directoryURL: masterDirectory, moduleURL: module, selectedKind: kind,
                        stateDirectoryURL: stateDirectory,
                        saoriCaller: nativeSaoriRegistry(for: masterDirectory),
                        saoriRootURL: saoriRoot,
                        moduleResolver: resolver,
                        onInternalSaoriEvent: internalSaoriEventHandler(for: ghost.id),
                        internalSaoriMediaReader: MacOSMediaInfoReader()
                    )
                ), propertyReader: propertyReader)
            }
            throw AppError.unsupportedShiori(ghost.shioriFilename ?? kind.rawValue)
        }
        if AIGhostManifestLoader.supports(masterDirectoryURL: masterDirectory) {
            let baseURL = networkSettings.aiBaseURL.isEmpty
                ? nil : URL(string: networkSettings.aiBaseURL)
            let configuration = AIProviderConfiguration(
                kind: networkSettings.aiProvider,
                baseURL: baseURL,
                model: networkSettings.aiModel,
                apiKey: networkSettings.aiAPIKey
            )
            return try AIPersonalityEngine(
                manifest: AIGhostManifestLoader.load(masterDirectoryURL: masterDirectory),
                client: AIProviderClientFactory.make(configuration: configuration)
            )
        }
        if ShiolinkPersonalityEngine.supports(shioriFilename: ghost.shioriFilename) {
            return try ShiolinkPersonalityEngine(masterDirectoryURL: masterDirectory)
        }
        if RishuPersonalityEngine.supports(
            masterDirectoryURL: masterDirectory,
            shioriFilename: ghost.shioriFilename
        ) {
            return try RishuPersonalityEngine(masterDirectoryURL: masterDirectory)
        }
        if POSIXShioriPersonalityEngine.supports(masterDirectoryURL: masterDirectory) {
            return try POSIXShioriPersonalityEngine(masterDirectoryURL: masterDirectory,
                                                    resolver: .init(allowsFallback: networkSettings.allowsShioriFallback))
        }
        if NativeFirstPersonalityEngine.supports(masterDirectoryURL: masterDirectory) {
            return try NativeFirstPersonalityEngine(masterDirectoryURL: masterDirectory)
        }
        if MateriaFirstPersonalityEngine.supports(shioriFilename: ghost.shioriFilename),
           let configuration = ContentRoot.materiaFirstConfiguration(for: ghost)
        {
            return MateriaFirstPersonalityEngine(configuration: configuration)
        } else if MateriaFirstPersonalityEngine.supports(shioriFilename: ghost.shioriFilename) {
            throw AppError.windowsShioriUnavailable
        }
        if let moduleURL = ContentRoot.localNativeShioriModuleURL(for: ghost) ?? ContentRoot.shioriModuleURL(for: ghost) {
            switch moduleURL.pathExtension.lowercased() {
            case "dylib", "so", "bundle":
                reportInternalSaoriCompatibility(moduleURL)
                return try ExternalSHIORIPersonalityEngine(legacy: legacy, backend: .dynamicLibrary(
                    NativeShioriSession(
                        directoryURL: masterDirectory, moduleURL: moduleURL,
                        stateDirectoryURL: stateDirectory,
                        saoriCaller: nativeSaoriRegistry(for: masterDirectory),
                        saoriRootURL: saoriRoot,
                        moduleResolver: .init(allowsFallback: networkSettings.allowsShioriFallback),
                        onInternalSaoriEvent: internalSaoriEventHandler(for: ghost.id),
                        internalSaoriMediaReader: MacOSMediaInfoReader()
                    )
                ), propertyReader: propertyReader)
            case "dll":
                guard let configuration = ContentRoot.windowsDLLConfiguration(
                    for: moduleURL,
                    charset: ghost.charset ?? "Shift_JIS"
                ) else {
                    throw AppError.windowsShioriUnavailable
                }
                return try ExternalSHIORIPersonalityEngine(legacy: legacy, backend: .windowsDLL(
                    WindowsDLLModuleProcessSession(configuration: configuration)
                ))
            default:
                break
            }
        }

        guard let dialogueURL = ContentRoot.dialogueURL(for: ghost) else {
            throw AppError.unsupportedShiori(ghost.shioriFilename)
        }
        let catalog = try DialogueCatalogLoader().load(from: dialogueURL)
        return DialoguePersonalityEngine(catalog: catalog)
    }

    private func internalSaoriEventHandler(for ghostID: URL) -> @Sendable (InternalSaoriEvent) -> Void {
        { event in
            Task { @MainActor in
                guard event.isCurrent else { return }
                if currentGhost?.id != ghostID {
                    await calledGhosts[ghostID]?.handleInternalSaoriEvent(event)
                    return
                }
                guard !isTransitioningGhost, let session, let balloon else { return }
                let request = GhostEvent.shiori(id: event.id, references: event.references)
                do {
                    let response = try await session.response(for: request)
                    guard event.isCurrent, currentGhost?.id == ghostID else { return }
                    if let script = response?.script, !script.rawValue.isEmpty {
                        scriptPlayer.play(script, balloon: balloon, context: request.playbackContext)
                    }
                    if let response {
                        forwardCommunication(from: currentGhost, response: response)
                    }
                } catch {
                    AppLogStore.shared.error("内蔵SAORIの完了イベント処理に失敗: \(error.localizedDescription)", category: "SAORI")
                }
            }
        }
    }

    private func pluginSaoriEventHandler(for pluginID: String) -> @Sendable (InternalSaoriEvent) -> Void {
        { event in
            Task { @MainActor in
                guard event.isCurrent else { return }
                do {
                    guard let response = try await pluginRuntime.request(pluginIDOrName: pluginID, event: event.id, references: event.references),
                          event.isCurrent else { return }
                    if let script = await resolvePluginResponse(response, pluginID: pluginID), event.isCurrent, let balloon {
                        scriptPlayer.play(script, balloon: balloon)
                    }
                } catch {
                    AppLogStore.shared.error("プラグインのSAORI完了イベント処理に失敗: \(error.localizedDescription)", category: "SAORI")
                }
            }
        }
    }

    private var emulatedDLLSettings: WindowsEmulatedDLLSettings? {
        ContentRoot.windowsDLLSettings
    }

    private func nativeSaoriRegistry(for masterDirectory: URL, onEvent: (@Sendable (InternalSaoriEvent) -> Void)? = nil) -> NativeSaoriRegistry {
        let callback = onEvent ?? internalSaoriEventHandler(for: masterDirectory.deletingLastPathComponent().deletingLastPathComponent())
        let emulatedSaori = emulatedDLLSettings
        return NativeSaoriRegistry(
            baseDirectoryURL: masterDirectory,
            windowController: NativeSaoriWindowAdapter(
                controller: surfaceWindowController,
                geometryProvider: presentationGeometry
            ),
            prefersExternalWindowsDLL: winePreferredGhostIDs.contains(
                masterDirectory.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL
            ),
            usesPathScopedExternalModule: { emulatedSaori?.approvesSaori($0) == true },
            externalModuleFactory: { moduleURL, resourceDirectory, windowController in
                switch moduleURL.pathExtension.lowercased() {
                case "dylib", "so", "bundle":
                    guard let session = try? NativeShioriProcessSession(
                        directoryURL: resourceDirectory,
                        moduleURL: moduleURL,
                        windowController: windowController,
                        onInternalSaoriEvent: callback
                    ) else { return nil }
                    return ExternalSaoriModuleSession(backend: .nativeProcess(session))
                case "dll":
                    if let emulatedSaori, emulatedSaori.approvesSaori(moduleURL) {
                        do {
                            return try emulatedSaori.openSaori(moduleURL)
                        } catch {
                            SaoriDiagnostics.shared.record(
                                phase: "load", source: masterDirectory, module: moduleURL,
                                backend: WindowsEmulatedSaori.backendName, status: 0, detail: error.localizedDescription
                            )
                            return nil
                        }
                    }
                    guard let configuration = ContentRoot.windowsDLLConfiguration(for: moduleURL),
                          let session = try? WindowsDLLModuleProcessSession(configuration: configuration)
                    else { return nil }
                    return ExternalSaoriModuleSession(backend: .windowsDLL(session))
                default:
                    return nil
                }
            }
        )
    }

    private func cancelHTTP(url: String?) {
        httpRequests.cancel(url: url)
    }

    private func handleHTTP(_ command: SakuraScriptHTTPRequest, lease: HTTPRequestTracker.Lease) async -> SakuraScript? {
        guard let activeSession = session, let currentGhost else { return nil }
        let masterDirectory = currentGhost.rootDirectory.appending(path: "ghost/master", directoryHint: .isDirectory)
        var started: TimeInterval?
        let destination = SakuraScriptHTTPRequestBuilder.destination(command, masterDirectory: masterDirectory, invocationID: lease.id)
        do {
            let prepared = try SakuraScriptHTTPRequestBuilder.prepare(command, masterDirectory: masterDirectory,
                                                                      allowedRoots: [ContentRoot.contentDirectory] + ContentRoot.ghostReadDirectories + ContentRoot.balloonReadDirectories)
            let request = prepared.request
            let progress: HTTPTransferClient.ProgressHandler? = if command.notifiesProgress {
                { data, response in
                    guard lease.isActive, let event = SakuraScriptHTTPEventSupport.progressEvent(
                        command: command,
                        data: data,
                        response: response,
                        masterDirectory: masterDirectory,
                        destination: destination
                    ) else { return }
                    _ = try? await activeSession.handle(event: event)
                }
            } else {
                nil
            }
            let streaming: HTTPTransferClient.StreamingHandler? = if command.streamingMode != nil {
                { value, response in
                    guard lease.isActive, let event = SakuraScriptHTTPEventSupport.streamingEvent(
                        command: command,
                        value: value,
                        response: response,
                        masterDirectory: masterDirectory,
                        destination: destination
                    ) else { return }
                    _ = try? await activeSession.handle(event: event)
                }
            } else {
                nil
            }
            let start = ProcessInfo.processInfo.systemUptime
            started = start
            let keepErrorBody = !command.isFeed && !command.isCalendar && command.options.contains { $0.lowercased() == "--keep-error-body" }
            let transfer = try await HTTPTransferClient.perform(
                request,
                progress: progress,
                streaming: streaming,
                bodyFileURL: prepared.bodyFileURL,
                outputFileURL: command.isFeed || command.isCalendar ? nil : destination,
                keepErrorBody: keepErrorBody
            )
            try Task.checkCancellation()
            let elapsed = ProcessInfo.processInfo.systemUptime - start
            let data = transfer.data
            let response = transfer.response
            let httpResponse = response as? HTTPURLResponse
            if let httpResponse, let tlsInfo = transfer.tlsInfo,
               let event = SakuraScriptHTTPEventSupport.tlsEvent(
                   command: command,
                   response: httpResponse,
                   info: tlsInfo
               )
            {
                _ = try? await activeSession.handle(event: event)
            }
            try Task.checkCancellation()
            started = nil
            if let event = HTTPTransferClient.infoEvent(command: command, elapsed: elapsed, response: httpResponse, redirects: transfer.redirects) {
                _ = try? await activeSession.handle(event: event)
            }
            try Task.checkCancellation()
            let statusCode = httpResponse?.statusCode ?? 0
            let cookie = httpResponse?.value(forHTTPHeaderField: "Set-Cookie") ?? ""
            let headers = Self.httpResponseHeaders(httpResponse)
            func httpResult() throws -> String {
                let result: String
                switch command.output {
                case .file:
                    guard let destination = transfer.fileURL else { throw CocoaError(.fileWriteUnknown) }
                    result = destination.path
                case let .memory(characterEncoding):
                    result = Self.httpResponseText(data.prefix(128 * 1024), encoding: characterEncoding)
                        .replacingOccurrences(of: "\r\n", with: "\u{1}")
                        .replacingOccurrences(of: "\r", with: "\u{1}")
                        .replacingOccurrences(of: "\n", with: "\u{1}")
                }
                return result
            }
            if !(200 ..< 300).contains(statusCode) {
                guard let eventID = command.eventID else { return nil }
                let event = if command.isCalendar {
                    SakuraScriptCalendarSupport.failureEvent(
                        command: command,
                        reason: String(statusCode),
                        cookie: cookie,
                        headers: headers
                    )
                } else if command.isFeed {
                    SHIORIEventFactory.executeRSSFailure(
                        eventID: eventID,
                        method: command.method,
                        url: command.url,
                        reason: String(statusCode),
                        cookie: cookie,
                        headers: headers
                    )
                } else {
                    try SHIORIEventFactory.executeHTTPFailure(
                        eventID: eventID,
                        method: command.method,
                        url: command.url,
                        result: keepErrorBody ? httpResult() : destination?.path ?? "",
                        reason: String(statusCode),
                        cookie: cookie,
                        headers: headers
                    )
                }
                return try? await activeSession.handle(event: event)
            }

            if command.isFeed {
                do {
                    let feed = try RSSFeedClient.parse(data)
                    guard let eventID = command.eventID else { return nil }
                    let records = feed.items.map { item in
                        [
                            item.title,
                            item.link,
                            RSSFeedClient.sspTimestamp(item.published),
                            item.author,
                            item.summary
                        ].joined(separator: "\u{1}")
                    }
                    return try await activeSession.handle(event: SHIORIEventFactory.executeRSSComplete(
                        eventID: eventID,
                        records: records
                    ))
                } catch {
                    guard let eventID = command.eventID else { return nil }
                    return try? await activeSession.handle(event: SHIORIEventFactory.executeRSSFailure(
                        eventID: eventID,
                        method: command.method,
                        url: command.url,
                        reason: "parse",
                        cookie: cookie,
                        headers: headers
                    ))
                }
            }

            if command.isCalendar {
                do {
                    return try await activeSession.handle(event: SakuraScriptCalendarSupport.completeEvent(
                        data: data,
                        command: command
                    ))
                } catch {
                    return try? await activeSession.handle(event: SakuraScriptCalendarSupport.failureEvent(
                        command: command,
                        reason: "parse",
                        cookie: cookie,
                        headers: headers
                    ))
                }
            }

            let result = try httpResult()
            guard let eventID = command.eventID else { return nil }
            return try await activeSession.handle(event: SHIORIEventFactory.executeHTTPComplete(
                eventID: eventID,
                method: command.method,
                url: command.url,
                result: result,
                statusCode: String(statusCode),
                cookie: cookie,
                headers: headers
            ))
        } catch {
            guard lease.mayReportFailure else { return nil }
            if let started, let event = HTTPTransferClient.infoEvent(command: command, elapsed: ProcessInfo.processInfo.systemUptime - started, response: nil) {
                _ = try? await activeSession.handle(event: event)
            }
            if (error as NSError).domain == NSURLErrorDomain,
               (error as NSError).code == NSURLErrorTimedOut
            {
                let timeout = min(max(command.timeoutSeconds ?? 60, 0.1), 300)
                sendEvent(.shiori(id: "OnNetworkHeavy", references: [
                    0: String(timeout), 1: String(timeout)
                ]))
            }
            guard let eventID = command.eventID else { return nil }
            let reason = Task.isCancelled || lease.wasCancelled ? "artificial" : Self.httpFailureReason(error)
            let event = if command.isCalendar {
                SakuraScriptCalendarSupport.failureEvent(command: command, reason: reason)
            } else if command.isFeed {
                SHIORIEventFactory.executeRSSFailure(
                    eventID: eventID,
                    method: command.method,
                    url: command.url,
                    reason: reason
                )
            } else {
                SHIORIEventFactory.executeHTTPFailure(
                    eventID: eventID,
                    method: command.method,
                    url: command.url,
                    reason: reason
                )
            }
            return try? await activeSession.handle(event: event)
        }
    }

    private static func httpResponseHeaders(_ response: HTTPURLResponse?) -> String {
        response?.allHeaderFields
            .map { "\($0.key): \($0.value)" }
            .sorted()
            .joined(separator: "\u{1}") ?? ""
    }

    private static func httpFailureReason(_ error: Error) -> String {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain {
            return "fileio"
        }
        guard error.domain == NSURLErrorDomain else {
            return String(error.code)
        }
        return switch URLError.Code(rawValue: error.code) {
        case .timedOut: "timeout"
        case .cancelled: "artificial"
        case .httpTooManyRedirects: "toomanyredirect"
        default: String(error.code)
        }
    }

    private func handleArchive(_ command: SakuraScriptArchiveCommand) async -> SakuraScript? {
        guard let activeSession = session, let currentGhost else { return nil }
        let runner = ArchiveOperationRunner()
        let masterDirectory = currentGhost.rootDirectory.appending(path: "ghost/master", directoryHint: .isDirectory)

        func resolvePath(_ path: String) -> URL {
            let candidate = path.hasPrefix("/")
                ? URL(fileURLWithPath: path)
                : masterDirectory.appending(path: path)
            let rootPath = masterDirectory.resolvingSymlinksInPath().standardizedFileURL.path
            let candidatePath = candidate.resolvingSymlinksInPath().standardizedFileURL.path
            guard candidatePath == rootPath || candidatePath.hasPrefix(rootPath + "/") else {
                return masterDirectory.appending(path: "var/.utatane-rejected-path")
            }
            return candidate
        }

        switch command {
        case let .extract(archivePath, destinationPath, eventID, password):
            let archiveURL = resolvePath(archivePath)
            let destURL = resolvePath(destinationPath)
            do {
                let result = try runner.extract(archiveURL: archiveURL, destinationDirectoryURL: destURL, password: password)
                guard let eventID else { return nil }
                return try await activeSession.handle(event: SHIORIEventFactory.extractArchiveComplete(
                    eventID: eventID,
                    fileCount: result.fileCount,
                    compressedBytes: result.compressedBytes,
                    uncompressedBytes: result.uncompressedBytes
                ))
            } catch let error as ArchiveOperationError {
                guard let eventID else { return nil }
                return try? await activeSession.handle(event: SHIORIEventFactory.extractArchiveFailure(
                    eventID: eventID,
                    reason: error.errorCode
                ))
            } catch {
                guard let eventID else { return nil }
                return try? await activeSession.handle(event: SHIORIEventFactory.extractArchiveFailure(
                    eventID: eventID,
                    reason: "open failed"
                ))
            }
        case let .compress(archivePath, sourceDirectoryPath, eventID, password):
            let archiveURL = resolvePath(archivePath)
            let sourceURL = resolvePath(sourceDirectoryPath)
            do {
                let result = try runner.compress(destinationArchiveURL: archiveURL, sourceDirectoryURL: sourceURL, password: password)
                guard let eventID else { return nil }
                return try await activeSession.handle(event: SHIORIEventFactory.compressArchiveComplete(
                    eventID: eventID,
                    fileCount: result.fileCount,
                    compressedBytes: result.compressedBytes,
                    uncompressedBytes: result.uncompressedBytes
                ))
            } catch let error as ArchiveOperationError {
                guard let eventID else { return nil }
                return try? await activeSession.handle(event: SHIORIEventFactory.compressArchiveFailure(
                    eventID: eventID,
                    reason: error.errorCode
                ))
            } catch {
                guard let eventID else { return nil }
                return try? await activeSession.handle(event: SHIORIEventFactory.compressArchiveFailure(
                    eventID: eventID,
                    reason: "open failed"
                ))
            }
        case let .createNar(narPath, sourceDirectoryPath, eventID):
            let archiveURL: URL
            if let narPath, !narPath.isEmpty {
                archiveURL = resolvePath(narPath)
            } else {
                let panel = NSSavePanel()
                panel.nameFieldStringValue = "\(currentGhost.name).nar"
                panel.allowedContentTypes = [.init(filenameExtension: "nar")!]
                guard panel.runModal() == .OK, let url = panel.url else { return nil }
                archiveURL = url
            }
            let sourceURL = sourceDirectoryPath.map(resolvePath) ?? currentGhost.rootDirectory
            do {
                let references = narCreationEventReferences(sourceURL: sourceURL, archiveURL: archiveURL)
                _ = try? await activeSession.handle(event: .shiori(
                    id: "OnNarCreating",
                    references: references
                ))
                let result = try runner.compress(
                    destinationArchiveURL: archiveURL,
                    sourceDirectoryURL: sourceURL,
                    appliesNarExclusions: true
                )
                let standardResponse = try? await activeSession.handle(event: .shiori(
                    id: "OnNarCreated",
                    references: references
                ))
                guard let eventID else { return standardResponse }
                let id = eventID.hasPrefix("On") ? eventID : "OnCreateNarComplete"
                return try await activeSession.handle(event: .shiori(id: id, references: [
                    0: eventID,
                    1: String(result.fileCount),
                    2: String(result.compressedBytes),
                    3: String(result.uncompressedBytes)
                ])) ?? standardResponse
            } catch let error as ArchiveOperationError {
                guard let eventID else { return nil }
                let id = eventID.hasPrefix("On") ? "\(eventID)Failure" : "OnCreateNarFailure"
                return try? await activeSession.handle(event: .shiori(id: id, references: [
                    0: eventID,
                    1: error.errorCode
                ]))
            } catch {
                guard let eventID else { return nil }
                let id = eventID.hasPrefix("On") ? "\(eventID)Failure" : "OnCreateNarFailure"
                return try? await activeSession.handle(event: .shiori(id: id, references: [
                    0: eventID,
                    1: "open failed"
                ]))
            }
        case let .dumpSurface(command):
            let destinationURL = command.directoryPath.map(resolvePath)
                ?? masterDirectory.appending(path: "var", directoryHint: .isDirectory)
            do {
                let root = currentGhost.rootDirectory.resolvingSymlinksInPath().standardizedFileURL.path
                let destination = destinationURL.resolvingSymlinksInPath().standardizedFileURL.path
                guard destination == root || destination.hasPrefix(root + "/") else {
                    throw CocoaError(.fileWriteNoPermission)
                }
                let count = try surfaceWindowController.dumpSurfaceImages(
                    to: destinationURL,
                    scope: command.scope,
                    surfaceList: command.surfaceList,
                    prefix: command.prefix,
                    cropsFromZero: command.cropsFromZero,
                    animationID: command.animationID
                )
                guard let eventID = command.eventID else { return nil }
                let id = eventID.hasPrefix("On") ? eventID : "OnDumpSurfaceComplete"
                return try await activeSession.handle(event: .shiori(id: id, references: [
                    0: String(count)
                ]))
            } catch {
                guard let eventID = command.eventID else { return nil }
                let id = eventID.hasPrefix("On") ? "\(eventID)Failure" : "OnDumpSurfaceFailure"
                return try? await activeSession.handle(event: .shiori(id: id, references: [
                    0: destinationURL.path
                ]))
            }
        case let .dumpBalloon(command):
            let destinationURL = command.directoryPath.map(resolvePath)
                ?? masterDirectory.appending(path: "var", directoryHint: .isDirectory)
            do {
                let root = currentGhost.rootDirectory.resolvingSymlinksInPath().standardizedFileURL.path
                let destination = destinationURL.resolvingSymlinksInPath().standardizedFileURL.path
                guard destinationURL.lastPathComponent != ".utatane-rejected-path",
                      destination == root || destination.hasPrefix(root + "/")
                else {
                    throw CocoaError(.fileWriteNoPermission)
                }
                let count = try balloonWindowController.dumpBalloonImage(
                    to: destinationURL, scope: command.scope, prefix: command.prefix, hiddenItems: command.hiddenItems
                )
                guard let eventID = command.eventID else { return nil }
                let id = eventID.hasPrefix("On") ? eventID : "OnDumpBalloonComplete"
                return try await activeSession.handle(event: .shiori(id: id, references: [
                    0: String(count)
                ]))
            } catch {
                guard let eventID = command.eventID else { return nil }
                let id = eventID.hasPrefix("On") ? "\(eventID)Failure" : "OnDumpBalloonFailure"
                return try? await activeSession.handle(event: .shiori(id: id, references: [
                    0: destinationURL.path
                ]))
            }
        case let .createUpdateData(outputPath, eventID):
            let targetURL = outputPath.flatMap { $0.isEmpty ? nil : resolvePath($0) }
                ?? currentGhost.rootDirectory.appending(path: "updates2.dau")
            do {
                _ = try? await activeSession.handle(event: .shiori(id: "OnUpdatedataCreating", references: [:]))
                let generator = UpdateDataGenerator()
                guard targetURL.lastPathComponent != ".utatane-rejected-path" else {
                    throw CocoaError(.fileWriteNoPermission)
                }
                let result = try outputPath?.isEmpty != false
                    ? generator.generateStandard(in: currentGhost.rootDirectory)
                    : generator.generate(in: currentGhost.rootDirectory, outputURL: targetURL)
                let standardResponse = try? await activeSession.handle(event: .shiori(
                    id: "OnUpdatedataCreated",
                    references: [:]
                ))
                guard let eventID else { return standardResponse }
                let id = eventID.hasPrefix("On") ? eventID : "OnCreateUpdateDataComplete"
                return try await activeSession.handle(event: .shiori(id: id, references: [
                    0: String(result.fileCount),
                    1: targetURL.path
                ])) ?? standardResponse
            } catch {
                guard let eventID else { return nil }
                let id = eventID.hasPrefix("On") ? "\(eventID)Failure" : "OnCreateUpdateDataFailure"
                return try? await activeSession.handle(event: .shiori(id: id, references: [
                    0: targetURL.path
                ]))
            }
        }
    }

    private static func httpResponseText(_ data: Data.SubSequence, encoding: String?) -> String {
        let normalized = encoding?.lowercased().replacingOccurrences(of: "-", with: "_")
        let stringEncoding: String.Encoding = switch normalized {
        case "shift_jis", "shiftjis", "sjis": .shiftJIS
        case "euc_jp", "eucjp": .japaneseEUC
        case "utf_16", "utf16", "unicode": .unicode
        default: .utf8
        }
        return String(data: Data(data), encoding: stringEncoding) ?? ""
    }

    private func handleNetworkDiagnostic(_ command: SakuraScriptNetworkDiagnostic) async -> SakuraScript? {
        guard let session else { return nil }
        switch command {
        case let .ping(host, eventID, count, size, timeout, ttl, dontFragment, data):
            guard !host.isEmpty else { return nil }
            let result = await NetworkDiagnosticRunner.ping(
                host: host,
                count: count,
                size: size,
                timeoutMilliseconds: timeout,
                ttl: ttl,
                dontFragment: dontFragment,
                data: data
            ) { progress in
                let id = eventID.hasPrefix("On") ? eventID : "OnPingProgress"
                _ = try? await session.handle(event: .shiori(id: id, references: [
                    0: eventID,
                    1: [progress.address, String(progress.sequence + 1),
                        String(progress.sequence + 1), "0"].joined(separator: "\u{1}"),
                    2: ["OK", progress.address, progress.roundTripMilliseconds].joined(separator: "\u{1}")
                ]))
            }
            let summary = result.output.split(separator: "\n").first { $0.contains("packets transmitted") }
            let numbers = summary?.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) } ?? []
            let sent = numbers.first ?? count
            let received = numbers.dropFirst().first ?? (result.succeeded ? sent : 0)
            let id = eventID.hasPrefix("On") ? eventID : "OnPingComplete"
            return try? await session.handle(event: .shiori(id: id, references: [
                0: eventID,
                1: [host, String(sent), String(received), String(max(0, sent - received))].joined(separator: "\u{1}"),
                2: result.output.replacingOccurrences(of: "\n", with: "\u{1}")
            ]))
        case let .nslookup(host, eventID):
            guard !host.isEmpty else { return nil }
            let reverse = host.contains(":") || host.split(separator: ".").count == 4
            let result = await NetworkDiagnosticRunner.nslookup(host: host)
            let value = result.output.split(separator: "\n").compactMap { line -> String? in
                let fields = line.split(separator: ":", maxSplits: 1).map(String.init)
                guard fields.count == 2, ["name", "ip_address"].contains(fields[0]) else { return nil }
                return fields[1].trimmingCharacters(in: .whitespaces)
            }.joined(separator: "\u{1}")
            let defaultID = result.succeeded && !value.isEmpty ? "OnNSLookupComplete" : "OnNSLookupFailure"
            let id = eventID.hasPrefix("On") ? eventID : defaultID
            return try? await session.handle(event: SHIORIEventFactory.nsLookup(
                id: id,
                eventLabel: eventID,
                host: host,
                reverse: reverse,
                result: result.succeeded && !value.isEmpty ? value : nil
            ))
        }
    }

    private func handleWebSocket(_ command: SakuraScriptWebSocketCommand) async {
        switch command {
        case let .connect(url, eventID, headerLines, protocolName, info):
            await webSocketManager.connect(
                url: url,
                eventID: eventID,
                headers: webSocketHeaders(headerLines),
                protocolName: protocolName, info: info
            ) { event in
                await handleWebSocketEvent(event)
            }
        case let .sendText(url, value): await webSocketManager.sendText(url: url, value: value)
        case let .sendBinary(url, value): await webSocketManager.sendBinary(url: url, value: value)
        case let .close(url, code): await webSocketManager.close(url: url, code: code)
        case let .cancel(url): await webSocketManager.cancel(url: url)
        }
    }

    private func handleWebSocketEvent(_ event: WebSocketSessionEvent) async {
        guard let session, let balloon else { return }
        let payload = event.shioriEvent
        guard let response = try? await session.handle(event: .shiori(id: payload.id, references: payload.references)),
              !response.rawValue.isEmpty
        else { return }
        scriptPlayer.play(response, balloon: balloon)
    }

    private func webSocketHeaders(_ lines: [String]) -> [String: String] {
        Dictionary(uniqueKeysWithValues: lines.compactMap { line -> (String, String)? in
            let fields = line.split(separator: ":", maxSplits: 1).map(String.init)
            guard fields.count == 2 else { return nil }
            return (fields[0], fields[1].trimmingCharacters(in: .whitespaces))
        })
    }

    private func fetchWeatherAndPlay(eventID: String) async {
        guard let balloon else { return }
        let script = await handleWeatherGet(eventID: eventID)
        scriptPlayer.play(script, balloon: balloon)
    }

    private func handleWeatherGet(eventID: String) async -> SakuraScript {
        do {
            let weather = try await weatherProvider.fetch()
            return await weatherResultScript(eventID: eventID, references: [
                0: "ok",
                1: String(weather.code),
                2: String(format: "%.1f", weather.temperatureCelsius),
                3: weather.isDay ? "1" : "0"
            ], fallback: "天気は取得できたけど、ゴースト側の結果トークが空だった。")
        } catch CurrentWeatherError.locationPermissionDenied {
            return await weatherResultScript(eventID: eventID, references: [0: "denied"], fallback: "位置情報が許可されてないみたい。")
        } catch CurrentWeatherError.locationServicesUnavailable {
            return await weatherResultScript(eventID: eventID, references: [0: "unavailable"], fallback: "位置情報サービスを利用できなかった。")
        } catch CurrentWeatherError.locationTimedOut {
            return await weatherResultScript(eventID: eventID, references: [0: "timeout"], fallback: "位置情報の取得が10秒でタイムアウトした。")
        } catch {
            return await weatherResultScript(eventID: eventID, references: [0: "network"], fallback: "天気情報の通信に失敗した。")
        }
    }

    private func weatherResultScript(
        eventID: String,
        references: [Int: String],
        fallback: String
    ) async -> SakuraScript {
        if let activeSession = session,
           let response = try? await activeSession.handle(event: .shiori(id: eventID, references: references)),
           !response.rawValue.isEmpty
        {
            return response
        }
        return SakuraScript(rawValue: "\\0\\s[6]\(fallback)\\e")
    }

    private func show(shell installedShell: InstalledShell, restoring presentation: SurfaceWindowController.ReloadPresentation? = nil,
                      preservingPlayback: Bool = false) throws
    {
        if !preservingPlayback {
            scriptPlayer.cancel()
        }
        let loadedShell = try shellLoader.load(from: installedShell.directory)
        let shell = currentGhost.map { loadedShell.applyingPresentationDefaults(from: $0) } ?? loadedShell
        currentShellDefinition = shell
        balloonWindowController.configure(shell: shell)
        let characters = currentGhost?.characters ?? []
        let defaultSurfaces = Dictionary(uniqueKeysWithValues: characters.map { ($0.scope, $0.defaultSurfaceID) })
        if preservingPlayback {
            try scriptPlayer.reloadShell(shell, defaultSurfaceIDs: defaultSurfaces)
        } else {
            try surfaceWindowController.show(shell: shell, defaultSurfaceIDs: defaultSurfaces, restoring: presentation)
        }
        scriptPlayer.configure(
            defaultBalloonSurfaceIDs: Dictionary(
                uniqueKeysWithValues: characters.map { ($0.scope, $0.defaultBalloonSurfaceID) }
            )
        )
        scriptPlayer.currentMenuShell = installedShell.id
        selectedShell = installedShell
        if let currentGhost {
            scriptPlayer.updateEnvironmentVariables([
                "selfname": currentGhost.characterName(for: 0, shell: installedShell) ?? currentGhost.name,
                "selfname2": currentGhost.secondaryCharacterName(shell: installedShell) ?? currentGhost.name,
                "keroname": currentGhost.characterName(for: 1, shell: installedShell) ?? ""
            ])
            selectionStore.setShellDirectoryName(
                installedShell.directory.lastPathComponent,
                for: currentGhost.id
            )
        }
        configureContextMenu()
    }

    private func select(shell: InstalledShell, raisesChangingEvent: Bool = true) {
        let statusToken = statusWindowController.show("「\(shell.name)」に切り替え中…")
        defer { statusWindowController.hide(token: statusToken) }
        do {
            let previousShell = selectedShell
            if raisesChangingEvent {
                sendEvent(SHIORIEventFactory.shellChanging(
                    newShellName: shell.name,
                    previousShellName: previousShell?.name ?? "",
                    newShellPath: shell.directory.path
                ))
            }
            try show(shell: shell)
            sendEvent(SHIORIEventFactory.shellChanged(
                shellName: shell.name,
                ghostName: currentGhost?.name ?? "",
                shellPath: shell.directory.path
            ))
        } catch {
            showError(error.localizedDescription)
        }
    }

    private func select(balloon selectedBalloon: BalloonDefinition, checksRecommendation: Bool = true, preservingPlayback: Bool = false) {
        if checksRecommendation, let currentGhost,
           !confirmBalloonRecommendation(selectedBalloon, for: currentGhost)
        {
            return
        }
        if preservingPlayback {
            guard balloon?.directory != selectedBalloon.directory else { return }
            scriptPlayer.useBalloonDuringPlayback(selectedBalloon)
        } else {
            scriptPlayer.cancel()
        }
        balloon = selectedBalloon
        recentContentStore.record(
            kind: .balloon,
            identifier: selectedBalloon.directory.path,
            name: selectedBalloon.name
        )
        if let currentGhost {
            selectionStore.setBalloonDirectoryName(
                selectedBalloon.directory.lastPathComponent,
                for: currentGhost.id
            )
        }
        configureContextMenu()
        sendEvent(SHIORIEventFactory.balloonChange(
            name: selectedBalloon.name,
            path: selectedBalloon.directory.path
        ))
    }

    private func select(balloon selectedBalloon: BalloonDefinition, for runtime: CalledGhostRuntime, preservingPlayback: Bool = false) {
        guard confirmBalloonRecommendation(selectedBalloon, for: runtime.ghost) else { return }
        runtime.select(balloon: selectedBalloon, preservingPlayback: preservingPlayback)
        configureContextMenu()
    }

    private func confirmBalloonRecommendation(
        _ selectedBalloon: BalloonDefinition,
        for ghost: InstalledGhost
    ) -> Bool {
        guard let recommendation = selectedBalloon.recommendedGhostDescription,
              !selectedBalloon.isRecommended(forGhostNamed: ghost.name, directory: ghost.rootDirectory)
        else {
            return true
        }
        return alertController.confirmBalloonRecommendation(
            balloonName: selectedBalloon.name,
            balloonPath: selectedBalloon.directory.standardizedFileURL.path,
            recommendedGhost: recommendation,
            currentGhostName: ghost.name,
            currentGhostPath: ghost.rootDirectory.standardizedFileURL.path
        )
    }

    private func handleContentAction(
        _ action: SakuraScriptContentAction,
        calledRuntime: CalledGhostRuntime? = nil
    ) {
        switch action {
        case .randomGhost:
            let candidates = ghostsAllowedForAutomaticSwitching(
                in: model.ghosts.filter { $0.id != currentGhost?.id }
            )
            if let ghost = candidates.randomElement() {
                nextGhostTransitionRaisesEvent = false
                selectedGhostID = ghost.id
            }
        case .nextGhost:
            guard !model.ghosts.isEmpty else { return }
            let currentIndex = model.ghosts.firstIndex { $0.id == currentGhost?.id } ?? -1
            nextGhostTransitionRaisesEvent = false
            selectedGhostID = model.ghosts[(currentIndex + 1) % model.ghosts.count].id
        case let .changeGhost(target):
            if target.caseInsensitiveCompare("random") == .orderedSame {
                handleContentAction(.randomGhost, calledRuntime: calledRuntime)
                return
            }
            if target.caseInsensitiveCompare("sequential") == .orderedSame {
                handleContentAction(.nextGhost, calledRuntime: calledRuntime)
                return
            }
            let resolvedTarget = target.caseInsensitiveCompare("lastinstalled") == .orderedSame
                ? lastInstalledContentNames[NarContentType.ghost.rawValue] ?? target : target
            guard let ghost = model.ghosts.first(where: { matches(resolvedTarget, name: $0.name, directory: $0.rootDirectory) })
            else { return }
            if let calledRuntime {
                Task {
                    do { try await replaceCalledGhost(calledRuntime, with: ghost, raisesChangingEvent: false) }
                    catch { showError(error.localizedDescription) }
                }
            } else {
                nextGhostTransitionRaisesEvent = false
                selectedGhostID = ghost.id
            }
        case let .changeGhostWithEvent(target):
            handleGhostChange(target: target, calledRuntime: calledRuntime, raisesEvent: true)
        case let .callGhost(target):
            let available = model.ghosts.filter {
                $0.id != currentGhost?.id && calledGhosts[$0.id] == nil && cachedCalledGhosts[$0.id] == nil
            }
            let resolvedTarget = target.caseInsensitiveCompare("lastinstalled") == .orderedSame
                ? lastInstalledContentNames[NarContentType.ghost.rawValue] ?? target : target
            let ghost = resolvedTarget.caseInsensitiveCompare("random") == .orderedSame
                ? ghostsAllowedForAutomaticSwitching(in: available).randomElement()
                : available.first(where: { matches(resolvedTarget, name: $0.name, directory: $0.rootDirectory) })
            guard let ghost
            else { return }
            call(ghost, raisesEvent: false)
        case let .callGhostWithEvent(target):
            handleGhostCall(target: target, raisesEvent: true)
        case let .changeShell(target):
            if target.caseInsensitiveCompare("random") == .orderedSame {
                if let calledRuntime, let shell = calledRuntime.ghost.shells.randomElement() {
                    calledRuntime.select(shell: shell, raisesChangingEvent: false)
                } else if let shell = currentGhost?.shells.randomElement() {
                    select(shell: shell, raisesChangingEvent: false)
                }
                return
            }
            let resolvedTarget = target.caseInsensitiveCompare("lastinstalled") == .orderedSame
                ? lastInstalledContentNames[NarContentType.shell.rawValue] ?? target : target
            if let calledRuntime,
               let shell = calledRuntime.ghost.shells.first(where: {
                   matches(resolvedTarget, name: $0.name, directory: $0.directory)
               })
            {
                calledRuntime.select(shell: shell, raisesChangingEvent: false)
            } else if let shell = currentGhost?.shells.first(where: {
                matches(resolvedTarget, name: $0.name, directory: $0.directory)
            }) {
                select(shell: shell, raisesChangingEvent: false)
            }
        case let .changeShellWithEvent(target):
            handleShellChange(target: target, calledRuntime: calledRuntime, raisesEvent: true)
        case let .changeBalloon(target):
            let resolvedTarget = target.caseInsensitiveCompare("lastinstalled") == .orderedSame
                ? lastInstalledContentNames[NarContentType.balloon.rawValue] ?? target : target
            let selected = resolvedTarget.caseInsensitiveCompare("random") == .orderedSame
                ? installedBalloons.randomElement()
                : installedBalloons.first(where: {
                    matches(resolvedTarget, name: $0.name, directory: $0.directory)
                })
            guard let selected else { return }
            if let calledRuntime {
                select(balloon: selected, for: calledRuntime, preservingPlayback: true)
            } else {
                select(balloon: selected, preservingPlayback: true)
            }
            configureContextMenu()
        case let .changeCalendarSkin(target):
            calendarWindowController.reloadSkins()
            let skins = calendarWindowController.skins
            let resolvedTarget = target.caseInsensitiveCompare("lastinstalled") == .orderedSame
                ? lastInstalledContentNames[NarContentType.calendarSkin.rawValue] ?? target : target
            let selected = resolvedTarget.caseInsensitiveCompare("random") == .orderedSame
                ? skins.randomElement()
                : skins.first(where: {
                    $0.id.caseInsensitiveCompare(resolvedTarget) == .orderedSame
                        || $0.name.caseInsensitiveCompare(resolvedTarget) == .orderedSame
                        || $0.directory.lastPathComponent.caseInsensitiveCompare(resolvedTarget) == .orderedSame
                })
            if let selected {
                calendarWindowController.selectedSkinID = selected.id
            }
        case .updateGhost:
            Task { await updateCurrentGhost(reason: "script") }
        case .updateBalloon:
            Task { await updateCurrentBalloon() }
        case .updatePlatform:
            appUpdater.checkForUpdates()
        case let .updateTargets(targets):
            Task {
                for target in targets {
                    switch target {
                    case "ghost": await updateCurrentGhost()
                    case "shell": await updateCurrentShell(calledRuntime: calledRuntime)
                    case "balloon": await updateCurrentBalloon()
                    default: break
                    }
                }
            }
        case let .updateOther(options):
            Task { await updateOtherContent(options) }
        case let .vanishByMyself(replacement, asksConfirmation):
            requestSelfVanish(
                calledRuntime: calledRuntime,
                replacement: replacement,
                asksConfirmation: asksConfirmation
            )
        case let .headline(target):
            let resolvedTarget = target.caseInsensitiveCompare("lastinstalled") == .orderedSame
                ? lastInstalledContentNames[NarContentType.headline.rawValue] ?? target : target
            let headline = resolvedTarget.caseInsensitiveCompare("random") == .orderedSame
                ? installedHeadlines.randomElement()
                : installedHeadlines.first(where: { matches(resolvedTarget, name: $0.name, directory: $0.id) })
            guard let headline else { return }
            Task {
                switch headline.kind {
                case let .rss(feedURL): await fetchRSS(url: feedURL)
                case .legacyDLL: await fetchLegacyHeadline(headline)
                }
            }
        case .closeGhost:
            if let calledRuntime {
                dismissCalledGhost(calledRuntime.ghost)
            } else if !isTransitioningGhost, !isClosingCurrentGhost {
                dismissCurrentGhost()
            }
        case let .install(source):
            switch source {
            case let .path(filePath):
                let fileURL = filePath.hasPrefix("/")
                    ? URL(fileURLWithPath: filePath)
                    : (currentGhost?.rootDirectory.appending(path: "ghost/master").appending(path: filePath) ?? URL(fileURLWithPath: filePath))
                installNar(from: fileURL)
            case let .url(urlString, type):
                guard let sourceURL = URL(string: urlString),
                      let downloadURL = CalendarSubscriptionURL.matches(sourceURL)
                      ? try? CalendarSubscriptionURL.normalized(sourceURL) : sourceURL,
                      isWebURL(downloadURL) else { return }
                Task {
                    do {
                        if type?.lowercased() == "homeurl" {
                            await installFromHomeURL(downloadURL)
                            return
                        }
                        if let type, URLInstallPayload(rawValue: type.lowercased()) == nil {
                            throw CocoaError(.featureUnsupported)
                        }
                        let data = try await NetworkFetchClient(maximumBytes: 128 * 1024 * 1024).fetch(downloadURL)
                        guard let kind = type.flatMap({ URLInstallPayload(rawValue: $0.lowercased()) })
                            ?? URLInstallPayload.detect(data: data, url: downloadURL) else { throw CocoaError(.fileReadUnknown) }
                        switch kind {
                        case .homeurl: await installFromHomeURL(downloadURL)
                        case .feed:
                            let feed = try RSSFeedClient.parse(data)
                            try NetworkSensorStore().register(url: downloadURL, name: feed.title, type: .feed, root: ContentRoot.headlineInstallationDirectory)
                            reloadHeadlines()
                        case .ical:
                            try calendarWindowController.subscribe(url: downloadURL, data: data)
                        case .ssf: try await playSakuraScriptFile(SakuraScriptFile(data: data))
                        case .nar:
                            let tempFile = FileManager.default.temporaryDirectory.appending(path: "utatane-url-\(UUID().uuidString).nar")
                            try data.write(to: tempFile)
                            installNar(from: tempFile)
                        }
                    } catch { showError(error.localizedDescription) }
                }
            }
        case .reloadGhost:
            if let calledRuntime {
                let ghost = calledRuntime.ghost
                dismissCalledGhost(ghost)
                call(ghost)
            } else if let currentGhost {
                let ghostID = currentGhost.id
                selectedGhostID = nil
                selectedGhostID = ghostID
            }
        case .reloadShell:
            if let calledRuntime {
                calledRuntime.reloadShell()
            } else if let selectedShell {
                do {
                    try show(shell: selectedShell, preservingPlayback: true)
                } catch {
                    showError(error.localizedDescription)
                }
            }
        case .reloadBalloon:
            if let calledRuntime {
                calledRuntime.select(balloon: calledRuntime.balloon)
            } else if let balloon {
                select(balloon: balloon, checksRecommendation: false)
            }
        case .reloadShiori:
            Task { await reloadScriptComponents(calledRuntime: calledRuntime) }
        case .reloadMakoto:
            Task { await setScriptComponent(.makoto, loads: true, calledRuntime: calledRuntime) }
        case .reloadHeadlines:
            reloadHeadlines()
        case .reloadPlugins:
            Task { await reloadPlugins() }
        case .reloadCalendarSkins:
            calendarWindowController.reloadSkins()
        case .reloadAIGraph:
            showAIGraph(calledRuntime: calledRuntime, onlyIfVisible: true)
        case let .openContentExplorer(target):
            let kind: ContentExplorerKind? = switch target.lowercased() {
            case "ghostexplorer": .ghost
            case "shellexplorer": .shell
            case "balloonexplorer": .balloon
            case "headlinesensorexplorer": .headline
            case "pluginexplorer": .plugin
            default: nil
            }
            showContentExplorer(preferredKind: kind)
        case .openDressupExplorer:
            let controller = calledRuntime?.surfaceController ?? surfaceWindowController
            _ = controller.showDressupExplorer()
        case let .openPictureViewer(filePath):
            openScriptViewer(
                filePath: filePath,
                allowedContentTypes: [.image],
                calledRuntime: calledRuntime
            )
        case let .openArchiveViewer(filePath):
            openScriptViewer(
                filePath: filePath,
                allowedContentTypes: [.archive],
                calledRuntime: calledRuntime
            )
        case .openAIGraph:
            showAIGraph(calledRuntime: calledRuntime)
        case let .openFIRSTEyesight(stage):
            firstEyesightWindowController.show(stage: stage, title: (calledRuntime?.ghost ?? currentGhost)?.name ?? "Utatane")
        case .closeFIRSTEyesight:
            firstEyesightWindowController.close()
        case let .firstIPAddress(copy):
            let addresses = Host.current().addresses.filter { $0 != "::1" && !$0.hasPrefix("127.") }.sorted()
            let address = addresses.first(where: { !$0.contains(":") }) ?? addresses.first
            if copy {
                if let address {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(address, forType: .string)
                }
            } else {
                let event = GhostEvent.shiori(id: "OnFIRSTIPAddress", references: address.map { [0: $0] } ?? [:])
                if let calledRuntime {
                    calledRuntime.send(event)
                } else {
                    sendEvent(event)
                }
            }
        case let .firstSystemAction(identifier):
            guard let operation = FIRSTSystemOperation.allCases.first(where: { $0.rawValue.lowercased() == identifier.lowercased() }) else { return }
            do {
                try FIRSTSystemOperations().perform(operation)
            } catch {
                showError(error.localizedDescription)
            }
        case let .setTaskTrayIcon(file, tooltip, durationMilliseconds, runCount):
            let ghost = calledRuntime?.ghost ?? currentGhost
            let candidates = [
                ghost?.rootDirectory.appending(path: file),
                ghost?.rootDirectory.appending(path: "ghost/master").appending(path: file)
            ].compactMap(\.self)
            if let durationMilliseconds, let baseURL = candidates.first(where: {
                FileManager.default.fileExists(atPath: $0.deletingPathExtension().path + "00." + $0.pathExtension)
            }) {
                let stem = baseURL.deletingPathExtension().lastPathComponent
                let directory = baseURL.deletingLastPathComponent()
                let ext = baseURL.pathExtension
                let frames = (0 ..< 100).compactMap { index -> NSImage? in
                    let name = "\(stem)\(String(format: "%02d", index))"
                    let url = directory.appending(path: name).appendingPathExtension(ext)
                    return FileManager.default.fileExists(atPath: url.path) ? NSImage(contentsOf: url) : nil
                }
                menuBarBalloonController.setAnimatedStatusIcon(
                    frames,
                    tooltip: tooltip ?? ghost?.name,
                    durationMilliseconds: durationMilliseconds,
                    runCount: runCount
                )
            } else {
                let image = candidates.lazy.compactMap(NSImage.init(contentsOf:)).first
                menuBarBalloonController.setStatusIcon(image, tooltip: tooltip ?? ghost?.name)
            }
        case let .openDeveloperTool(target):
            switch target.lowercased() {
            case "errorlog":
                developerPalettePane = .logs
                developerLogLevelFilter = .errorOnly
            case "developer", "surfacetest":
                developerPalettePane = .tools
            case "shiorirequest":
                developerPalettePane = .shioriRequest
            default:
                return
            }
            networkSettings.showsDebugWindow = true
            updateDebugWindowVisibility(bringForward: true)
        case let .openConfigurationDialog(identifier):
            networkSettings.selectedPane = settingsPane(for: identifier)
            openSettings()
        case .minimizeWindows:
            // App hide/unhide notifications already deliver the paired
            // OnWindowStateMinimize/Restore events to every running ghost.
            // Unlike ordering out individual windows this also keeps scripts
            // from making a minimized ghost reappear before restoration.
            NSApplication.shared.hide(nil)
        case .saveWallpaper:
            savedDesktopWallpaperURLs = Dictionary(uniqueKeysWithValues: NSScreen.screens.compactMap { screen in
                NSWorkspace.shared.desktopImageURL(for: screen).map { (screen.localizedName, $0) }
            })
        case .restoreWallpaper:
            Task {
                for screen in NSScreen.screens {
                    guard let url = savedDesktopWallpaperURLs[screen.localizedName] else { continue }
                    try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
                }
            }
        case let .setWallpaper(command):
            Task { await setDesktopWallpaper(command, calledRuntime: calledRuntime) }
        case .openReadme:
            let ghost = calledRuntime?.ghost ?? currentGhost
            if let document = ghost.flatMap(ghostReadme) {
                NSWorkspace.shared.open(document.url)
            }
        case .openHelp:
            let ghost = calledRuntime?.ghost ?? currentGhost
            var openedGhostHelp = false
            if let root = ghost?.rootDirectory {
                let candidates = [
                    root.appending(path: "help.html"),
                    root.appending(path: "ghost/master/help.html"),
                    root.appending(path: "readme.txt"),
                    root.appending(path: "ghost/master/readme.txt")
                ]
                if let targetURL = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) {
                    NSWorkspace.shared.open(targetURL)
                    openedGhostHelp = true
                }
            }
            if !openedGhostHelp {
                UtataneHelp.open()
            }
        case .openTerms:
            showGhostTerms(for: calledRuntime)
        case let .openFile(filePath):
            let baseDir = (calledRuntime?.ghost ?? currentGhost)?.rootDirectory.appending(path: "ghost/master")
            let fileURL = filePath.hasPrefix("/") || filePath.contains(":")
                ? URL(fileURLWithPath: filePath)
                : (baseDir?.appending(path: filePath) ?? URL(fileURLWithPath: filePath))
            if FileManager.default.fileExists(atPath: fileURL.path) {
                NSWorkspace.shared.open(fileURL)
            }
        case let .openFolder(folderPath):
            let baseDir = (calledRuntime?.ghost ?? currentGhost)?.rootDirectory.appending(path: "ghost/master")
            let folderURL = folderPath.hasPrefix("/") || folderPath.contains(":")
                ? URL(fileURLWithPath: folderPath)
                : (baseDir?.appending(path: folderPath) ?? URL(fileURLWithPath: folderPath))
            if FileManager.default.fileExists(atPath: folderURL.path) {
                NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: folderURL.path)
            }
        }
    }

    private func showAIGraph(
        calledRuntime: CalledGhostRuntime? = nil,
        onlyIfVisible: Bool = false
    ) {
        guard !onlyIfVisible || aiGraphWindowController.isVisible else { return }
        guard let targetSession = calledRuntime?.session ?? session else { return }
        let title = "\(calledRuntime?.ghost.name ?? currentGhost?.name ?? "Utatane") - AIグラフ"

        Task { @MainActor in
            var graphs: [AIGraphSeries] = []
            for index in 0 ..< 32 {
                guard let response = try? await targetSession.handle(event: .shiori(
                    id: "getaistateex",
                    references: [0: String(index)]
                )),
                    let graph = AIGraphSeries(id: index, response: response.rawValue)
                else { break }
                graphs.append(graph)
            }
            if graphs.isEmpty,
               let response = try? await targetSession.handle(event: .shiori(
                   id: "getaistate",
                   references: [:]
               )),
               let graph = AIGraphSeries(id: 0, response: response.rawValue)
            {
                graphs = [graph]
            }
            if !graphs.isEmpty {
                aiGraphWindowController.show(title: title, series: graphs)
            }
        }
    }

    private func handleGhostChange(
        target: String,
        calledRuntime: CalledGhostRuntime?,
        raisesEvent: Bool
    ) {
        let resolvedTarget = target.caseInsensitiveCompare("lastinstalled") == .orderedSame
            ? lastInstalledContentNames[NarContentType.ghost.rawValue] ?? target : target
        let replacing = calledRuntime?.ghost ?? currentGhost
        let replacingID = replacing?.id
        if !["random", "sequential"].contains(resolvedTarget.lowercased()),
           let replacing, matches(resolvedTarget, name: replacing.name, directory: replacing.rootDirectory)
        {
            Task {
                if let calledRuntime {
                    do { try await replaceCalledGhost(calledRuntime, with: replacing, raisesChangingEvent: raisesEvent) }
                    catch { showError(error.localizedDescription) }
                } else {
                    guard !isTransitioningGhost, selectedGhostID == replacing.id else { return }
                    nextGhostTransitionRaisesEvent = raisesEvent
                    await transition(to: replacing, forceReload: true)
                }
            }
            return
        }
        let available = model.ghosts.filter { candidate in
            candidate.id != replacingID
                && candidate.id != currentGhost?.id
                && calledGhosts[candidate.id] == nil
                && cachedCalledGhosts[candidate.id] == nil
        }
        let ghost: InstalledGhost? = if resolvedTarget.caseInsensitiveCompare("random") == .orderedSame {
            ghostsAllowedForAutomaticSwitching(in: available).randomElement()
        } else if resolvedTarget.caseInsensitiveCompare("sequential") == .orderedSame {
            nextGhost(after: replacingID, from: available)
        } else {
            available.first(where: { matches(resolvedTarget, name: $0.name, directory: $0.rootDirectory) })
        }
        guard let ghost else { return }
        if let calledRuntime {
            Task {
                do {
                    try await replaceCalledGhost(calledRuntime, with: ghost, raisesChangingEvent: raisesEvent)
                } catch {
                    showError(error.localizedDescription)
                }
            }
        } else {
            nextGhostTransitionRaisesEvent = raisesEvent
            selectedGhostID = ghost.id
        }
    }

    private func nextGhost(after currentID: URL?, from candidates: [InstalledGhost]) -> InstalledGhost? {
        guard !candidates.isEmpty else { return nil }
        guard let currentID, let index = model.ghosts.firstIndex(where: { $0.id == currentID })
        else { return candidates.first }
        for offset in 1 ... model.ghosts.count {
            let candidate = model.ghosts[(index + offset) % model.ghosts.count]
            if candidates.contains(where: { $0.id == candidate.id }) {
                return candidate
            }
        }
        return candidates.first
    }

    private func handleGhostCall(target: String, raisesEvent: Bool) {
        let available = model.ghosts.filter {
            $0.id != currentGhost?.id && calledGhosts[$0.id] == nil && cachedCalledGhosts[$0.id] == nil
        }
        let resolvedTarget = target.caseInsensitiveCompare("lastinstalled") == .orderedSame
            ? lastInstalledContentNames[NarContentType.ghost.rawValue] ?? target : target
        let ghost = resolvedTarget.caseInsensitiveCompare("random") == .orderedSame
            ? ghostsAllowedForAutomaticSwitching(in: available).randomElement()
            : available.first(where: { matches(resolvedTarget, name: $0.name, directory: $0.rootDirectory) })
        guard let ghost else { return }
        call(ghost, raisesEvent: raisesEvent)
    }

    private func handleShellChange(
        target: String,
        calledRuntime: CalledGhostRuntime?,
        raisesEvent: Bool
    ) {
        let resolvedTarget = target.caseInsensitiveCompare("lastinstalled") == .orderedSame
            ? lastInstalledContentNames[NarContentType.shell.rawValue] ?? target : target
        let shells = calledRuntime?.ghost.shells ?? currentGhost?.shells ?? []
        let selected = resolvedTarget.caseInsensitiveCompare("random") == .orderedSame
            ? shells.randomElement()
            : shells.first(where: { matches(resolvedTarget, name: $0.name, directory: $0.directory) })
        guard let selected else { return }
        if let calledRuntime,
           calledRuntime.ghost.shells.contains(where: { $0.directory == selected.directory })
        {
            calledRuntime.select(shell: selected, raisesChangingEvent: raisesEvent)
        } else {
            select(shell: selected, raisesChangingEvent: raisesEvent)
        }
    }

    private func setScriptComponent(
        _ component: SakuraScriptComponent,
        loads: Bool,
        calledRuntime: CalledGhostRuntime? = nil
    ) async {
        guard let ghost = calledRuntime?.ghost ?? currentGhost,
              let targetSession = calledRuntime?.session ?? session
        else { return }

        switch component {
        case .shiori:
            let gamepad = calledRuntime?.player.keyboardGamepad ?? scriptPlayer.keyboardGamepad
            if loads {
                guard await !(targetSession.isPersonalityEngineLoaded) else { return }
                do {
                    let engine = try personalityEngine(for: ghost)
                    await targetSession.loadPersonalityEngine(engine)
                    refreshFMO()
                    _ = try? await targetSession.handle(event: SHIORIEventFactory.initialize())
                    gamepad.activate()
                } catch {
                    showError(error.localizedDescription)
                }
            } else {
                gamepad.reset()
                shioriActive.remove(ghost.id)
                refreshFMO()
                await targetSession.unloadPersonalityEngine()
            }
        case .makoto:
            do {
                let translators = try loads ? makotoTranslators(for: ghost) : []
                await targetSession.setScriptTranslators(translators)
                if loads {
                    makotoDisabledGhostIDs.remove(ghost.id)
                } else {
                    makotoDisabledGhostIDs.insert(ghost.id)
                }
            } catch {
                showError(error.localizedDescription)
            }
        }
    }

    private func reloadScriptComponents(calledRuntime: CalledGhostRuntime? = nil) async {
        guard let ghost = calledRuntime?.ghost ?? currentGhost,
              let targetSession = calledRuntime?.session ?? session
        else { return }

        if await targetSession.isPersonalityEngineLoaded {
            _ = try? await targetSession.handle(event: SHIORIEventFactory.destroy(isReload: true))
        }
        let gamepad = calledRuntime?.player.keyboardGamepad ?? scriptPlayer.keyboardGamepad
        gamepad.reset()
        shioriActive.remove(ghost.id)
        refreshFMO()
        await targetSession.unloadPersonalityEngine()
        do {
            let engine = try personalityEngine(for: ghost)
            await targetSession.loadPersonalityEngine(engine)
            refreshFMO()
            _ = try? await targetSession.handle(event: SHIORIEventFactory.initialize(isReload: true))
            gamepad.activate()
        } catch {
            showError(error.localizedDescription)
        }
    }

    private func setShioriDebugMode(_ enabled: Bool) {
        if enabled {
            developerPalettePane = .shioriRequest
            developerLogLevelFilter = .all
        }
        networkSettings.showsDebugWindow = enabled
        updateDebugWindowVisibility(bringForward: enabled)
    }

    private func openScriptViewer(
        filePath: String?,
        allowedContentTypes: [UTType],
        calledRuntime: CalledGhostRuntime?
    ) {
        if let filePath, !filePath.isEmpty {
            let baseDirectory = (calledRuntime?.ghost ?? currentGhost)?.rootDirectory.appending(path: "ghost/master")
            let url = filePath.hasPrefix("/") || filePath.contains(":")
                ? URL(fileURLWithPath: filePath)
                : (baseDirectory?.appending(path: filePath) ?? URL(fileURLWithPath: filePath))
            guard FileManager.default.fileExists(atPath: url.path) else { return }
            NSWorkspace.shared.open(url)
            return
        }

        let panel = NSOpenPanel()
        panel.allowedContentTypes = allowedContentTypes
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        NSWorkspace.shared.open(url)
    }

    private func showGhostTerms(for calledRuntime: CalledGhostRuntime?) {
        guard let ghost = calledRuntime?.ghost ?? currentGhost else { return }
        let candidates = [
            ghost.rootDirectory.appending(path: "terms.txt"),
            ghost.rootDirectory.appending(path: "ghost/master/terms.txt")
        ]
        let text = candidates.lazy.compactMap { url -> String? in
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            return (try? String(contentsOf: url, encoding: .utf8))
                ?? (try? String(contentsOf: url, encoding: .shiftJIS))
        }.first ?? "このゴーストには利用条件の本文が用意されていません。"

        let alert = NSAlert()
        alert.messageText = "\(ghost.name) の利用条件"
        alert.informativeText = text
        alert.addButton(withTitle: "受諾")
        alert.addButton(withTitle: "拒否")
        alert.addButton(withTitle: "閉じる")
        let eventID: String? = switch alert.runModal() {
        case .alertFirstButtonReturn: "OnGhostTermsAccept"
        case .alertSecondButtonReturn: "OnGhostTermsDecline"
        default: nil
        }
        guard let eventID else { return }
        if let calledRuntime {
            calledRuntime.send(.shiori(id: eventID, references: [:]))
        } else {
            sendEvent(.shiori(id: eventID, references: [:]))
        }
    }

    private func dismissCurrentGhost(menuScope: Int = 0, windowScope: Int = 0) {
        guard !isClosingCurrentGhost else { return }
        firstEyesightWindowController.close()
        isClosingCurrentGhost = true
        Task {
            defer { isClosingCurrentGhost = false }
            _ = await closeCurrentGhost(reason: .closeDetailed(
                reason: "user",
                menuScope: menuScope,
                windowScope: windowScope
            ))
            scriptPlayer.cancel()
            surfaceWindowController.resetContent()
            balloonWindowController.resetContent()
            speechHistoryPresenter?.discard()
            speechHistoryPresenter = nil
            speechHistoryWindowController.close()
            httpRequests.cancel(reportFailure: false)
            clearMainSession()
            currentGhost = nil
            selectedShell = nil
            balloon = nil
            selectedGhostID = nil
            showGhostPicker(requiresSelection: true)
            configureContextMenu()
        }
    }

    private func showSpeechHistory() {
        guard let currentGhost else {
            NSSound.beep()
            return
        }
        if networkSettings.integratesSpeechHistoryInWindowMode,
           speechHistoryPresenter?.show() == true
        {
            speechHistoryWindowController.close()
            return
        }
        speechHistoryWindowController.show(
            ghostIdentifier: currentGhost.id.path,
            ghostName: currentGhost.name,
            textScale: CGFloat(networkSettings.balloonTextScalePercent) / 100
        )
    }

    private func showGhostPicker(requiresSelection: Bool = false, startup: Bool = false) {
        var entries = model.ghosts.map { ContentPickerWindowController.Entry(id: $0.id, name: $0.name) }
        let previous = startup ? selectionStore.previousGhost(in: entries.map(\.id)) : nil
        if startup {
            entries = ContentPickerWindowController.startupEntries(entries, previous: previous)
        }
        contentPickerController.show(
            title: String(localized: "ゴーストを選択"),
            entries: entries,
            selectedID: previous ?? currentGhost?.id ?? selectedGhostID,
            actionTitle: String(localized: "切り替え"),
            allowsCancel: !requiresSelection
        ) { id in
            selectedGhostID = id
        }
    }

    private func showShellPicker() {
        guard let currentGhost else { return }
        contentPickerController.show(
            title: String(localized: "シェルを選択"),
            entries: currentGhost.shells.map { .init(id: $0.id, name: $0.name) },
            selectedID: selectedShell?.id,
            actionTitle: String(localized: "切り替え")
        ) { id in
            guard let shell = currentGhost.shells.first(where: { $0.id == id }) else { return }
            select(shell: shell)
        }
    }

    private func showBalloonPicker() {
        contentPickerController.show(
            title: String(localized: "バルーンを選択"),
            entries: installedBalloons.map { .init(id: $0.directory, name: $0.name) },
            selectedID: balloon?.directory,
            actionTitle: String(localized: "切り替え")
        ) { id in
            guard let selectedBalloon = installedBalloons.first(where: { $0.directory == id }) else { return }
            select(balloon: selectedBalloon)
        }
    }

    private func showBalloonTest() {
        guard let balloon else { return }
        let columns = "1234567890" + "1234567890" + "1234567890" + "1234567890"
        let rows = (1 ... 24).map { String(format: "%02d  %@", $0, columns) }
        let linkLabel = "リンク表示"
        let text = ([
            "バルーン表示テスト",
            "横方向: \(columns)",
            "リンク: \(linkLabel)",
            "SSTPマーカー: \u{FFFC}",
            "以下は縦方向とスクロール矢印の確認用"
        ] + rows).joined(separator: "\n")
        let linkRange = (text as NSString).range(of: linkLabel)
        let links = [BalloonTextLink(range: linkRange, id: "OnBalloonTest", arguments: [])]

        for scope in 0 ... 1 {
            let fallbackFrame = presentationGeometry.mainScreen?.visibleFrame
                ?? NSRect(x: 100, y: 100, width: 800, height: 600)
            let surfaceFrame = surfaceWindowController.windowFrame(for: scope) ?? fallbackFrame
            do {
                try balloonWindowController.show(
                    balloon: balloon,
                    text: text,
                    scope: scope,
                    speaker: scope == 0 ? .sakura : .kero,
                    near: surfaceFrame
                )
                balloonWindowController.updateContent(
                    text: text,
                    links: links,
                    styles: [],
                    autoscroll: false,
                    scope: scope
                )
                balloonWindowController.setSSTPMessage("SSTPテスト", scope: scope)
                balloonWindowController.setNumber(file: "test", current: "50", maximum: "100", scope: scope)
            } catch {
                showError(error.localizedDescription)
            }
        }
    }

    private var developerSurfaceTestItems: [DeveloperSurfaceTestItem] {
        currentShellDefinition?.surfaces.values.sorted { $0.id < $1.id }.map { surface in
            DeveloperSurfaceTestItem(
                id: surface.id,
                name: surface.name,
                animations: surface.animations.map {
                    .init(id: $0.id, name: $0.name)
                },
                collisions: surface.collisions.map {
                    .init(id: $0.id, name: $0.name)
                }
            )
        } ?? []
    }

    private func showDeveloperSurface(scope: Int, surfaceID: Int) {
        do {
            if surfaceWindowController.windowFrame(for: scope) == nil,
               let currentShellDefinition
            {
                try surfaceWindowController.show(
                    shell: currentShellDefinition,
                    scope: scope,
                    surfaceID: surfaceID
                )
            } else {
                try surfaceWindowController.changeSurface(scope: scope, to: surfaceID)
            }
        } catch {
            showError(error.localizedDescription)
        }
    }

    private func showMenuBarBalloon(
        _ command: SakuraScriptTrayBalloon,
        session: GhostSession?,
        player: SakuraScriptPlayer,
        balloon: BalloonDefinition?
    ) {
        guard let session else { return }
        func dispatch(_ eventID: String) {
            Task {
                guard let response = try? await session.handle(event: .shiori(
                    id: eventID,
                    references: [0: command.title, 1: command.text]
                )), !response.rawValue.isEmpty, let balloon else { return }
                player.play(response, balloon: balloon)
            }
        }
        menuBarBalloonController.show(
            command,
            onClick: { dispatch("OnTrayBalloonClick") },
            onTimeout: { dispatch("OnTrayBalloonTimeout") }
        )
    }

    private func matches(_ target: String, name: String, directory: URL) -> Bool {
        name.caseInsensitiveCompare(target) == .orderedSame
            || directory.lastPathComponent.caseInsensitiveCompare(target) == .orderedSame
    }

    private func handleOtherGhostTalk(
        target: String,
        script: String,
        excluding originID: URL?
    ) {
        let isAll = target.caseInsensitiveCompare("__SYSTEM_ALL_GHOST__") == .orderedSame || target == "*"
        if let currentGhost,
           currentGhost.id != originID,
           isAll || ghost(currentGhost, matches: target),
           let balloon
        {
            scriptPlayer.play(SakuraScript(rawValue: script), balloon: balloon)
        }
        for runtime in calledGhosts.values where runtime.ghost.id != originID
            && (isAll || ghost(runtime.ghost, matches: target))
        {
            runtime.play(SakuraScript(rawValue: script))
        }
    }

    private func handleOtherSurfaceChange(
        target: String,
        scope: Int,
        surfaceID: Int,
        excluding originID: URL?
    ) {
        let isAll = target.caseInsensitiveCompare("__SYSTEM_ALL_GHOST__") == .orderedSame || target == "*"
        if let currentGhost,
           currentGhost.id != originID,
           isAll || ghost(currentGhost, matches: target)
        {
            try? surfaceWindowController.changeSurface(scope: scope, to: surfaceID)
        }
        for runtime in calledGhosts.values where runtime.ghost.id != originID
            && (isAll || ghost(runtime.ghost, matches: target))
        {
            runtime.changeSurface(to: surfaceID, scope: scope)
        }
    }

    private func notifyOtherGhostsSurfaceChange(
        ghost: InstalledGhost,
        controller: SurfaceWindowController,
        scope: Int,
        previous: Int?,
        current: Int,
        excluding originID: URL
    ) {
        let size = controller.renderedImage(for: scope)?.size ?? .zero
        let references: [Int: String] = [
            0: ghost.name,
            1: ghost.characters.first(where: { $0.scope == 0 })?.name ?? ghost.name,
            2: String(scope),
            3: String(current),
            4: previous.map(String.init) ?? "",
            5: "0,0,\(Int(size.width)),\(Int(size.height))"
        ]
        Task {
            for (plugin, response) in await pluginRuntime.broadcast(event: "OnOtherSurfaceChange", references: references,
                                                                    matching: { $0.observesOtherSurfaceChange })
            {
                if let reply = await resolvePluginResponse(response, pluginID: plugin.id), let balloon {
                    scriptPlayer.play(reply, balloon: balloon)
                }
            }
        }
        if let currentGhost, currentGhost.id != originID,
           otherSurfaceChangeObservers.contains(currentGhost.id)
        {
            sendEvent(.shiori(id: "OnOtherSurfaceChange", references: references))
        }
        for runtime in calledGhosts.values where runtime.ghost.id != originID
            && otherSurfaceChangeObservers.contains(runtime.ghost.id)
        {
            runtime.send(.shiori(id: "OnOtherSurfaceChange", references: references))
        }
    }

    private func notifyOtherGhostsTalk(
        ghost: InstalledGhost,
        phase: SakuraScriptTalkPhase,
        script: SakuraScript,
        context: SakuraScriptPlaybackContext,
        excluding originID: URL
    ) {
        let expectedMode: SakuraScriptOtherGhostTalkMode = phase == .before ? .before : .after
        let joinedReferences = context.references.keys.max().map { maximum in
            (0 ... maximum).map { context.references[$0] ?? "" }.joined(separator: "\u{1}")
        } ?? ""
        let references: [Int: String] = [
            0: ghost.name,
            1: ghost.characters.first(where: { $0.scope == 0 })?.name ?? ghost.name,
            2: context.flags.joined(separator: ","),
            3: context.eventID ?? "",
            4: script.rawValue,
            5: joinedReferences
        ]
        let event = GhostEvent.shiori(id: "OnOtherGhostTalk", references: references)
        let before = phase == .before
        let originPlugin = context.pluginOrigin?.id
        Task {
            for (plugin, response) in await pluginRuntime.broadcast(event: "OnOtherGhostTalk", references: references,
                                                                    matching: { $0.observesOtherGhostTalk && $0.observesOtherGhostTalkBefore == before
                                                                        && $0.id.caseInsensitiveCompare(originPlugin ?? "") != .orderedSame
                                                                    })
            {
                if let reply = await resolvePluginResponse(response, pluginID: plugin.id), let balloon {
                    // Prevent a plugin from recursively observing its own reply.
                    scriptPlayer.play(reply, balloon: balloon)
                }
            }
        }
        if let currentGhost, currentGhost.id != originID,
           otherGhostTalkModes[currentGhost.id] == expectedMode
        {
            sendEvent(event)
        }
        for runtime in calledGhosts.values where runtime.ghost.id != originID
            && otherGhostTalkModes[runtime.ghost.id] == expectedMode
        {
            runtime.send(event)
        }
    }

    private func emptyRecycleBin(
        excluding originID: URL,
        characterName: String
    ) async -> [Int: String] {
        let before = recycleBinSampler.sample()
        let succeeded = await recycleBinSampler.empty()
        let after = recycleBinSampler.sample() ?? RecycleBinSnapshot(itemCount: 0, totalBytes: 0)
        var references = after.references(previous: before)
        references[4] = succeeded ? "1" : "0"
        references[5] = characterName
        previousRecycleBinSnapshot = after
        let event = GhostEvent.shiori(id: "OnRecycleBinEmptyFromOther", references: references)
        if currentGhost?.id != originID {
            sendEvent(event)
        }
        for runtime in calledGhosts.values where runtime.ghost.id != originID {
            runtime.send(event)
        }
        return references
    }

    private func checkMail(account requestedAccount: String?, session: GhostSession) async -> SakuraScript? {
        let configuredAccount = networkSettings.mailAccountName.trimmingCharacters(in: .whitespacesAndNewlines)
        let requested = requestedAccount?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveAccount = requested?.isEmpty == false ? requested! : configuredAccount
        _ = try? await session.handle(event: .shiori(id: "OnBIFFBegin", references: [2: effectiveAccount]))

        let host = networkSettings.mailHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = networkSettings.mailUser.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !effectiveAccount.isEmpty,
              effectiveAccount == configuredAccount,
              !host.isEmpty,
              !user.isEmpty,
              !networkSettings.mailPassword.isEmpty,
              let port = UInt16(exactly: networkSettings.mailPort)
        else {
            return try? await session.handle(event: .shiori(id: "OnBIFFFailure", references: [
                0: "メールアカウントが設定されていません。",
                2: effectiveAccount
            ]))
        }

        do {
            let result = try await POP3MailChecker.check(configuration: .init(
                accountName: effectiveAccount,
                host: host,
                port: port,
                user: user,
                password: networkSettings.mailPassword,
                usesTLS: networkSettings.mailUsesTLS
            ))
            let countKey = "network.mail.previousCount.\(effectiveAccount)"
            let previousCount = UserDefaults.standard.object(forKey: countKey) as? Int ?? result.messageCount
            let difference = max(0, result.messageCount - previousCount)
            UserDefaults.standard.set(result.messageCount, forKey: countKey)
            let references = [
                0: String(result.messageCount), 1: String(result.totalBytes),
                2: effectiveAccount, 3: String(difference),
                4: result.topResult, 5: "", 6: "", 7: result.senderAndSubject
            ]
            let completion = try? await session.handle(event: .shiori(
                id: "OnBIFFComplete",
                references: references
            ))
            if completion?.rawValue.isEmpty != false, difference > 0 {
                return try? await session.handle(event: .shiori(id: "OnBIFF2Complete", references: [
                    0: String(result.messageCount), 1: String(result.totalBytes),
                    2: effectiveAccount, 3: result.topResult
                ]))
            }
            return completion
        } catch {
            let reason = (error as? URLError)?.code == .timedOut ? "timeout"
                : (error as NSError).domain == "POP3" ? "kick" : "defect"
            return try? await session.handle(event: .shiori(id: "OnBIFFFailure", references: [
                0: reason,
                2: effectiveAccount
            ]))
        }
    }

    private func selectRectangleEvent(
        scope: Int,
        enabled: Bool,
        originID: URL
    ) async -> GhostEvent? {
        let baseReferences = [0: String(scope), 1: "rect"]
        if enabled {
            screenSelectionController.onMouseDown = { point in
                send(.shiori(id: "OnSelectModeMouseDown", references: [
                    0: String(scope), 1: "rect", 2: "\(Int(point.x)),\(Int(point.y))"
                ]), to: originID)
            }
            screenSelectionController.onMouseUp = { point in
                send(.shiori(id: "OnSelectModeMouseUp", references: [
                    0: String(scope), 1: "rect", 2: "\(Int(point.x)),\(Int(point.y))"
                ]), to: originID)
            }
            screenSelectionController.onCancel = {
                send(.shiori(id: "OnSelectModeCancel", references: baseReferences), to: originID)
            }
            screenSelectionController.begin()
            return .shiori(id: "OnSelectModeBegin", references: baseReferences)
        }
        guard let rectangle = screenSelectionController.finish() else {
            return .shiori(id: "OnSelectModeCancel", references: baseReferences)
        }
        return .shiori(id: "OnSelectModeComplete", references: [
            0: String(scope),
            1: "rect",
            2: [rectangle.minX, rectangle.minY, rectangle.maxX, rectangle.maxY]
                .map { String(Int($0)) }.joined(separator: ",")
        ])
    }

    private func send(_ event: GhostEvent, to ghostID: URL) {
        if currentGhost?.id == ghostID {
            sendEvent(event)
        } else {
            calledGhosts[ghostID]?.send(event)
        }
    }

    private func handleOtherEvent(
        target: String,
        id: String,
        arguments: [String],
        reflectsResponse: Bool,
        excluding originID: URL
    ) async {
        let isAll = target.caseInsensitiveCompare("__SYSTEM_ALL_GHOST__") == .orderedSame || target == "*"
        let references = Dictionary(uniqueKeysWithValues: arguments.enumerated().map {
            ($0.offset, $0.element)
        })
        var failureReason: String?
        var foundTarget = false
        if let currentGhost,
           currentGhost.id != originID,
           isAll || ghost(currentGhost, matches: target)
        {
            foundTarget = true
            if let session,
               let response = try? await session.handle(event: .shiori(id: id, references: references))
            {
                if reflectsResponse, !response.rawValue.isEmpty, let balloon {
                    scriptPlayer.play(response, balloon: balloon)
                }
            } else if reflectsResponse {
                failureReason = "204"
            }
        }
        for runtime in calledGhosts.values where runtime.ghost.id != originID
            && (isAll || ghost(runtime.ghost, matches: target))
        {
            foundTarget = true
            let handled = await runtime.handleExternalEvent(
                id: id,
                arguments: arguments,
                reflectsResponse: reflectsResponse
            )
            if !handled {
                failureReason = "204"
            }
        }
        if !foundTarget {
            failureReason = "notfound"
        }
        if let failureReason {
            await sendOtherEventFailure(
                to: originID,
                target: target,
                eventID: id,
                arguments: arguments,
                reflectsResponse: reflectsResponse,
                reason: failureReason
            )
        }
    }

    private func sendOtherEventFailure(
        to originID: URL,
        target: String,
        eventID: String,
        arguments: [String],
        reflectsResponse: Bool,
        reason: String
    ) async {
        let event = SHIORIEventFactory.otherEventFailure(
            target: target,
            eventID: eventID,
            arguments: arguments,
            reflectsResponse: reflectsResponse,
            reason: reason
        )
        if currentGhost?.id == originID,
           let session,
           let response = try? await session.handle(event: event),
           !response.rawValue.isEmpty,
           let balloon
        {
            scriptPlayer.play(response, balloon: balloon)
        } else if let runtime = calledGhosts[originID] {
            await runtime.handleExternalEvent(
                id: reflectsResponse ? "OnRaiseOtherFailure" : "OnNotifyOtherFailure",
                arguments: [reason, target, eventID] + arguments,
                reflectsResponse: true
            )
        }
    }

    private func ghostReadme(_ ghost: InstalledGhost) -> ReadmeDocument? {
        ReadmeResolver().resolve(
            contentDirectory: ghost.rootDirectory,
            descriptorURL: ghost.rootDirectory.appending(path: "ghost/master/descript.txt")
        )
    }

    private func menuGhost(for target: GhostContextMenuTarget) -> InstalledGhost? {
        switch target {
        case .primary:
            currentGhost
        case let .called(runtime):
            runtime.ghost
        }
    }

    private func menuShell(for target: GhostContextMenuTarget) -> InstalledShell? {
        switch target {
        case .primary:
            selectedShell
        case let .called(runtime):
            runtime.shell
        }
    }

    private func menuBalloon(for target: GhostContextMenuTarget) -> BalloonDefinition? {
        switch target {
        case .primary:
            balloon
        case let .called(runtime):
            runtime.balloon
        }
    }

    private func readmeMenuItems(for target: GhostContextMenuTarget) -> [SurfaceContextMenuItem] {
        var items: [SurfaceContextMenuItem] = []
        if let ghost = menuGhost(for: target), let document = ghostReadme(ghost) {
            items.append(.action(title: ghost.name, handler: { NSWorkspace.shared.open(document.url) }))
        }
        if let shell = menuShell(for: target),
           let document = ReadmeResolver().resolve(
               contentDirectory: shell.directory,
               descriptorURL: shell.directory.appending(path: "descript.txt")
           )
        {
            items.append(.action(title: shell.name, handler: { NSWorkspace.shared.open(document.url) }))
        }
        if let balloon = menuBalloon(for: target),
           let document = ReadmeResolver().resolve(
               contentDirectory: balloon.directory,
               descriptorURL: balloon.directory.appending(path: "descript.txt")
           )
        {
            items.append(.action(title: balloon.name, handler: { NSWorkspace.shared.open(document.url) }))
        }
        return items
    }

    private func contextMenuItems(
        for target: GhostContextMenuTarget,
        scope: Int
    ) -> [SurfaceContextMenuItem] {
        var items: [SurfaceContextMenuItem] = []
        items.append(contentsOf: siteMenuItems(for: target, scope: scope))
        if case .primary = target {
            items.append(networkUpdateMenu())
        }
        items.append(uninstallMenu(for: target))
        if case .primary = target {
            items.append(contentsOf: [headlineMenu(), pluginMenu(), shellScaleMenu()])
        }
        items.append(functionMenu(for: target))
        items.append(settingsMenu(for: target))
        items.append(.separator)
        if case .primary = target {
            items.append(ghostSwitchMenu())
            if !cachedCalledGhosts.isEmpty {
                items.append(.submenu(
                    title: "休止中のゴースト",
                    items: cachedCalledGhosts.values.sorted { $0.ghost.name < $1.ghost.name }.map { runtime in
                        .action(title: runtime.ghost.name, handler: { restoreCalledGhost(runtime) })
                    }
                ))
            }
        }
        items.append(callGhostMenu())
        items.append(shellMenu(for: target))
        let surfaceController = switch target {
        case .primary: surfaceWindowController
        case let .called(runtime): runtime.surfaceController
        }
        if let dressup = surfaceController.dressupContextMenuItem(title: String(localized: "着せ替え")) {
            items.append(dressup)
        }
        items.append(balloonMenu(for: target))
        if case .primary = target {
            items.append(recentContentMenu())
        }
        items.append(informationMenu(for: target))
        items.append(languageMenu())
        items.append(.separator)
        if case let .called(runtime) = target {
            items.append(.action(title: "休止", handler: { suspendCalledGhost(runtime) }))
        }
        items.append(closeGhostMenuItem(for: target, scope: scope))
        items.append(.action(
            title: String(localized: "すべて終了"),
            handler: {
                applicationDelegate.terminate(menuScope: scope, windowScope: scope)
            }
        ))
        return items
    }

    private func siteMenuItems(
        for target: GhostContextMenuTarget,
        scope: Int
    ) -> [SurfaceContextMenuItem] {
        guard let ghost = menuGhost(for: target), let resources = siteMenuResources[ghost.id] else { return [] }
        var items: [SurfaceContextMenuItem] = []
        if !resources.recommendations.isEmpty {
            items.append(siteMenu(
                title: resources.recommendationTitle ?? String(localized: "おすすめ"),
                entries: resources.recommendations,
                kind: "recommend",
                scope: scope,
                target: target
            ))
        }
        if case .primary = target, !resources.portals.isEmpty {
            items.append(siteMenu(
                title: resources.portalTitle ?? String(localized: "ポータルサイト"),
                entries: resources.portals,
                kind: "portal",
                scope: scope,
                target: target
            ))
        }
        return items
    }

    private func siteMenu(
        title: String,
        entries: [GhostSiteMenuEntry],
        kind: String,
        scope: Int,
        target: GhostContextMenuTarget
    ) -> SurfaceContextMenuItem {
        .submenu(
            title: title,
            items: entries.enumerated().map { index, entry in
                .action(
                    title: entry.title,
                    handler: {
                        activate(entry, kind: kind, scope: scope, index: index, target: target)
                    }
                )
            }
        )
    }

    private func activate(
        _ entry: GhostSiteMenuEntry,
        kind: String,
        scope: Int,
        index: Int,
        target: GhostContextMenuTarget
    ) {
        let directScript: String?
        if entry.target.lowercased().hasPrefix("script:") {
            directScript = String(entry.target.dropFirst("script:".count))
        } else {
            directScript = nil
            if let url = URL(string: entry.target), isWebURL(url) {
                NSWorkspace.shared.open(url)
            }
        }
        let event = SHIORIEventFactory.recommendsiteChoice(
            title: entry.title,
            target: entry.target,
            banner: entry.banner,
            kind: kind,
            scope: scope,
            index: index
        )
        Task {
            do {
                switch target {
                case .primary:
                    guard let session, let balloon else { return }
                    let response = try await session.response(for: event)
                    if let script = response?.script {
                        await scriptPlayer.playAndWait(script, balloon: balloon)
                    }
                    if let directScript, !directScript.isEmpty {
                        await scriptPlayer.playAndWait(SakuraScript(rawValue: directScript), balloon: balloon)
                    }
                    if !entry.selectionScript.isEmpty {
                        scriptPlayer.play(SakuraScript(rawValue: entry.selectionScript), balloon: balloon)
                    }
                case let .called(runtime):
                    let response = try await runtime.eventDelivery.response(for: event)
                    if let script = response?.script {
                        await runtime.player.playAndWait(script, balloon: runtime.balloon)
                    }
                    if let directScript, !directScript.isEmpty {
                        await runtime.player.playAndWait(
                            SakuraScript(rawValue: directScript),
                            balloon: runtime.balloon
                        )
                    }
                    if !entry.selectionScript.isEmpty {
                        runtime.player.play(
                            SakuraScript(rawValue: entry.selectionScript),
                            balloon: runtime.balloon
                        )
                    }
                }
            } catch {
                showError(error.localizedDescription)
            }
        }
    }

    private func loadSiteMenuResources(from session: GhostSession) async -> GhostSiteMenuResources {
        let recommendations = await shioriResource("sakura.recommendsites", from: session)
        let portals = await shioriResource("sakura.portalsites", from: session)
        let recommendationTitle = await shioriResource("sakura.recommendbuttoncaption", from: session)
        let portalTitle = await shioriResource("sakura.portalbuttoncaption", from: session)
        return GhostSiteMenuResources(
            recommendations: siteMenuParser.parse(recommendations),
            portals: siteMenuParser.parse(portals),
            recommendationTitle: recommendationTitle,
            portalTitle: portalTitle
        )
    }

    private func shioriResource(_ id: String, from session: GhostSession) async -> String? {
        guard let response = try? await session.response(for: .shiori(id: id, references: [:])),
              let value = response.script?.rawValue
        else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func refreshMenuAppearanceResources(ghostID: URL, session: GhostSession) async {
        var values: [String: String] = [:]
        for key in SurfaceMenuAppearance.resourceKeys {
            if let value = await shioriResource(key, from: session) {
                values[key] = value
            }
        }
        guard runningPluginTargets().contains(where: { $0.ghost.id == ghostID && $0.session === session }) else { return }
        menuAppearanceResources[ghostID] = values
    }

    private func contextMenuAppearance(for target: GhostContextMenuTarget) -> SurfaceMenuAppearance? {
        guard networkSettings.contextMenuMode == .automatic,
              let shell = menuShell(for: target), let ghost = menuGhost(for: target) else { return nil }
        let values = (try? DescriptParser().parse(contentsOf: shell.directory.appending(path: "descript.txt"))) ?? [:]
        return SurfaceMenuAppearance(shellDirectory: shell.directory, shellValues: values, ghostDirectory: ghost.rootDirectory.appending(path: "ghost/master"),
                                     overrides: menuAppearanceResources[ghost.id] ?? [:])
    }

    private func configureContextMenu() {
        refreshContentExplorer()
        surfaceWindowController.onUserDressupChange = { changes in
            Task {
                if let response = await scriptPlayer.notifyDressupChanges(changes, source: "user"), let balloon {
                    scriptPlayer.play(response, balloon: balloon)
                }
            }
        }
        surfaceWindowController.contextMenuAppearance = { contextMenuAppearance(for: .primary) }
        surfaceWindowController.prepareContextMenu = {
            guard networkSettings.contextMenuMode == .automatic, let currentGhost, let session else { return }
            await refreshMenuAppearanceResources(ghostID: currentGhost.id, session: session)
        }
        surfaceWindowController.contextMenuItems = { scope in
            contextMenuItems(for: .primary, scope: scope)
        }
        for runtime in calledGhosts.values {
            runtime.surfaceController.contextMenuAppearance = { [weak runtime] in
                guard let runtime else { return nil }
                return contextMenuAppearance(for: .called(runtime))
            }
            runtime.surfaceController.prepareContextMenu = { [weak runtime] in
                guard networkSettings.contextMenuMode == .automatic, let runtime else { return }
                await refreshMenuAppearanceResources(ghostID: runtime.ghost.id, session: runtime.session)
            }
            runtime.contextMenuItems = { scope in
                contextMenuItems(for: .called(runtime), scope: scope)
            }
        }
    }

    private func uninstallMenu(for target: GhostContextMenuTarget) -> SurfaceContextMenuItem {
        let ghost = menuGhost(for: target)
        let canRemove = ghost.flatMap {
            removableContentContainer(for: $0.rootDirectory, kind: .ghost)
        } != nil
        return .action(
            title: String(localized: "アンインストール"),
            isEnabled: canRemove && !isTransitioningGhost,
            handler: {
                switch target {
                case .primary:
                    requestSelfVanish(calledRuntime: nil, replacement: nil, asksConfirmation: true)
                case let .called(runtime):
                    requestSelfVanish(calledRuntime: runtime, replacement: nil, asksConfirmation: true)
                }
            }
        )
    }

    private func networkUpdateMenu() -> SurfaceContextMenuItem {
        .submenu(
            title: String(localized: "ネットワーク更新"),
            items: [
                .action(
                    title: String(localized: "ゴーストを更新"),
                    isEnabled: currentGhost != nil && session != nil && !isUpdatingContent,
                    handler: { Task { await updateCurrentGhost() } }
                ),
                .action(
                    title: String(localized: "バルーンを更新"),
                    isEnabled: balloon != nil && !isUpdatingContent,
                    handler: { Task { await updateCurrentBalloon() } }
                )
            ]
        )
    }

    private func headlineMenu() -> SurfaceContextMenuItem {
        let contentItems = contentSourceMenuItems(
            installedHeadlines,
            kind: .headline,
            directory: \.id
        ) { headline in
            .action(
                title: headline.name,
                isEnabled: canActivate(headline),
                handler: { activate(headline) }
            )
        }
        return .submenu(
            title: String(localized: "RSS / ヘッドライン"),
            items: contentItems
                + (contentItems.isEmpty ? [] : [.separator])
                + [.action(title: String(localized: "URLを指定して取得…"), handler: showRSSInput)]
        )
    }

    private func pluginMenu() -> SurfaceContextMenuItem {
        .submenu(
            title: String(localized: "プラグイン"),
            items: contentSourceMenuItems(
                installedPlugins,
                kind: .plugin,
                directory: \.directory
            ) { plugin in
                .submenu(title: plugin.name, items: pluginMenuItems(for: plugin))
            }
        )
    }

    private func pluginMenuItems(for plugin: InstalledPlugin) -> [SurfaceContextMenuItem] {
        let needsApproval = needsPluginApproval(plugin)
        var items: [SurfaceContextMenuItem] = [
            .action(
                title: needsApproval ? String(localized: "Windows版を許可して使う") : String(localized: "実行"),
                isEnabled: canActivate(plugin),
                handler: { activate(plugin) }
            )
        ]
        if !needsApproval, !ContentRoot.isWindowsPluginApproved(plugin),
           ContentRoot.windowsPluginCandidate(for: plugin) != nil
        {
            items.append(.action(title: String(localized: "Windows版を許可して使う"), handler: {
                activate(plugin, requestWindows: true)
            }))
        }
        if let readmeURL = plugin.readmeURL {
            items.append(.action(title: "README", handler: { NSWorkspace.shared.open(readmeURL) }))
        }
        if plugin.homeURL != nil {
            items.append(.action(
                title: String(localized: "ネットワーク更新"),
                isEnabled: !isUpdatingContent,
                handler: { Task { await update(plugin: plugin) } }
            ))
        }
        return items
    }

    private func pluginMenuReferences() -> [String] {
        guard let currentGhost else { return [] }
        let references = pluginGhostReferences(for: currentGhost)
        return (0 ... 4).map { references[$0] ?? "" }
    }

    private func pluginGhostReferences(for ghost: InstalledGhost) -> [Int: String] {
        [
            0: surfaceWindowController.windowNumbers.map(String.init).joined(separator: "\u{1}"),
            1: ghost.name,
            2: selectedShell?.name ?? "",
            3: ghost.id.absoluteString,
            4: ghost.rootDirectory.path
        ]
    }

    private func shellScaleMenu() -> SurfaceContextMenuItem {
        .submenu(
            title: String(localized: "シェル倍率"),
            items: [25, 50, 75, 100, 125, 150, 200].map { percent in
                .action(
                    title: "\(percent)%",
                    isSelected: networkSettings.shellScalePercent == percent,
                    isEnabled: currentGhost != nil,
                    handler: { networkSettings.shellScalePercent = percent }
                )
            }
        )
    }

    private func canActivate(_ plugin: InstalledPlugin) -> Bool {
        switch plugin.runtime {
        case .nativeSHIORI, .dynamicLibrary:
            true
        case .windowsDLL:
            ContentRoot.isWindowsPluginApproved(plugin) || ContentRoot.windowsPluginConfiguration(for: plugin) != nil ||
                ContentRoot.windowsPluginCandidate(for: plugin) != nil
        case .unavailable:
            false
        }
    }

    private func approveWindowsShiori(_ id: String) throws -> Bool {
        func candidate() throws -> WindowsDLLApproval {
            guard let ghost = model.ghosts.first(where: { $0.id.path == id }),
                  try GhostShioriSelectionStore().selection(for: ghost.id) == nil,
                  let grant = ContentRoot.windowsShioriCandidate(for: ghost)
            else { throw AppError.unsupportedShiori(nil) }
            return grant
        }
        let grant = try candidate()
        guard WindowsDLLApprovalView.confirm(grant) else { return false }
        guard try candidate() == grant else { throw AppError.unsupportedShiori(grant.path) }
        var approvals = ContentRoot.windowsDLLApprovals
        approvals.allow([grant])
        try UserDefaults.standard.set(approvals.encoded(), forKey: WindowsDLLApprovals.preferenceKey)
        winePreferredGhostIDs.remove(URL(fileURLWithPath: id).standardizedFileURL)
        return true
    }

    private func showSHIORIDiagnostics(for target: GhostContextMenuTarget) {
        shioriDiagnosticsController?.close()
        let controller = SHIORIDiagnosticsWindowController(
            targets: shioriDiagnosticTargets(), selectedID: menuGhost(for: target)?.id.path,
            saveSelection: { id, path, kind in
                guard let ghost = model.ghosts.first(where: { $0.id.path == id }) else { return }
                try GhostShioriSelectionStore().set(path.map { GhostShioriSelection(modulePath: $0, kindID: kind) }, for: ghost.id)
            },
            approveWindows: approveWindowsShiori,
            reloadSelection: { id in
                if let runtime = calledGhosts.values.first(where: { $0.ghost.id.path == id }) {
                    await reloadScriptComponents(calledRuntime: runtime)
                } else if currentGhost?.id.path == id {
                    await reloadScriptComponents()
                }
            },
            refresh: {
                if let client = ModuleCatalogConfiguration.client {
                    diagnosticModuleCatalog = try? await client.fetch()
                }
                return shioriDiagnosticTargets()
            }
        )
        shioriDiagnosticsController = controller
        controller.showWindow(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    private static func windowsDLLGuidance(_ detail: String) -> String {
        if detail.contains("SAORI ") {
            return String(localized: "栞からSAORIまたは依存DLLを読み込めませんでした。DLLの許可、栞と同じビット数か、必要な機能が利用できるかを確認してください。")
        }
        if detail.contains("unsupported Windows dependency") {
            return String(localized: "同梱ホストが対応していない依存DLLが必要です。macOS版の栞またはWineを選んでください。")
        }
        if detail.contains("helper exited") {
            return String(localized: "設定の「SHIORI」で栞を再読み込みしてください。")
        }
        if detail.contains("state") {
            return String(localized: "栞の保存データとバックアップを確認してください。")
        }
        if detail.contains("limit") || detail.contains("timed out") {
            return String(localized: "処理時間またはメモリの上限に達しました。栞を再読み込みし、繰り返す場合は別の方式を選んでください。")
        }
        return String(localized: "付属のDLLや必要な機能を確認し、利用できる場合はmacOS版またはWineを選んでください。")
    }

    private func shioriDiagnosticTargets() -> [SHIORIDiagnosticTarget] {
        model.ghosts.map { ghost in
            let master = ghost.rootDirectory.appending(path: "ghost/master")
            let descriptor = ShioriCatalog.identify(
                masterDirectory: master, declaredModuleFilename: ghost.shioriFilename,
                macOSModuleFilename: ghost.shioriMacOSFilename
            )
            var module: URL?
            let approved = ContentRoot.shioriModuleURL(for: ghost).map {
                emulatedDLLSettings?.isConfiguredShiori($0, masterDirectory: master) == true
            } ?? false
            if ghost.shioriMacOSFilename != nil || winePreferredGhostIDs.contains(ghost.id.standardizedFileURL) || approved {
                module = ContentRoot.shioriModuleURL(for: ghost)
            } else if let kind = ConventionalShioriKind(shioriFilename: ghost.shioriFilename) ?? descriptor.flatMap(ConventionalShioriKind.init(descriptor:)),
                      let resolved = try? UtataneModuleResolver(allowsFallback: networkSettings.allowsShioriFallback).moduleURL(for: kind, masterDirectoryURL: master, declaredModuleFilename: ghost.shioriFilename)
            {
                module = resolved
            } else if descriptor?.execution == .bundledNativeModule || descriptor?.id == "kagari" {
                let resolver = POSIXShioriModuleResolver()
                if let kind = resolver.kind(for: master) {
                    module = resolver.moduleURL(for: kind, masterDirectoryURL: master)
                }
            } else if descriptor?.execution == .dynamicLibrary || descriptor?.execution == .windowsDLL {
                if let filename = ghost.shioriFilename?.replacingOccurrences(of: "\\", with: "/"), !filename.hasPrefix("/") {
                    let url = master.appending(path: filename).standardizedFileURL
                    if url.path.hasPrefix(master.standardizedFileURL.path + "/") {
                        module = ContentRoot.localNativeShioriModuleURL(for: ghost) ?? url
                    }
                }
            }
            var userSelection: GhostShioriSelection?
            var selectionError = ""
            do {
                userSelection = try GhostShioriSelectionStore().selection(for: ghost.id)
                if let userSelection {
                    module = URL(fileURLWithPath: userSelection.modulePath)
                }
            } catch { selectionError = "Selection error: \(error.localizedDescription)" }
            let sharedResolver = UtataneModuleResolver(environment: [:], allowsFallback: false)
            let choices = ConventionalShioriKind.allCases.compactMap { kind -> SHIORIModuleChoice? in
                guard let url = try? sharedResolver.moduleURL(for: kind) else { return nil }
                return SHIORIModuleChoice(path: url.path, kind: kind.rawValue)
            }
            var additionalInspection: (@Sendable () -> String)?
            if userSelection?.kind == .dnproxy || (userSelection == nil && descriptor?.id.rawValue == "dnproxy"),
               userSelection != nil || !winePreferredGhostIDs.contains(ghost.id.standardizedFileURL),
               module.flatMap({ ConventionalShioriKind(libraryFilename: $0.lastPathComponent) }).map({ $0 == .dnproxy }) ?? true
            {
                let selectedModule = module
                additionalInspection = { DNProxyPreflight().inspect(directoryURL: master, moduleURL: selectedModule).report }
            }
            if descriptor?.id.rawValue == "rishu" || ghost.shioriFilename?.lowercased().hasSuffix("rishu_proxy.dll") == true {
                let other = additionalInspection
                let prefix = userSelection == nil ? "" : "配布時の里珠設定（現在は別の栞を手動選択中）\n"
                additionalInspection = {
                    [other?(), prefix + RishuSession.diagnostic(directory: master)].compactMap(\.self).joined(separator: "\n")
                }
            }
            var guidance = [String]()
            let requirements = ghostModuleDiagnosticReport(for: ghost, library: module, guidance: &guidance)
            if let result = shioriInitializationResults[ghost.id], !result.succeeded,
               result.report.contains("Windows") || result.report.contains("guest ") || result.report.contains("SAORI ")
            {
                guidance.insert(Self.windowsDLLGuidance(result.report), at: 0)
            }
            if !selectionError.isEmpty {
                guidance.insert(String(localized: "保存した栞の設定を読み取れません。「自動選択に戻す」で設定を解除できます。"), at: 0)
            }
            if guidance.isEmpty, shioriInitializationResults[ghost.id]?.succeeded == false {
                guidance.append(String(localized: "前回の読み込みに失敗しました。下のエラーと選択先を確認し、修正後に「SHIORIを再読み込み」を押してください。"))
            }
            return SHIORIDiagnosticTarget(
                id: ghost.id.path, name: ghost.name, selectedFilename: ghost.shioriFilename,
                macOSOverride: ghost.shioriMacOSFilename, moduleURL: module,
                runtimeResult: selectionError + (shioriInitializationResults[ghost.id]?.report ?? "No startup attempt in this app session."),
                selectionPath: userSelection?.modulePath, selectionKind: userSelection?.kind?.rawValue,
                canApproveWindows: !approved && selectionError.isEmpty && userSelection == nil && ContentRoot.windowsShioriCandidate(for: ghost) != nil,
                availableModules: choices, kindIDs: ConventionalShioriKind.allCases.map(\.rawValue),
                moduleRequirementsReport: requirements, guidance: guidance,
                additionalInspection: additionalInspection
            )
        }
    }

    private func ghostModuleDiagnosticReport(for ghost: InstalledGhost, library: URL?, guidance: inout [String]) -> String {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "Utatane")
        let master = ghost.rootDirectory.appending(path: "ghost/master")
        var lines = ["SHIORI / SAORI requirements:"]
        if let message = ghost.legacyDiagnostic {
            guidance.append(String(localized: "旧形式の可能性があります。元のNARを検査してください。SHIORI/1.xは判別のみです。"))
            lines.append(message)
        }
        do { _ = try GhostModuleDeclaration.read(from: master) }
        catch { lines.append("ERROR: Invalid or unreadable utatane-modules.json: \(error)") }
        let hasSelection = (try? GhostShioriSelectionStore().selection(for: ghost.id)) != nil
        let pending = ContentRoot.moduleRequirements.unresolved(for: ghost, applicationSupportURL: support, catalog: diagnosticModuleCatalog)
            .filter { !hasSelection || $0.kind.lowercased() != "shiori" }
        let plan = diagnosticModuleCatalog.map { ModuleInstallPlan(moduleIDs: pending.map(\.id), catalog: $0, inventory: .init(applicationSupportURL: support), requiredKinds: Dictionary(pending.map { ($0.id, $0.kind) }, uniquingKeysWith: { first, _ in first })) }
        if let plan, !plan.moduleIDs.isEmpty {
            guidance.append(String(localized: "モジュールカタログで導入後、ゴーストを再読み込みしてください。") + " " + plan.moduleIDs.joined(separator: ", "))
        }
        if !pending.isEmpty, plan == nil {
            guidance.append(String(localized: "不足候補があります。「再診断」でカタログの掲載状況を確認してください。"))
        }
        for requirement in pending {
            let resolution = plan?.moduleIDs.contains(requirement.id) == true ? String(localized: "まとめて導入できる")
                : moduleRequirementReason(plan?.unavailable.first { $0.id == requirement.id }?.reason)
            if let plan, !plan.moduleIDs.contains(requirement.id) {
                guidance.append(requirement.displayName + " — " + resolution + " " + String(localized: "配布元の導入手順を確認してください。"))
            }
            let wine = requirement.sourceDLLURL.flatMap { ContentRoot.windowsDLLConfiguration(for: $0) } == nil ? "" : " / Wine configured"
            lines.append("\(requirement.kind) \(requirement.displayName): \(resolution)\(wine)")
            if let source = requirement.sourceDLLURL {
                lines.append("  declared: \(source.path)")
            }
        }
        if pending.isEmpty {
            lines.append("No missing modules detected from declarations / known bundled DLLs. Dynamic dictionary calls and arbitrary helper DLLs are not inferred.")
        }
        let inventory = ModuleCatalogInventory(applicationSupportURL: support)
        if let library {
            if let required = inventory.internalSaoriUpdateRequired(libraryURL: library) {
                lines.append("UPDATE: internal SAORI requires \(required.moduleID) \(required.label) or later.")
            }
            if let required = inventory.saoriDiagnosticsUpdateRequired(libraryURL: library) {
                lines.append("UPDATE: ordinary SAORI tracing requires \(required.moduleID) \(required.label) or later. Basic calls remain available.")
            }
        }
        lines.append("Catalog: " + (diagnosticModuleCatalog == nil ? "not checked in this app session" : "signature verified in this app session"))
        lines.append("Install / retry: switch to this ghost, or open the module catalog. Native macOS SAORI uses dylib. Windows DLLs can use the bundled helper with explicit approval or a configured Wine host.")
        return lines.joined(separator: "\n")
    }

    private func showLayoutPresets() {
        layoutPresetController?.close()
        let controller = LayoutPresetWindowController(
            store: layoutPresetStore, canCapture: session != nil && !isTransitioningGhost && !isRestoringLayoutPreset,
            capture: captureLayoutPreset,
            restore: { preset in
                layoutPresetController?.close()
                Task {
                    do { try await restoreLayoutPreset(preset) }
                    catch { showError(error.localizedDescription) }
                }
            }
        )
        layoutPresetController = controller
        controller.showWindow(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    private func captureLayoutPreset(_ name: String, replacing id: UUID?) {
        guard let currentGhost, let selectedShell, let balloon, session != nil,
              !isTransitioningGhost, !isRestoringLayoutPreset
        else { return }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        var ghosts = [LayoutPresetGhost(
            ghostPath: currentGhost.id.path, shellPath: selectedShell.directory.path, balloonPath: balloon.directory.path,
            positions: surfaceWindowController.layoutPresetPositions,
            balloonPositions: balloonWindowController.layoutPresetPositions,
            stageFrame: mainPresentationSession.layoutPresetStageFrame
        )]
        ghosts += calledGhosts.values.sorted { $0.ghost.id.path < $1.ghost.id.path }.map { runtime in
            LayoutPresetGhost(
                ghostPath: runtime.ghost.id.path, shellPath: runtime.shell.directory.path, balloonPath: runtime.balloon.directory.path,
                positions: runtime.surfaceController.layoutPresetPositions,
                balloonPositions: runtime.balloonController.layoutPresetPositions,
                stageFrame: runtime.layoutPresetStageFrame
            )
        }
        layoutPresetStore.save(LayoutPreset(
            id: id ?? UUID(), name: name, ghosts: ghosts, windowMode: networkSettings.windowMode.rawValue,
            shellPercent: networkSettings.shellScalePercent, balloonPercent: networkSettings.balloonScalePercent,
            textPercent: networkSettings.balloonTextScalePercent, linksBalloonScale: networkSettings.linksBalloonScale,
            automaticallyFitsLargeSurfaces: networkSettings.automaticallyFitsLargeSurfaces
        ))
        configureContextMenu()
    }

    private func restoreLayoutPreset(_ preset: LayoutPreset) async throws {
        guard !isRestoringLayoutPreset, !isTransitioningGhost, !isClosingCurrentGhost else { return }
        guard let mode = GhostWindowMode(rawValue: preset.windowMode), !preset.ghosts.isEmpty else {
            throw AppError.missingResource("layout preset")
        }
        // Resolve every asset before closing or modifying the current set of ghosts.
        let resolved = try preset.ghosts.map { entry -> (LayoutPresetGhost, InstalledGhost, InstalledShell, BalloonDefinition) in
            guard let ghost = model.ghosts.first(where: { $0.id.path == entry.ghostPath }),
                  let shell = ghost.shells.first(where: { $0.directory.path == entry.shellPath }),
                  let balloon = installedBalloons.first(where: { $0.directory.path == entry.balloonPath })
            else { throw AppError.missingResource(entry.ghostPath + " / " + entry.shellPath + " / " + entry.balloonPath) }
            _ = try shellLoader.load(from: shell.directory)
            guard FileManager.default.fileExists(atPath: balloon.directory.path) else { throw AppError.missingResource(entry.balloonPath) }
            return (entry, ghost, shell, balloon)
        }
        guard Set(resolved.map(\.1.id)).count == resolved.count else { throw AppError.missingResource("duplicate ghost in layout preset") }
        isRestoringLayoutPreset = true
        defer { isRestoringLayoutPreset = false; configureContextMenu() }
        let token = statusWindowController.show("「\(preset.name)」の配置を復元中…")
        defer { statusWindowController.hide(token: token) }
        for runtime in Array(calledGhosts.values) {
            calledGhosts.removeValue(forKey: runtime.ghost.id)
            shioriActive.remove(runtime.ghost.id)
            refreshFMO()
            _ = await runtime.stop()
        }
        for runtime in Array(cachedCalledGhosts.values) {
            cachedCalledGhosts.removeValue(forKey: runtime.ghost.id)
            shioriActive.remove(runtime.ghost.id)
            _ = await runtime.stop()
        }
        networkSettings.windowMode = mode
        presentationCoordinator.setMode(mode)
        for (_, ghost, shell, balloon) in resolved {
            selectionStore.setShellDirectoryName(shell.directory.lastPathComponent, for: ghost.id)
            selectionStore.setBalloonDirectoryName(balloon.directory.lastPathComponent, for: ghost.id)
        }
        let primary = resolved[0]
        selectedGhostID = primary.1.id
        await transition(to: primary.1, forceReload: currentGhost?.id == primary.1.id)
        guard currentGhost?.id == primary.1.id, session != nil else { throw AppError.missingResource(primary.1.name) }
        // activateGhost loads per-ghost settings, so restore the captured scales afterwards.
        networkSettings.shellScalePercent = preset.shellPercent
        networkSettings.balloonScalePercent = preset.balloonPercent
        networkSettings.balloonTextScalePercent = preset.textPercent
        networkSettings.linksBalloonScale = preset.linksBalloonScale
        networkSettings.automaticallyFitsLargeSurfaces = preset.automaticallyFitsLargeSurfaces
        configureDisplay()
        mainPresentationSession.restoreLayoutPresetStageFrame(primary.0.stageFrame)
        surfaceWindowController.restoreLayoutPresetPositions(primary.0.positions)
        balloonWindowController.restoreLayoutPresetPositions(primary.0.balloonPositions)
        for (entry, ghost, _, _) in resolved.dropFirst() {
            try await startCalledGhost(ghost)
            calledGhosts[ghost.id]?.restoreLayoutPreset(entry)
        }
        AppLogStore.shared.info("配置プリセットを復元しました", category: "Layout", details: preset.name)
    }

    private func functionMenu(for target: GhostContextMenuTarget) -> SurfaceContextMenuItem {
        var items: [SurfaceContextMenuItem] = [
            .action(title: "使ってるぞグラフ", handler: { usageWindowController.show(ghosts: model.ghosts) }),
            .action(title: String(localized: "カレンダー"), handler: { calendarWindowController.showCalendar() }),
            .action(title: String(localized: "IP Messenger"), handler: { ipMessengerWindowController.showMessenger() }),
            .action(title: String(localized: "エクスプローラ"), handler: { showContentExplorer() }),
            .action(title: String(localized: "発話履歴"), handler: {
                switch target {
                case .primary: showSpeechHistory()
                case let .called(runtime): runtime.showSpeechHistory()
                }
            })
        ]
        if case .primary = target {
            items.append(.separator)
            items.append(.submenu(title: String(localized: "音声"), items: [
                .action(title: String(localized: "音声合成"), isSelected: networkSettings.speechSynthesisEnabled,
                        handler: { networkSettings.speechSynthesisEnabled.toggle() }),
                .action(title: String(localized: "音声認識"), isSelected: networkSettings.speechRecognitionEnabled,
                        handler: { networkSettings.speechRecognitionEnabled.toggle() }),
                .separator,
                .action(title: String(localized: "リアルタイム音声会話…"), handler: showRealtimeVoice)
            ]))
            items.append(.submenu(title: String(localized: "ウィンドウモード"), items: GhostWindowMode.allCases.map { mode in
                let title = switch mode {
                case .off: String(localized: "切")
                case .shared: String(localized: "全ゴーストをまとめて1枚")
                case .perGhost: String(localized: "ゴーストごとに1枚")
                }
                return .action(title: title, isSelected: networkSettings.windowMode == mode,
                               handler: { networkSettings.windowMode = mode })
            }))
            items.append(.separator)
            items.append(.submenu(title: String(localized: "コンテンツ管理"), items: [
                .action(title: String(localized: "NARをインストール…"), handler: selectAndInstallNar),
                .action(title: String(localized: "SSPフォルダから取り込む…"), handler: selectAndImportSSPDirectory),
                .separator,
                .action(title: String(localized: "Finderで表示"), handler: showContentFolder)
            ]))
        }
        items.append(.action(title: String(localized: "本体更新をチェック"), isEnabled: appUpdater.canCheckForUpdates,
                             handler: { appUpdater.checkForUpdates() }))
        items.append(.separator)
        items.append(.action(title: String(localized: "ランダムトーク"), isEnabled: menuGhost(for: target) != nil,
                             handler: {
                                 switch target {
                                 case .primary: sendEvent(.randomTalk)
                                 case let .called(runtime): runtime.send(.randomTalk)
                                 }
                             }))
        var recovery: [SurfaceContextMenuItem] = [
            .action(title: String(localized: "バルーンを閉じる"), handler: {
                switch target {
                case .primary: scriptPlayer.cancel()
                case let .called(runtime): runtime.player.cancel()
                }
            }),
            .action(title: String(localized: "ウインドウ位置を初期化"), handler: {
                switch target {
                case .primary:
                    guard let balloon else { return }
                    Task { await scriptPlayer.resetWindowPositionsFromMenu(balloon: balloon) }
                case let .called(runtime): runtime.resetWindowPositions()
                }
            })
        ]
        if case .primary = target {
            recovery.append(.separator)
            recovery.append(.action(title: String(localized: "現在のゴーストを再読み込み"),
                                    isEnabled: currentGhost != nil && !isTransitioningGhost && !isRestoringLayoutPreset,
                                    handler: { reloadCurrentGhost() }))
        }
        items.append(.submenu(title: String(localized: "復旧操作"), items: recovery))
        return .submenu(title: String(localized: "機能"), items: items)
    }

    private func showRealtimeVoice() {
        if let realtimeVoiceWindowController {
            realtimeVoiceWindowController.showWindow(nil)
            realtimeVoiceWindowController.window?.makeKeyAndOrderFront(nil)
            NSApplication.shared.activate(ignoringOtherApps: true)
            return
        }
        guard let baseURL = networkSettings.realtimeEndpoint else {
            showError(String(localized: "Realtime APIのBase URLを設定して。"))
            return
        }
        let model = networkSettings.realtimeModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else {
            showError(String(localized: "Realtime APIのモデルを設定して。"))
            return
        }
        let apiKey = networkSettings.realtimeAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty else {
            showError(String(localized: "Realtime APIキーを設定して。"))
            return
        }
        let realtimeManifest = currentGhost.map {
            RealtimeGhostManifestLoader.loadIfPresent(
                masterDirectoryURL: $0.rootDirectory.appending(path: "ghost/master", directoryHint: .isDirectory)
            )
        } ?? nil
        let ghostInstructions = realtimeManifest?.instructions?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let instructions = [ghostInstructions, networkSettings.realtimeInstructions.trimmingCharacters(in: .whitespacesAndNewlines)]
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
        let configuration = RealtimeAPIConfiguration(
            provider: networkSettings.realtimeProvider,
            baseURL: baseURL,
            model: model,
            voice: networkSettings.realtimeVoice.trimmingCharacters(in: .whitespacesAndNewlines),
            apiKey: apiKey,
            instructions: instructions
        )
        let controller = RealtimeVoiceWindowController(
            configuration: configuration,
            ghostProfileName: ghostInstructions.isEmpty ? nil : currentGhost?.name
        )
        var surfaceBeforeRealtimeResponse: Int?
        var realtimeSurface: Int?
        controller.onAssistantTranscript = { caption in
            guard let balloon else { return }
            let escaped = AIPersonalityEngine.escape("AI：" + caption)
            scriptPlayer.play(
                SakuraScript(rawValue: "\\0\(escaped)\\e"),
                balloon: balloon,
                characterDelayMilliseconds: 0
            )
        }
        controller.onExpressionChange = { expression in
            let currentSurface = surfaceWindowController.surfaceID(for: 0)
            switch expression {
            case .thinking, .speaking:
                guard let surface = realtimeManifest?.expressions[expression], surface != currentSurface else { return }
                if currentSurface != realtimeSurface || realtimeSurface == nil {
                    surfaceBeforeRealtimeResponse = currentSurface
                }
                if (try? surfaceWindowController.changeSurface(scope: 0, to: surface)) != nil {
                    realtimeSurface = surface
                }
            case .restore:
                if let surface = surfaceBeforeRealtimeResponse, currentSurface == realtimeSurface {
                    try? surfaceWindowController.changeSurface(scope: 0, to: surface)
                }
                surfaceBeforeRealtimeResponse = nil
                realtimeSurface = nil
            }
        }
        controller.onError = { message in
            AppLogStore.shared.error(message, category: "Realtime", ghostName: currentGhost?.name)
        }
        controller.onClose = { realtimeVoiceWindowController = nil }
        realtimeVoiceWindowController = controller
        controller.showWindow(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    private func showSettingsPane(_ pane: UtataneSettingsStore.Pane) {
        networkSettings.selectedPane = pane
        openSettings()
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    private func settingsPane(for identifier: String?) -> UtataneSettingsStore.Pane {
        switch identifier?.lowercased() {
        case "content", "update": .content
        case "ghost", "ghosts": .ghost
        case "talk", "balloon": .talkAndBalloon
        case "voice", "speech": .voice
        case "shiori": .shiori
        case "network": .network
        case "advanced", "other": .advanced
        default: .general
        }
    }

    private func settingsMenu(for target: GhostContextMenuTarget) -> SurfaceContextMenuItem {
        var items: [SurfaceContextMenuItem] = [
            .action(title: String(localized: "本体設定"), handler: { showSettingsPane(.general) })
        ]
        if case .primary = target {
            items.append(.action(title: String(localized: "ゴーストごとの設定"), handler: { showSettingsPane(.ghost) }))
        }
        items.append(.submenu(title: String(localized: "設定画面"), items: [
            .action(title: String(localized: "コンテンツ"), handler: { showSettingsPane(.content) }),
            .action(title: String(localized: "喋り / バルーン"), handler: { showSettingsPane(.talkAndBalloon) }),
            .action(title: String(localized: "音声設定…"), handler: { showSettingsPane(.voice) }),
            .action(title: "SHIORI", handler: { showSettingsPane(.shiori) }),
            .action(title: String(localized: "ネットワーク設定"), handler: { showSettingsPane(.network) }),
            .action(title: String(localized: "詳細設定"), handler: { showSettingsPane(.advanced) })
        ]))
        if case .primary = target {
            items.append(.separator)
            items.append(.action(title: String(localized: "配置プリセット…"),
                                 isEnabled: !isRestoringLayoutPreset && !isTransitioningGhost,
                                 handler: showLayoutPresets))
        }
        return .submenu(title: String(localized: "設定"), items: items)
    }

    private func informationMenu(for target: GhostContextMenuTarget) -> SurfaceContextMenuItem {
        .submenu(
            title: String(localized: "情報"),
            items: [
                .submenu(title: "README", items: readmeMenuItems(for: target)),
                .action(title: String(localized: "Utataneヘルプ"), handler: { UtataneHelp.open() }),
                .separator,
                .action(title: String(localized: "SHIORI読み込み診断…"), handler: { showSHIORIDiagnostics(for: target) }),
                .action(title: String(localized: "開発用パレットを表示"), isSelected: networkSettings.showsDebugWindow, handler: {
                    networkSettings.showsDebugWindow.toggle()
                    updateDebugWindowVisibility(bringForward: networkSettings.showsDebugWindow)
                })
            ]
        )
    }

    private func languageMenu() -> SurfaceContextMenuItem {
        .submenu(
            title: "Language",
            items: UtataneSettingsStore.AppLanguage.allCases.map { language in
                .action(
                    title: languageMenuTitle(language),
                    isSelected: networkSettings.appLanguage == language,
                    handler: { networkSettings.appLanguage = language }
                )
            }
        )
    }

    private func languageMenuTitle(_ language: UtataneSettingsStore.AppLanguage) -> String {
        switch language {
        case .system: String(localized: "システム設定に合わせる")
        case .ja: String(localized: "日本語")
        case .en: String(localized: "英語")
        case .zhHans: String(localized: "中国語（簡体字）")
        case .zhHant: String(localized: "中国語（繁体字）")
        case .ko: String(localized: "韓国語")
        }
    }

    private func ghostSwitchMenu() -> SurfaceContextMenuItem {
        .submenu(
            title: String(localized: "ゴースト切り替え"),
            items: contentSourceMenuItems(
                model.ghosts,
                kind: .ghost,
                directory: \.rootDirectory
            ) { ghost in
                .action(
                    title: ghost.name,
                    isSelected: ghost.id == selectedGhostID,
                    handler: { selectedGhostID = ghost.id }
                )
            }
        )
    }

    private func recentContentMenu() -> SurfaceContextMenuItem {
        let sections = RecentContentKind.allCases.compactMap { kind -> SurfaceContextMenuItem? in
            let items = recentContentStore.items.compactMap { item in
                item.kind == kind ? recentContentMenuItem(item) : nil
            }
            guard !items.isEmpty else { return nil }
            return .submenu(title: recentContentKindTitle(kind), items: items)
        }
        return .submenu(
            title: String(localized: "最近使ったもの"),
            items: sections.isEmpty
                ? [.action(title: String(localized: "履歴はありません"), isEnabled: false, handler: {})]
                : sections
        )
    }

    private func recentContentKindTitle(_ kind: RecentContentKind) -> String {
        switch kind {
        case .ghost: String(localized: "ゴースト")
        case .balloon: String(localized: "バルーン")
        case .headline: String(localized: "RSS / ヘッドライン")
        case .plugin: String(localized: "プラグイン")
        }
    }

    private func recentContentMenuItem(_ item: RecentContentItem) -> SurfaceContextMenuItem? {
        switch item.kind {
        case .ghost:
            guard let ghost = model.ghosts.first(where: { $0.rootDirectory.path == item.identifier }) else {
                return nil
            }
            return .action(
                title: ghost.name,
                isSelected: ghost.id == currentGhost?.id,
                handler: { selectedGhostID = ghost.id }
            )
        case .balloon:
            guard let balloon = installedBalloons.first(where: { $0.directory.path == item.identifier }) else {
                return nil
            }
            return .action(
                title: balloon.name,
                isSelected: balloon.directory == self.balloon?.directory,
                handler: { select(balloon: balloon) }
            )
        case .headline:
            guard let headline = installedHeadlines.first(where: { $0.id.path == item.identifier }) else {
                return nil
            }
            return .action(
                title: headline.name,
                isEnabled: canActivate(headline),
                handler: { activate(headline) }
            )
        case .plugin:
            guard let plugin = installedPlugins.first(where: { $0.id == item.identifier }) else {
                return nil
            }
            return .action(
                title: plugin.name,
                isEnabled: canActivate(plugin),
                handler: { activate(plugin) }
            )
        }
    }

    private func canActivate(_ headline: InstalledHeadline) -> Bool {
        switch headline.kind {
        case .rss:
            true
        case .legacyDLL:
            headline.siteURL != nil
                && (ConfigHeadlineSensor.canLoad(headline)
                    || ContentRoot.windowsHeadlineConfiguration() != nil)
        }
    }

    private func activate(_ headline: InstalledHeadline) {
        recentContentStore.record(kind: .headline, identifier: headline.id.path, name: headline.name)
        configureContextMenu()
        Task {
            switch headline.kind {
            case let .rss(feedURL): await fetchRSS(url: feedURL)
            case .legacyDLL: await fetchLegacyHeadline(headline)
            }
        }
    }

    private func needsPluginApproval(_ plugin: InstalledPlugin) -> Bool {
        guard case .windowsDLL = plugin.runtime else { return false }
        return !ContentRoot.isWindowsPluginApproved(plugin) && ContentRoot.windowsPluginConfiguration(for: plugin) == nil
    }

    private func activate(_ plugin: InstalledPlugin, requestWindows: Bool = false) {
        if requestWindows || needsPluginApproval(plugin) {
            guard let grant = ContentRoot.windowsPluginCandidate(for: plugin),
                  WindowsDLLApprovalView.confirm(grant) else { return }
            do {
                let current = try PluginCatalog().load(from: ContentRoot.pluginReadDirectories)
                guard current.contains(plugin), grant == ContentRoot.windowsPluginCandidate(for: plugin) else {
                    throw NativeSHIORIPluginError.unsupportedRuntime
                }
                var approvals = ContentRoot.windowsDLLApprovals
                approvals.allow([grant])
                try UserDefaults.standard.set(approvals.encoded(), forKey: WindowsDLLApprovals.preferenceKey)
            } catch {
                showError(error.localizedDescription)
                return
            }
            Task {
                await reloadPlugins(reportFailureFor: plugin.id)
                configureContextMenu()
                guard installedPlugins.contains(plugin), ContentRoot.isWindowsPluginApproved(plugin),
                      await pluginRuntime.loadedPluginIDs.contains(plugin.id) else { return }
                runPluginMenu(plugin)
            }
            return
        }
        runPluginMenu(plugin)
    }

    private func runPluginMenu(_ plugin: InstalledPlugin) {
        recentContentStore.record(kind: .plugin, identifier: plugin.id, name: plugin.name)
        configureContextMenu()
        Task {
            await notifyPluginContent()
            let script = await invokePlugin(
                target: plugin.id,
                event: "OnMenuExec",
                arguments: pluginMenuReferences(),
                reflectsResponse: true
            )
            if let script, let balloon {
                scriptPlayer.play(script, balloon: balloon)
            }
        }
    }

    private func callGhostMenu() -> SurfaceContextMenuItem {
        let available = model.ghosts.filter { ghost in
            ghost.id != currentGhost?.id && calledGhosts[ghost.id] == nil && cachedCalledGhosts[ghost.id] == nil
        }
        return .submenu(
            title: String(localized: "ゴーストを呼ぶ"),
            items: contentSourceMenuItems(
                available,
                kind: .ghost,
                directory: \.rootDirectory
            ) { ghost in
                .action(title: ghost.name, handler: { call(ghost) })
            }
        )
    }

    private func shellMenu(for target: GhostContextMenuTarget) -> SurfaceContextMenuItem {
        let ghost = menuGhost(for: target)
        let selected = menuShell(for: target)
        return .submenu(
            title: String(localized: "Shell"),
            items: (ghost?.shells ?? []).filter { shell in
                switch target {
                case .primary: !scriptPlayer.isShellMenuHidden(shell)
                case let .called(runtime): !runtime.player.isShellMenuHidden(shell)
                }
            }.map { shell in
                .action(
                    title: shell.name,
                    isSelected: shell.id == selected?.id,
                    handler: {
                        switch target {
                        case .primary:
                            select(shell: shell)
                        case let .called(runtime):
                            runtime.select(shell: shell)
                            configureContextMenu()
                        }
                    }
                )
            }
        )
    }

    private func balloonMenu(for target: GhostContextMenuTarget) -> SurfaceContextMenuItem {
        let selected = menuBalloon(for: target)
        return .submenu(
            title: String(localized: "バルーン"),
            items: contentSourceMenuItems(
                installedBalloons,
                kind: .balloon,
                directory: \.directory
            ) { balloon in
                .action(
                    title: balloon.name,
                    isSelected: balloon.directory == selected?.directory,
                    handler: {
                        switch target {
                        case .primary:
                            select(balloon: balloon)
                        case let .called(runtime):
                            select(balloon: balloon, for: runtime)
                        }
                    }
                )
            }
        )
    }

    private func contentSourceMenuItems<Value>(
        _ values: [Value],
        kind: ContentSourceKind,
        directory: KeyPath<Value, URL>,
        item: (Value) -> SurfaceContextMenuItem
    ) -> [SurfaceContextMenuItem] {
        let store = ContentRoot.contentSourceStore
        let sources = store.orderedSources(for: kind).filter(\.isEnabled)
        guard sources.count > 1 else { return values.map(item) }

        var grouped: [String: [SurfaceContextMenuItem]] = [:]
        var ungrouped: [SurfaceContextMenuItem] = []
        for value in values {
            if let source = store.source(containing: value[keyPath: directory], kind: kind) {
                grouped[source.id, default: []].append(item(value))
            } else {
                ungrouped.append(item(value))
            }
        }
        var result = sources.compactMap { source -> SurfaceContextMenuItem? in
            guard let items = grouped[source.id], !items.isEmpty else { return nil }
            return .submenu(title: source.name, items: items)
        }
        if !ungrouped.isEmpty {
            result.append(.submenu(title: String(localized: "Utatane標準"), items: ungrouped))
        }
        return result
    }

    private func closeGhostMenuItem(
        for target: GhostContextMenuTarget,
        scope: Int
    ) -> SurfaceContextMenuItem {
        .action(
            title: String(localized: "このゴーストを閉じる"),
            isEnabled: !isTransitioningGhost && !isClosingCurrentGhost,
            handler: {
                switch target {
                case .primary:
                    dismissCurrentGhost(menuScope: scope, windowScope: scope)
                case let .called(runtime):
                    dismissCalledGhost(runtime.ghost, menuScope: scope, windowScope: scope)
                }
            }
        )
    }

    private func suspendCalledGhost(_ runtime: CalledGhostRuntime) {
        Task {
            guard await runtime.suspendToCache() else { return }
            calledGhosts.removeValue(forKey: runtime.ghost.id)
            cachedCalledGhosts[runtime.ghost.id] = runtime
            refreshFMO()
            configureContextMenu()
        }
    }

    private func restoreCalledGhost(_ runtime: CalledGhostRuntime) {
        Task {
            guard await runtime.restoreFromCache() else { return }
            cachedCalledGhosts.removeValue(forKey: runtime.ghost.id)
            calledGhosts[runtime.ghost.id] = runtime
            refreshFMO()
            configureContextMenu()
        }
    }

    private func call(_ ghost: InstalledGhost, raisesEvent: Bool = true) {
        guard !isRestoringLayoutPreset else { return }
        Task {
            do { try await startCalledGhost(ghost, raisesCallingEvent: raisesEvent) }
            catch { showError(error.localizedDescription) }
        }
    }

    private struct CalledGhostReplacement {
        let ghost: InstalledGhost
        let shellName: String
        let changeScript: String
    }

    private func replaceCalledGhost(
        _ runtime: CalledGhostRuntime,
        with ghost: InstalledGhost,
        raisesChangingEvent: Bool = true
    ) async throws {
        guard ghost.id != currentGhost?.id,
              calledGhosts[ghost.id].map({ $0 === runtime }) ?? true,
              cachedCalledGhosts[ghost.id] == nil
        else { return }
        let replacement = await CalledGhostReplacement(
            ghost: runtime.ghost,
            shellName: runtime.shell.name,
            changeScript: runtime.stopForGhostChange(to: ghost, raisesChangingEvent: raisesChangingEvent)
        )
        calledGhosts.removeValue(forKey: runtime.ghost.id)
        shioriActive.remove(runtime.ghost.id)
        refreshFMO()
        otherGhostTalkModes.removeValue(forKey: runtime.ghost.id)
        otherSurfaceChangeObservers.remove(runtime.ghost.id)
        siteMenuResources.removeValue(forKey: runtime.ghost.id)
        menuAppearanceResources.removeValue(forKey: runtime.ghost.id)
        try await startCalledGhost(ghost, replacing: replacement)
    }

    private func startCalledGhost(
        _ ghost: InstalledGhost,
        replacing replacement: CalledGhostReplacement? = nil,
        raisesCallingEvent: Bool = true
    ) async throws {
        guard let caller = currentGhost,
              calledGhosts[ghost.id] == nil,
              cachedCalledGhosts[ghost.id] == nil
        else { return }
        do {
            if replacement == nil, raisesCallingEvent {
                sendEvent(SHIORIEventFactory.ghostCalling(
                    characterName: ghost.characters.first(where: { $0.scope == 0 })?.name ?? ghost.name,
                    mode: "manual",
                    ghostName: ghost.name,
                    ghostPath: ghost.rootDirectory.path
                ))
            }
            let calledPresentationSession = presentationCoordinator.makeSession(
                title: ghost.name,
                identifier: ghost.id.path
            )
            let translators = initialMakotoTranslators(for: ghost)
            let runtime = try CalledGhostRuntime(
                ghost: ghost,
                balloons: installedBalloons,
                shellLoader: shellLoader,
                selectionStore: selectionStore,
                defaultBalloonDirectoryName: networkSettings.defaultBalloonDirectoryName,
                personalityEngine: personalityEngine(for: ghost),
                scriptTranslators: translators,
                characterDelayMilliseconds: networkSettings.characterDelayMilliseconds,
                dialogueDismissalMilliseconds: networkSettings.dialogueDismissalSeconds * 1000,
                speechSynthesisEnabled: networkSettings.speechSynthesisEnabled,
                speechVoiceSettingsByScope: networkSettings.speechVoiceSettingsByScope,
                speechRecognitionEnabled: networkSettings.speechRecognitionEnabled,
                configuredBiffNames: networkSettings.mailHost.isEmpty ? [] : [networkSettings.mailAccountName],
                speechHistoryStore: speechHistoryStore,
                integratesSpeechHistory: networkSettings.windowMode != .off
                    && networkSettings.integratesSpeechHistoryInWindowMode,
                windowMode: networkSettings.windowMode,
                presentationSession: calledPresentationSession
            )
            runtime.installedGhosts = { model.ghosts }
            runtime.currentDate = { DeveloperVirtualClock.date(realDate: Date(), offset: developerVirtualTimeOffset) }
            runtime.onError = { showError($0.localizedDescription) }
            runtime.surfaceController.onScriptMoveFrame = { finalFrame in
                dispatchWindowLayoutEvents(duringMove: true, finalFrame: finalFrame)
            }
            runtime.onNarDrop = { installNars(from: $0) }
            runtime.onCalendarURLDrop = { try await calendarWindowController.subscribe(from: $0) }
            runtime.onWallpaperDrop = { url in await changeDesktopWallpaper(to: url) }
            runtime.onOpenMessenger = { ipMessengerWindowController.showMessenger() }
            runtime.onOpenUsageGraph = { usageWindowController.show(ghosts: model.ghosts) }
            runtime.onCommunication = { target, sentence in
                deliverCommunication(from: ghost, target: target, sentence: sentence)
            }
            runtime.onContentAction = { action in
                handleContentAction(action, calledRuntime: runtime)
            }
            runtime.onComponentLifecycle = { component, loads in
                await setScriptComponent(component, loads: loads, calledRuntime: runtime)
            }
            runtime.onShioriDebugMode = { enabled in
                setShioriDebugMode(enabled)
            }
            runtime.onOtherEvent = { target, id, arguments, reflectsResponse in
                await handleOtherEvent(
                    target: target,
                    id: id,
                    arguments: arguments,
                    reflectsResponse: reflectsResponse,
                    excluding: ghost.id
                )
            }
            runtime.player.onPluginEvent = { [weak runtime] target, id, arguments, reflectsResponse in
                guard let runtime else { return nil }
                return await invokePlugin(target: target, event: id, arguments: arguments,
                                          reflectsResponse: reflectsResponse, callerGhostID: runtime.ghost.id)
            }
            runtime.player.onPluginInputBox = { [weak runtime] origin, command, scope in
                guard let runtime else { return nil }
                return await showPluginInput(origin: origin, command: command, scope: scope, callerGhostID: runtime.ghost.id)
            }
            runtime.player.onPluginSelection = { [weak runtime] origin, link, label in
                guard let runtime else { return nil }
                return await resolvePluginSelection(origin: origin, link: link, label: label,
                                                    callerGhostID: runtime.ghost.id)
            }
            runtime.onOtherGhostTalk = { target, script in
                handleOtherGhostTalk(target: target, script: script, excluding: ghost.id)
            }
            runtime.onOtherGhostTalkModeChange = { mode in
                otherGhostTalkModes[ghost.id] = mode
            }
            runtime.onOtherSurfaceChangeNotificationsChange = { enabled in
                if enabled {
                    otherSurfaceChangeObservers.insert(ghost.id)
                } else {
                    otherSurfaceChangeObservers.remove(ghost.id)
                }
            }
            runtime.onTalkPlayback = { phase, script, context in
                notifyOtherGhostsTalk(
                    ghost: ghost,
                    phase: phase,
                    script: script,
                    context: context,
                    excluding: ghost.id
                )
            }
            runtime.sharedListProperties = { sharedListProperties() }
            runtime.onExternalPropertyGet = { property in
                await activeGhostExtensionProperty(property)
            }
            runtime.onExternalPropertySet = { property, value in
                await setActiveGhostExtensionProperty(property, value: value)
            }
            runtime.onEmptyRecycleBin = { characterName in
                await emptyRecycleBin(excluding: ghost.id, characterName: characterName)
            }
            runtime.onCheckMail = { account, session in
                await checkMail(account: account, session: session)
            }
            runtime.onSchedule = { command in
                calendarWindowController.execute(command)
            }
            runtime.onSelectRectangle = { scope, enabled in
                await selectRectangleEvent(scope: scope, enabled: enabled, originID: ghost.id)
            }
            runtime.onTrayBalloon = { command in
                menuBarBalloonController.show(command, onClick: {
                    runtime.send(.shiori(id: "OnTrayBalloonClick", references: [
                        0: command.title, 1: command.text
                    ]))
                }, onTimeout: {
                    runtime.send(.shiori(id: "OnTrayBalloonTimeout", references: [
                        0: command.title, 1: command.text
                    ]))
                })
            }
            runtime.onOtherSurfaceChange = { target, scope, surfaceID in
                handleOtherSurfaceChange(target: target, scope: scope, surfaceID: surfaceID, excluding: ghost.id)
            }
            runtime.onSurfaceChanged = { scope, previous, current in
                notifyOtherGhostsSurfaceChange(
                    ghost: ghost,
                    controller: runtime.surfaceController,
                    scope: scope,
                    previous: previous,
                    current: current,
                    excluding: ghost.id
                )
            }
            runtime.onSpeechSynthesisActivity = { active in
                updateSpeechSynthesisActivity(active)
            }
            runtime.configureDisplay(
                shellPercent: networkSettings.shellScalePercent,
                automaticallyFitsLargeSurfaces: networkSettings.automaticallyFitsLargeSurfaces,
                balloonPercent: networkSettings.linksBalloonScale
                    ? networkSettings.shellScalePercent
                    : networkSettings.balloonScalePercent,
                textPercent: networkSettings.balloonTextScalePercent,
                windowLevelBehavior: networkSettings.windowLevelBehavior
            )
            calledGhosts[ghost.id] = runtime
            refreshFMO()
            configureContextMenu()
            let startupScript = if let replacement {
                try await runtime.startAfterGhostChange(
                    previousGhost: replacement.ghost,
                    previousShellName: replacement.shellName,
                    changeScript: replacement.changeScript,
                    desktopWallpaperEvent: desktopWallpaperSampler.sample()?.initialEvent()
                ) ?? ""
            } else {
                try await runtime.start(
                    caller: caller,
                    desktopWallpaperEvent: desktopWallpaperSampler.sample()?.initialEvent()
                ) ?? ""
            }
            siteMenuResources[ghost.id] = await loadSiteMenuResources(from: runtime.session)
            await refreshMenuAppearanceResources(ghostID: ghost.id, session: runtime.session)
            recentContentStore.record(
                kind: .ghost,
                identifier: ghost.rootDirectory.path,
                name: ghost.name
            )
            configureContextMenu()
            let calledCharacterName = ghost.characters.first(where: { $0.scope == 0 })?.name ?? ghost.name
            if let replacement {
                let references = [
                    0: replacement.ghost.characters.first(where: { $0.scope == 0 })?.name
                        ?? replacement.ghost.name,
                    1: calledCharacterName,
                    2: replacement.changeScript,
                    3: startupScript,
                    4: replacement.ghost.name,
                    5: ghost.name,
                    14: replacement.shellName,
                    15: runtime.shell.name
                ]
                sendEvent(.shiori(id: "OnOtherGhostChanged", references: references))
                for otherRuntime in calledGhosts.values where otherRuntime.ghost.id != ghost.id {
                    otherRuntime.send(.shiori(id: "OnOtherGhostChanged", references: references))
                }
                return
            }
            sendEvent(SHIORIEventFactory.ghostCallComplete(
                characterName: calledCharacterName,
                startupScript: startupScript,
                ghostName: ghost.name,
                shellName: runtime.shell.name
            ))
            for otherRuntime in calledGhosts.values where otherRuntime.ghost.id != ghost.id {
                otherRuntime.send(SHIORIEventFactory.otherGhostBooted(
                    characterName: calledCharacterName,
                    startupScript: startupScript,
                    ghostName: ghost.name,
                    shellName: runtime.shell.name
                ))
            }
        } catch {
            calledGhosts[ghost.id] = nil
            shioriActive.remove(ghost.id)
            refreshFMO()
            configureContextMenu()
            throw error
        }
    }

    private func dismissCalledGhost(
        _ ghost: InstalledGhost,
        menuScope: Int = 0,
        windowScope: Int = 0
    ) {
        guard let runtime = calledGhosts.removeValue(forKey: ghost.id) else { return }
        shioriActive.remove(ghost.id)
        refreshFMO()
        otherGhostTalkModes.removeValue(forKey: ghost.id)
        otherSurfaceChangeObservers.remove(ghost.id)
        configureContextMenu()
        Task {
            let finalScript = await runtime.stop(menuScope: menuScope, windowScope: windowScope)
            sendEvent(SHIORIEventFactory.otherGhostClosed(
                characterName: ghost.characters.first(where: { $0.scope == 0 })?.name ?? ghost.name,
                finalScript: finalScript,
                ghostName: ghost.name,
                shellName: runtime.shell.name
            ))
        }
    }

    private func forwardCommunication(from sender: InstalledGhost?, response: PersonalityResponse) {
        guard let sender,
              let target = response.references[0], !target.isEmpty,
              let sentence = response.references[1], !sentence.isEmpty else { return }
        deliverCommunication(from: sender, target: target, sentence: sentence)
    }

    private func deliverCommunication(from sender: InstalledGhost, target: String, sentence: String) {
        if let currentGhost, ghost(currentGhost, matches: target), let session, let balloon {
            Task {
                guard let response = try? await session.response(for: .shiori(
                    id: "OnCommunicate",
                    references: [0: sender.name, 1: sentence]
                )) else { return }
                if let script = response.script {
                    scriptPlayer.play(
                        script,
                        balloon: balloon,
                        context: .init(
                            eventID: "OnCommunicate",
                            references: [0: sender.name, 1: sentence],
                            flags: ["communicate"]
                        )
                    )
                }
            }
            return
        }
        guard let runtime = calledGhosts.values.first(where: { ghost($0.ghost, matches: target) }) else { return }
        Task { _ = await runtime.communicate(from: sender.name, sentence: sentence) }
    }

    private func ghost(_ ghost: InstalledGhost, matches target: String) -> Bool {
        ghost.name.caseInsensitiveCompare(target) == .orderedSame
            || ghost.characters.contains { $0.name?.caseInsensitiveCompare(target) == .orderedSame }
    }

    private func activeGhostExtensionTarget(
        _ property: String
    ) -> (ghostID: URL, propertyName: String)? {
        let lowercased = property.lowercased()
        guard lowercased.hasPrefix("activeghostlist") else { return nil }
        let marker = ").ext."
        guard let markerRange = lowercased.range(of: marker),
              let open = property.firstIndex(of: "(")
        else { return nil }
        let selector = String(property[property.index(after: open) ..< markerRange.lowerBound])
        let propertyName = String(property[markerRange.upperBound...])
        guard !propertyName.isEmpty else { return nil }

        let active = ([currentGhost].compactMap(\.self) + calledGhosts.values.map(\.ghost))
            .sorted { $0.id.path < $1.id.path }
        if lowercased.hasPrefix("activeghostlist.index("),
           let index = Int(selector), active.indices.contains(index)
        {
            return (active[index].id, propertyName)
        }
        guard let matched = active.first(where: {
            ghost($0, matches: selector)
                || $0.id.path.caseInsensitiveCompare(selector) == .orderedSame
                || $0.id.lastPathComponent.caseInsensitiveCompare(selector) == .orderedSame
        }) else { return nil }
        return (matched.id, propertyName)
    }

    private func activeGhostExtensionProperty(_ property: String) async -> String? {
        guard let target = activeGhostExtensionTarget(property) else { return nil }
        if currentGhost?.id == target.ghostID {
            return try? await session?.handle(event: .shiori(
                id: "property.get",
                references: [0: target.propertyName]
            ))?.rawValue
        }
        return await calledGhosts[target.ghostID]?.extensionProperty(named: target.propertyName)
    }

    private func setActiveGhostExtensionProperty(_ property: String, value: String) async -> Bool {
        guard let target = activeGhostExtensionTarget(property) else { return false }
        if currentGhost?.id == target.ghostID {
            do {
                _ = try await session?.handle(event: .shiori(
                    id: "property.set",
                    references: [0: target.propertyName, 1: value]
                ))
                return true
            } catch {
                return false
            }
        }
        return await calledGhosts[target.ghostID]?.setExtensionProperty(
            named: target.propertyName,
            value: value
        ) ?? false
    }

    private func configurePlayback() {
        scriptPlayer.configurePlayback(
            characterDelayMilliseconds: networkSettings.characterDelayMilliseconds,
            postDialogueDismissalMilliseconds: networkSettings.dialogueDismissalSeconds * 1000
        )
        for runtime in calledGhosts.values {
            runtime.configurePlayback(
                characterDelayMilliseconds: networkSettings.characterDelayMilliseconds,
                dismissalMilliseconds: networkSettings.dialogueDismissalSeconds * 1000
            )
        }
    }

    private func configureSpeechSynthesis(notifiesStatusChange: Bool) {
        let enabled = networkSettings.speechSynthesisEnabled
        scriptPlayer.onSpeechSynthesisActivity = { active in
            updateSpeechSynthesisActivity(active)
        }
        scriptPlayer.configureSpeechSynthesis(
            synthesizer: enabled ? speechSynthesizer : nil,
            configuration: enabled ? { scope in
                networkSettings.speechVoiceSettings(for: scope).synthesisConfiguration
            } : nil
        )
        for runtime in calledGhosts.values {
            runtime.configureSpeechSynthesis(
                enabled: enabled,
                settingsByScope: networkSettings.speechVoiceSettingsByScope
            )
        }
        if notifiesStatusChange,
           let previous = configuredSpeechSynthesisEnabled,
           previous != enabled
        {
            broadcastEvent(.notification(
                id: "OnSpeechSynthesisStatus",
                references: [0: enabled ? "1" : "0"]
            ))
        }
        configuredSpeechSynthesisEnabled = enabled
        configureContextMenu()
    }

    private func updateSpeechSynthesisActivity(_ active: Bool) {
        activeSpeechSynthesisCount = max(0, activeSpeechSynthesisCount + (active ? 1 : -1))
        localSpeechRecognizer.setInputSuppressed(activeSpeechSynthesisCount > 0)
    }

    private func configureSpeechRecognition(notifiesStatusChange: Bool) async {
        localSpeechRecognizer.onFinalResult = { word in
            deliverRecognizedWord(word)
        }
        localSpeechRecognizer.onError = { error in
            networkSettings.speechRecognitionEnabled = false
            showError(error.localizedDescription)
        }
        let enabled = networkSettings.speechRecognitionEnabled
        if enabled {
            do {
                try await localSpeechRecognizer.start(configuration: SpeechRecognitionConfiguration(
                    localeIdentifier: networkSettings.speechRecognitionLocaleIdentifier,
                    prefersOnDeviceRecognition: networkSettings.prefersOnDeviceSpeechRecognition,
                    contextualStrings: speechRecognitionVocabulary
                ))
                localSpeechRecognizer.setInputSuppressed(activeSpeechSynthesisCount > 0)
            } catch {
                networkSettings.speechRecognitionEnabled = false
                configuredSpeechRecognitionEnabled = false
                showError(error.localizedDescription)
                configureContextMenu()
                return
            }
        } else {
            localSpeechRecognizer.stop()
        }
        if notifiesStatusChange,
           let previous = configuredSpeechRecognitionEnabled,
           previous != enabled
        {
            broadcastEvent(.notification(
                id: "OnVoiceRecognitionStatus",
                references: [0: enabled ? "1" : "0"]
            ))
        }
        configuredSpeechRecognitionEnabled = enabled
        configureContextMenu()
    }

    private var speechRecognitionVocabulary: [String] {
        var words = ["メニュー", "閉じる", "更新", "ランダムトーク"]
        for ghost in [currentGhost].compactMap(\.self) + calledGhosts.values.map(\.ghost) {
            words.append(ghost.name)
            words.append(contentsOf: ghost.characters.compactMap(\.name))
        }
        return Array(Set(words)).sorted()
    }

    private func deliverRecognizedWord(_ word: String) {
        if let currentGhost {
            sendEvent(.shiori(id: "OnVoiceRecognitionWord", references: [
                0: String(recognitionScope(for: word, ghost: currentGhost)),
                1: word
            ]))
        }
        for runtime in calledGhosts.values {
            runtime.send(.shiori(id: "OnVoiceRecognitionWord", references: [
                0: String(recognitionScope(for: word, ghost: runtime.ghost)),
                1: word
            ]))
        }
    }

    private func recognitionScope(for word: String, ghost: InstalledGhost) -> Int {
        let normalized = word.trimmingCharacters(in: .whitespacesAndNewlines)
        return ghost.characters.first(where: {
            guard let name = $0.name else { return false }
            return normalized.compare(name, options: [.caseInsensitive, .widthInsensitive]) == .orderedSame
        })?.scope ?? 0
    }

    private func configureDisplay() {
        let shellPercent = networkSettings.shellScalePercent
        let shellScale = Double(shellPercent) / 100
        let balloonScalePercent = networkSettings.linksBalloonScale
            ? networkSettings.shellScalePercent
            : networkSettings.balloonScalePercent
        if let previous = configuredShellScalePercent, previous != shellPercent {
            broadcastEvent(.shiori(id: "OnShellScaling", references: [
                0: String(shellPercent), 1: String(previous),
                2: String(shellPercent), 3: String(previous)
            ]))
        }
        if let previous = configuredBalloonScalePercent, previous != balloonScalePercent {
            broadcastEvent(.shiori(id: "OnBalloonScaling", references: [
                0: String(balloonScalePercent), 1: String(previous),
                2: String(balloonScalePercent), 3: String(previous)
            ]))
        }
        configuredShellScalePercent = shellPercent
        configuredBalloonScalePercent = balloonScalePercent
        surfaceWindowController.setDisplayScale(shellScale)
        surfaceWindowController.setAutomaticallyFitsLargeSurfaces(networkSettings.automaticallyFitsLargeSurfaces)
        surfaceWindowController.setPlacement(
            locksToDesktopBottom: networkSettings.locksShellToDesktopBottom,
            keepsOnScreen: networkSettings.keepsShellOnScreen
        )
        balloonWindowController.setDisplayScale(
            Double(balloonScalePercent) / 100,
            textScale: Double(networkSettings.balloonTextScalePercent) / 100,
            surfaceScale: shellScale
        )
        speechHistoryPresenter?.setTextScale(CGFloat(networkSettings.balloonTextScalePercent) / 100)
        for runtime in calledGhosts.values {
            runtime.configureDisplay(
                shellPercent: shellPercent,
                automaticallyFitsLargeSurfaces: networkSettings.automaticallyFitsLargeSurfaces,
                balloonPercent: balloonScalePercent,
                textPercent: networkSettings.balloonTextScalePercent,
                windowLevelBehavior: networkSettings.windowLevelBehavior
            )
        }
    }

    private func configureWindowLevels() {
        applyWindowLevel(isTalking: scriptPlayer.isDialogueActive)
        for runtime in calledGhosts.values {
            runtime.configureWindowLevel(networkSettings.windowLevelBehavior)
        }
    }

    private func applyWindowLevel(isTalking: Bool) {
        let staysOnTop = networkSettings.windowLevelBehavior.staysOnTop(isTalking: isTalking)
        surfaceWindowController.setStayOnTop(staysOnTop)
        balloonWindowController.setStayOnTop(staysOnTop)
    }

    private func applyAppearance() {
        NSApplication.shared.appearance = switch networkSettings.appearance {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    private func updateDebugWindowVisibility(bringForward: Bool = false) {
        guard let debugWindow else { return }
        if showsOnboarding || bringForward {
            debugWindow.makeKeyAndOrderFront(nil)
        } else if networkSettings.showsDebugWindow {
            // SwiftUI can reconnect the root window after presenting a panel.
            // Keep an already-enabled debug window visible without stealing focus.
            debugWindow.orderBack(nil)
        } else {
            debugWindow.orderOut(nil)
        }
    }

    private func installNar(from url: URL) {
        installNars(from: [url])
    }

    private func updateCurrentGhost(
        isAutomatic: Bool = false,
        reason: String? = nil,
        fromContentExplorer: Bool = false
    ) async {
        guard !isUpdatingContent,
              let ghost = currentGhost,
              let updateSession = session,
              let updateBalloon = balloon
        else { return }
        isUpdatingContent = true
        defer { isUpdatingContent = false }

        let directoryName = ghost.rootDirectory.lastPathComponent
        let updateReason = reason ?? (isAutomatic ? "auto" : "manual")
        networkSettings.recordContentUpdateAttempt(kind: .ghost, directoryName: directoryName)
        AppLogStore.shared.info("「\(ghost.name)」の更新確認を開始しました", category: "Update", ghostName: ghost.name)
        let statusToken = isAutomatic ? nil : statusWindowController.show("「\(ghost.name)」を更新中…")
        defer {
            if let statusToken {
                statusWindowController.hide(token: statusToken)
            }
        }

        do {
            let usesCustomUpdate = await playInstallationEvent(
                SHIORIEventFactory.updateProcessExec(reason: updateReason),
                session: updateSession,
                balloon: updateBalloon
            )
            if usesCustomUpdate {
                return
            }
            _ = await playInstallationEvent(
                SHIORIEventFactory.updateBegin(
                    name: ghost.name,
                    path: ghost.rootDirectory.path,
                    updateType: "ghost",
                    reason: updateReason
                ),
                session: updateSession,
                balloon: updateBalloon
            )
            let homeURL: URL
            if let configured = ContentNetworkUpdater.homeURL(in: ghost.rootDirectory) {
                homeURL = configured
            } else if let value = try await updateSession.handle(event: .shiori(id: "On_homeurl", references: [:])),
                      let configured = URL(string: value.rawValue.trimmingCharacters(in: .whitespacesAndNewlines))
            {
                homeURL = configured
            } else {
                throw ContentNetworkUpdateError.invalidHomeURL
            }
            AppLogStore.shared.info("更新URL: \(homeURL.absoluteString)", category: "Update", ghostName: ghost.name)
            let updateTarget = ContentUpdateTarget(
                kind: .ghost,
                name: ghost.name,
                rootDirectory: ghost.rootDirectory,
                homeURL: homeURL
            )
            let result = try await ContentUpdateJob().run(
                target: updateTarget,
                operation: .update,
                progress: { progress in
                    await playUpdateProgress(
                        progress,
                        session: updateSession,
                        balloon: updateBalloon,
                        reason: updateReason
                    )
                }
            )
            networkSettings.recordContentUpdateSuccess(kind: .ghost, directoryName: directoryName)
            AppLogStore.shared.info(
                result.changedFiles.isEmpty ? "「\(ghost.name)」は最新です" : "「\(ghost.name)」を更新しました (\(result.changedFiles.count)ファイル)",
                category: "Update",
                details: result.changedFiles.isEmpty ? nil : result.changedFiles.joined(separator: "\n"),
                ghostName: ghost.name
            )
            _ = await playInstallationEvent(
                SHIORIEventFactory.updateComplete(
                    changedFiles: result.changedFiles,
                    updateType: "ghost",
                    reason: updateReason
                ),
                session: updateSession,
                balloon: updateBalloon
            )
            await playUpdateResult(
                checkOnly: false,
                fromContentExplorer: fromContentExplorer,
                name: ghost.name,
                succeeded: true,
                result: String(result.changedFiles.count),
                failurePath: nil,
                session: updateSession,
                balloon: updateBalloon
            )
        } catch {
            AppLogStore.shared.error(
                "「\(ghost.name)」の更新に失敗しました: \(error.localizedDescription)",
                category: "Update",
                details: String(describing: error),
                ghostName: ghost.name
            )
            let handled = await playInstallationEvent(
                SHIORIEventFactory.updateFailure(
                    failureReason: updateFailureReason(error),
                    failurePath: updateFailurePath(error),
                    updateType: "ghost",
                    reason: updateReason
                ),
                session: updateSession,
                balloon: updateBalloon
            )
            await playUpdateResult(
                checkOnly: false,
                fromContentExplorer: fromContentExplorer,
                name: ghost.name,
                succeeded: false,
                result: updateFailureReason(error),
                failurePath: updateFailurePath(error),
                session: updateSession,
                balloon: updateBalloon
            )
            if !handled, !isAutomatic {
                showError(error.localizedDescription)
            }
        }
    }

    private func checkCurrentGhostUpdate() async {
        guard !isUpdatingContent,
              let ghost = currentGhost,
              let updateSession = session,
              let updateBalloon = balloon
        else { return }
        isUpdatingContent = true
        defer { isUpdatingContent = false }

        let statusToken = statusWindowController.show("「\(ghost.name)」の更新を確認中…")
        defer { statusWindowController.hide(token: statusToken) }
        do {
            let homeURL: URL
            if let configured = ContentNetworkUpdater.homeURL(in: ghost.rootDirectory) {
                homeURL = configured
            } else if let value = try await updateSession.handle(event: .shiori(id: "On_homeurl", references: [:])),
                      let configured = URL(string: value.rawValue.trimmingCharacters(in: .whitespacesAndNewlines))
            {
                homeURL = configured
            } else {
                throw ContentNetworkUpdateError.invalidHomeURL
            }
            let updateTarget = ContentUpdateTarget(
                kind: .ghost,
                name: ghost.name,
                rootDirectory: ghost.rootDirectory,
                homeURL: homeURL
            )
            let result = try await ContentUpdateJob().run(
                target: updateTarget,
                operation: .check
            )
            _ = await playInstallationEvent(
                SHIORIEventFactory.updateCheckComplete(
                    changedFiles: result.changedFiles,
                    updateType: "ghost"
                ),
                session: updateSession,
                balloon: updateBalloon
            )
            await playUpdateResult(
                checkOnly: true,
                name: ghost.name,
                succeeded: true,
                result: String(result.changedFiles.count),
                failurePath: nil,
                session: updateSession,
                balloon: updateBalloon
            )
            AppLogStore.shared.info(
                result.changedFiles.isEmpty
                    ? "「\(ghost.name)」は最新です（確認のみ）"
                    : "「\(ghost.name)」に\(result.changedFiles.count)件の更新があります",
                category: "Update",
                details: result.changedFiles.isEmpty ? nil : result.changedFiles.joined(separator: "\n"),
                ghostName: ghost.name
            )
        } catch {
            let reason = updateFailureReason(error)
            _ = await playInstallationEvent(
                SHIORIEventFactory.updateCheckFailure(failureReason: reason),
                session: updateSession,
                balloon: updateBalloon
            )
            await playUpdateResult(
                checkOnly: true,
                name: ghost.name,
                succeeded: false,
                result: reason,
                failurePath: updateFailurePath(error),
                session: updateSession,
                balloon: updateBalloon
            )
            AppLogStore.shared.error(
                "「\(ghost.name)」の更新確認に失敗しました: \(error.localizedDescription)",
                category: "Update",
                details: String(describing: error),
                ghostName: ghost.name
            )
        }
    }

    private func ghostsAllowedForAutomaticSwitching(in ghosts: [InstalledGhost]) -> [InstalledGhost] {
        let sources = ContentRoot.contentSourceStore
        return ghosts.filter { ghost in
            sources.source(containing: ghost.rootDirectory, kind: .ghost)?.allowsAutomaticSwitching ?? true
        }
    }

    private func allowsAutomaticUpdates(for ghost: InstalledGhost) -> Bool {
        ContentRoot.contentSourceStore
            .source(containing: ghost.rootDirectory, kind: .ghost)?
            .allowsAutomaticUpdates ?? true
    }

    private func playUpdateResult(
        checkOnly: Bool,
        fromContentExplorer: Bool = false,
        name: String,
        succeeded: Bool,
        result: String,
        failurePath: String?,
        session: GhostSession,
        balloon: BalloonDefinition
    ) async {
        let record = ContentUpdateEventRecord(
            name: name,
            type: "ghost",
            succeeded: succeeded,
            result: result,
            failurePath: failurePath
        )
        if fromContentExplorer, !checkOnly {
            let event = SHIORIEventFactory.updateResultExplorer(records: [record.legacyValue])
            _ = await playInstallationEvent(event, session: session, balloon: balloon)
            for runtime in calledGhosts.values {
                runtime.send(event)
            }
            return
        }
        let extended = SHIORIEventFactory.updateResultExtended(
            records: [record.extendedValue],
            checkOnly: checkOnly
        )
        let legacy = SHIORIEventFactory.updateResultLegacy(
            records: [record.legacyValue],
            checkOnly: checkOnly
        )
        let handled = await playInstallationEvent(
            extended,
            session: session,
            balloon: balloon
        )
        if !handled {
            _ = await playInstallationEvent(
                legacy,
                session: session,
                balloon: balloon
            )
        }
    }

    private func update(plugin: InstalledPlugin, fromContentExplorer: Bool = false) async {
        guard !isUpdatingContent, let homeURL = plugin.homeURL else { return }
        isUpdatingContent = true
        let status = statusWindowController.show(String(
            format: String(localized: "プラグイン「%@」を更新中…"),
            plugin.name
        ))
        defer {
            isUpdatingContent = false
            statusWindowController.hide(token: status)
        }
        await pluginRuntime.unloadAll()
        do {
            let updateTarget = ContentUpdateTarget(
                kind: .plugin,
                name: plugin.name,
                rootDirectory: plugin.directory,
                homeURL: homeURL
            )
            let result = try await ContentUpdateJob().run(
                target: updateTarget,
                operation: .update
            )
            AppLogStore.shared.info(
                result.changedFiles.isEmpty
                    ? "プラグイン「\(plugin.name)」は最新です"
                    : "プラグイン「\(plugin.name)」を更新しました (\(result.changedFiles.count)ファイル)",
                category: "Plugin",
                details: result.changedFiles.isEmpty ? nil : result.changedFiles.joined(separator: "\n")
            )
            if fromContentExplorer {
                await broadcastContentUpdateResults([
                    ContentUpdateEventRecord(
                        name: plugin.name,
                        type: "plugin",
                        succeeded: true,
                        result: String(result.changedFiles.count)
                    )
                ], checkOnly: false, fromContentExplorer: true)
            }
        } catch {
            AppLogStore.shared.error(
                "プラグイン「\(plugin.name)」の更新に失敗しました: \(error.localizedDescription)",
                category: "Plugin",
                details: String(describing: error)
            )
            if fromContentExplorer {
                await broadcastContentUpdateResults([
                    ContentUpdateEventRecord(
                        name: plugin.name,
                        type: "plugin",
                        succeeded: false,
                        result: updateFailureReason(error),
                        failurePath: updateFailurePath(error)
                    )
                ], checkOnly: false, fromContentExplorer: true)
            }
            showError(error.localizedDescription)
        }
        await reloadPlugins()
        configureContextMenu()
    }

    private func playUpdateProgress(
        _ progress: ContentUpdateProgress,
        session: GhostSession,
        balloon: BalloonDefinition,
        reason: String
    ) async {
        let event: GhostEvent = switch progress {
        case let .ready(files):
            SHIORIEventFactory.updateReady(files: files, updateType: "ghost", reason: reason)
        case let .downloadBegin(path, index, total):
            SHIORIEventFactory.updateDownloadBegin(
                path: path,
                index: index,
                total: total,
                updateType: "ghost",
                reason: reason
            )
        case let .checksumBegin(path, expected, actual):
            SHIORIEventFactory.updateMD5CompareBegin(
                path: path,
                expected: expected,
                actual: actual,
                updateType: "ghost",
                reason: reason
            )
        case let .checksumComplete(path, expected, actual):
            SHIORIEventFactory.updateMD5CompareComplete(
                path: path,
                expected: expected,
                actual: actual,
                updateType: "ghost",
                reason: reason
            )
        case let .checksumFailure(path, expected, actual):
            SHIORIEventFactory.updateMD5CompareFailure(
                path: path,
                expected: expected,
                actual: actual,
                updateType: "ghost",
                reason: reason
            )
        }
        _ = await playInstallationEvent(event, session: session, balloon: balloon)
    }

    private func updateFailureReason(_ error: Error) -> String {
        (error as? ContentNetworkUpdateError)?.shioriFailureReason ?? "fileio"
    }

    private func updateFailurePath(_ error: Error) -> String? {
        (error as? ContentNetworkUpdateError)?.failurePath
    }

    private func updateCurrentBalloon(
        isAutomatic: Bool = false,
        fromContentExplorer: Bool = false
    ) async {
        guard !isUpdatingContent, let updateBalloon = balloon else { return }
        isUpdatingContent = true
        defer { isUpdatingContent = false }

        let directoryName = updateBalloon.directory.lastPathComponent
        let updateReason = isAutomatic ? "auto" : "manual"
        networkSettings.recordContentUpdateAttempt(kind: .balloon, directoryName: directoryName)
        AppLogStore.shared.info("バルーン「\(updateBalloon.name)」の更新確認を開始しました", category: "Update")
        let statusToken = isAutomatic
            ? nil
            : statusWindowController.show("バルーン「\(updateBalloon.name)」を更新中…")
        defer {
            if let statusToken {
                statusWindowController.hide(token: statusToken)
            }
        }

        do {
            broadcastEvent(SHIORIEventFactory.updateOtherBegin(
                name: updateBalloon.name,
                path: updateBalloon.directory.path,
                updateType: "balloon",
                reason: updateReason
            ))
            guard let homeURL = ContentNetworkUpdater.homeURL(in: updateBalloon.directory) else {
                throw ContentNetworkUpdateError.invalidHomeURL
            }
            AppLogStore.shared.info("バルーン更新URL: \(homeURL.absoluteString)", category: "Update")
            let updateTarget = ContentUpdateTarget(
                kind: .balloon,
                name: updateBalloon.name,
                rootDirectory: updateBalloon.directory,
                homeURL: homeURL
            )
            let result = try await ContentUpdateJob().run(
                target: updateTarget,
                operation: .update,
                progress: { progress in
                    broadcastOtherUpdateProgress(progress, kind: "balloon", reason: updateReason)
                }
            )
            try reloadInstalledBalloons(preserving: updateBalloon.directory)
            networkSettings.recordContentUpdateSuccess(kind: .balloon, directoryName: directoryName)
            AppLogStore.shared.info(
                result.changedFiles.isEmpty ? "バルーン「\(updateBalloon.name)」は最新です" : "バルーン「\(updateBalloon.name)」を更新しました (\(result.changedFiles.count)ファイル)",
                category: "Update",
                details: result.changedFiles.isEmpty ? nil : result.changedFiles.joined(separator: "\n")
            )
            broadcastEvent(SHIORIEventFactory.updateOtherComplete(
                changedFiles: result.changedFiles,
                updateType: "balloon",
                reason: updateReason
            ))
            if fromContentExplorer {
                await broadcastContentUpdateResults([
                    ContentUpdateEventRecord(
                        name: updateBalloon.name,
                        type: "balloon",
                        succeeded: true,
                        result: String(result.changedFiles.count)
                    )
                ], checkOnly: false, fromContentExplorer: true)
            }
            if !isAutomatic {
                if let statusToken {
                    statusWindowController.hide(token: statusToken)
                }
                let completionToken = statusWindowController.show(
                    result.changedFiles.isEmpty
                        ? "バルーンは最新です"
                        : "バルーンを更新しました（\(result.changedFiles.count)ファイル）"
                )
                try? await Task.sleep(for: .seconds(2))
                statusWindowController.hide(token: completionToken)
            }
        } catch {
            AppLogStore.shared.error(
                "バルーン「\(updateBalloon.name)」の更新に失敗しました: \(error.localizedDescription)",
                category: "Update",
                details: String(describing: error)
            )
            broadcastEvent(SHIORIEventFactory.updateOtherFailure(
                failureReason: updateFailureReason(error),
                failurePath: updateFailurePath(error),
                updateType: "balloon",
                reason: updateReason
            ))
            if fromContentExplorer {
                await broadcastContentUpdateResults([
                    ContentUpdateEventRecord(
                        name: updateBalloon.name,
                        type: "balloon",
                        succeeded: false,
                        result: updateFailureReason(error),
                        failurePath: updateFailurePath(error)
                    )
                ], checkOnly: false, fromContentExplorer: true)
            }
            if !isAutomatic {
                showError(error.localizedDescription)
            }
        }
    }

    private func updateCurrentShell(calledRuntime: CalledGhostRuntime? = nil) async {
        guard !isUpdatingContent else { return }
        guard let updateShell = calledRuntime?.shell ?? selectedShell else { return }
        guard let homeURL = ContentNetworkUpdater.homeURL(in: updateShell.directory) else {
            showError(ContentNetworkUpdateError.invalidHomeURL.localizedDescription)
            return
        }
        isUpdatingContent = true
        defer { isUpdatingContent = false }
        let reason = "manual"
        let statusToken = statusWindowController.show("シェル「\(updateShell.name)」を更新中…")
        defer { statusWindowController.hide(token: statusToken) }
        broadcastEvent(SHIORIEventFactory.updateOtherBegin(
            name: updateShell.name,
            path: updateShell.directory.path,
            updateType: "shell",
            reason: reason
        ))
        do {
            let target = ContentUpdateTarget(
                kind: .shell,
                name: updateShell.name,
                rootDirectory: updateShell.directory,
                homeURL: homeURL
            )
            let result = try await ContentUpdateJob().run(
                target: target,
                operation: .update,
                progress: { progress in
                    broadcastOtherUpdateProgress(progress, kind: "shell", reason: reason)
                }
            )
            if let calledRuntime {
                calledRuntime.select(shell: updateShell)
            } else {
                select(shell: updateShell)
            }
            broadcastEvent(SHIORIEventFactory.updateOtherComplete(
                changedFiles: result.changedFiles,
                updateType: "shell",
                reason: reason
            ))
        } catch {
            broadcastEvent(SHIORIEventFactory.updateOtherFailure(
                failureReason: updateFailureReason(error),
                failurePath: updateFailurePath(error),
                updateType: "shell",
                reason: reason
            ))
            showError(error.localizedDescription)
        }
    }

    private func updateOtherContent(_ options: [String]) async {
        let selectors = options.compactMap { option -> (ContentExplorerKind, String)? in
            guard option.hasPrefix("--"), let separator = option.firstIndex(of: "=") else { return nil }
            let key = String(option[option.index(option.startIndex, offsetBy: 2) ..< separator]).lowercased()
            let value = String(option[option.index(after: separator)...])
            let kind: ContentExplorerKind? = switch key {
            case "balloon": .balloon
            case "shell": .shell
            case "plugin": .plugin
            case "headline": .headline
            default: nil
            }
            return kind.map { ($0, value) }
        }
        let entries = contentExplorerEntries().filter { entry in
            selectors.contains { kind, value in
                entry.kind == kind && matches(value, name: entry.name, directory: entry.directory)
            }
        }
        guard !entries.isEmpty else { return }
        let operation: ContentUpdateOperation = if options.contains(where: {
            $0.caseInsensitiveCompare("--option=checkonly") == .orderedSame
        }) {
            .check
        } else if options.contains(where: {
            $0.caseInsensitiveCompare("--option=recovery") == .orderedSame
        }) {
            .repair
        } else {
            .update
        }
        await runContentExplorerBatch(entries, operation: operation)
    }

    private func broadcastOtherUpdateProgress(
        _ progress: ContentUpdateProgress,
        kind: String,
        reason: String
    ) {
        let event: GhostEvent = switch progress {
        case let .ready(files):
            SHIORIEventFactory.updateOtherReady(files: files, updateType: kind, reason: reason)
        case let .downloadBegin(path, index, total):
            SHIORIEventFactory.updateOtherDownloadBegin(
                path: path,
                index: index,
                total: total,
                updateType: kind,
                reason: reason
            )
        case let .checksumBegin(path, expected, actual):
            SHIORIEventFactory.updateOtherMD5CompareBegin(
                path: path,
                expected: expected,
                actual: actual,
                updateType: kind,
                reason: reason
            )
        case let .checksumComplete(_, expected, actual):
            SHIORIEventFactory.updateOtherMD5CompareComplete(
                expected: expected,
                actual: actual,
                updateType: kind,
                reason: reason
            )
        case let .checksumFailure(_, expected, actual):
            SHIORIEventFactory.updateOtherMD5CompareFailure(
                expected: expected,
                actual: actual,
                updateType: kind,
                reason: reason
            )
        }
        broadcastEvent(event)
    }

    private func reloadInstalledBalloons(preserving selectedDirectory: URL) throws {
        installedBalloons = try balloonLoader.loadInstalled(from: ContentRoot.balloonReadDirectories)
        guard let refreshedSelectedBalloon = installedBalloons.first(where: {
            $0.directory.standardizedFileURL == selectedDirectory.standardizedFileURL
        }) else {
            throw AppError.missingResource("更新後のバルーン")
        }
        balloon = refreshedSelectedBalloon
        for runtime in calledGhosts.values where !runtime.player.isDialogueActive {
            guard let refreshed = installedBalloons.first(where: {
                $0.directory.standardizedFileURL == runtime.balloon.directory.standardizedFileURL
            }) else { continue }
            runtime.select(balloon: refreshed)
        }
        configureContextMenu()
    }

    private func showRSSInput() {
        textInputWindowController.show(.init(
            title: String(localized: "RSS/Atomを取得"),
            prompt: String(localized: "RSSまたはAtomフィードのURL"),
            placeholder: "https://example.com/feed.xml",
            actionTitle: String(localized: "取得"),
            onCommit: { text in
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let url = URL(string: trimmed), url.scheme != nil else {
                    showError(String(localized: "RSS/AtomのURLが不正"))
                    return
                }
                Task { await fetchRSS(url: url) }
            }
        ))
    }

    private func fetchRSS(url: URL) async {
        guard let rssSession = session, let rssBalloon = balloon else { return }
        AppLogStore.shared.info("RSS/Atomフィード取得開始: \(url.absoluteString)", category: "Headline")
        do {
            let siteName = url.host ?? "RSS"
            let beginHandled = await playInstallationEvent(
                SHIORIEventFactory.rssBegin(name: siteName, url: url.absoluteString),
                session: rssSession,
                balloon: rssBalloon
            )
            if !beginHandled {
                _ = await playInstallationEvent(
                    SHIORIEventFactory.headlinesenseBegin(name: siteName, url: url.absoluteString),
                    session: rssSession,
                    balloon: rssBalloon
                )
            }
            let feed = try await RSSFeedClient().fetch(url)
            let feedKey = url.absoluteString
            let fingerprint = RSSFeedClient.updateFingerprint(feed)
            let hasNoUpdate = rssFeedFingerprints[feedKey] == fingerprint
            rssFeedFingerprints[feedKey] = fingerprint
            if hasNoUpdate {
                AppLogStore.shared.info("RSS/Atomフィード更新なし: \(feed.title)", category: "Headline")
                let completeHandled = await playInstallationEvent(
                    SHIORIEventFactory.rssNoUpdate,
                    session: rssSession,
                    balloon: rssBalloon
                )
                if !completeHandled {
                    _ = await playInstallationEvent(
                        SHIORIEventFactory.headlinesenseComplete,
                        session: rssSession,
                        balloon: rssBalloon
                    )
                }
                return
            }
            var references: [Int: String] = [
                0: sanitizeNetworkText(feed.title),
                1: feed.link
            ]
            for (index, item) in feed.items.prefix(50).enumerated() {
                references[index + 2] = [
                    sanitizeNetworkText(item.title), item.link,
                    RSSFeedClient.sspTimestamp(item.published), sanitizeNetworkText(item.author),
                    sanitizeNetworkText(item.summary)
                ].joined(separator: "\u{1}")
            }
            AppLogStore.shared.info("RSS/Atomフィード取得完了: \(feed.title) (\(feed.items.count)件)", category: "Headline")
            let completeHandled = await playInstallationEvent(
                SHIORIEventFactory.rssComplete(references: references),
                session: rssSession,
                balloon: rssBalloon
            )
            if !completeHandled {
                let displayedItems = Array(feed.items.prefix(50))
                for (index, item) in displayedItems.enumerated() {
                    let phase = if displayedItems.count == 1 {
                        "First and Last"
                    } else if index == 0 {
                        "First"
                    } else if index == displayedItems.count - 1 {
                        "Last"
                    } else {
                        "Next"
                    }
                    _ = await playInstallationEvent(
                        SHIORIEventFactory.headlinesenseFind(
                            name: sanitizeNetworkText(feed.title),
                            url: item.link.isEmpty ? feed.link : item.link,
                            phase: phase,
                            headline: sanitizeNetworkText(item.title)
                        ),
                        session: rssSession,
                        balloon: rssBalloon
                    )
                }
            }
        } catch {
            let reason = error is NetworkFetchError ? "can't download" : "can't analyze"
            AppLogStore.shared.error(
                "RSS/Atom取得エラー (\(url.absoluteString)): \(error.localizedDescription)",
                category: "Headline",
                details: String(describing: error)
            )
            let handled = await playInstallationEvent(
                SHIORIEventFactory.rssFailure(reason: reason),
                session: rssSession,
                balloon: rssBalloon
            )
            if !handled {
                let headlineHandled = await playInstallationEvent(
                    SHIORIEventFactory.headlinesenseFailure(reason: reason),
                    session: rssSession,
                    balloon: rssBalloon
                )
                if !headlineHandled {
                    showError(error.localizedDescription)
                }
            }
        }
    }

    private func fetchLegacyHeadline(_ headline: InstalledHeadline) async {
        guard let headlineSession = session, let headlineBalloon = balloon else { return }
        guard let sourceURL = headline.siteURL else {
            AppLogStore.shared.warning("HEADLINEセンサーの取得URLが未設定: \(headline.name)", category: "Headline")
            showError("HEADLINEセンサーの取得URLが設定されていない")
            return
        }
        let usesNativeConfig = ConfigHeadlineSensor.canLoad(headline)
        let windowsConfiguration = ContentRoot.windowsHeadlineConfiguration()
        guard usesNativeConfig || windowsConfiguration != nil else {
            AppLogStore.shared.warning("HEADLINE DLLの実行にWine設定が必要: \(headline.name)", category: "Headline")
            showError("このHEADLINE DLLを使うにはWine設定が必要")
            return
        }
        AppLogStore.shared.info("HEADLINE取得開始: \(headline.name) (\(sourceURL.absoluteString))", category: "Headline")
        _ = await playInstallationEvent(
            SHIORIEventFactory.headlinesenseBegin(
                name: headline.name,
                url: sourceURL.absoluteString
            ),
            session: headlineSession,
            balloon: headlineBalloon
        )

        let cacheURL = ContentRoot.headlineCacheURL(for: headline)
        let incomingURL = cacheURL.deletingLastPathComponent().appending(
            path: "incoming-\(UUID().uuidString).html",
            directoryHint: .notDirectory
        )
        defer { try? FileManager.default.removeItem(at: incomingURL) }
        do {
            try FileManager.default.createDirectory(
                at: cacheURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try await NetworkFetchClient(maximumBytes: 5 * 1024 * 1024).fetch(sourceURL)
            try data.write(to: incomingURL, options: .atomic)
            let items: [HeadlineSensorItem] = try await Task.detached {
                if usesNativeConfig {
                    return try ConfigHeadlineSensor().analyze(
                        headline: headline,
                        oldData: try? Data(contentsOf: cacheURL),
                        newData: data
                    )
                }
                guard let windowsConfiguration else { return [] }
                return try WindowsHeadlineSensor(configuration: windowsConfiguration).analyze(
                    headline: headline,
                    oldFileURL: FileManager.default.fileExists(atPath: cacheURL.path) ? cacheURL : nil,
                    newFileURL: incomingURL
                ).items
            }.value
            try data.write(to: cacheURL, options: .atomic)

            let displayedItems = Array(items.prefix(50))
            AppLogStore.shared.info("HEADLINE取得完了: \(headline.name) (\(displayedItems.count)件)", category: "Headline")
            guard !displayedItems.isEmpty else {
                _ = await playInstallationEvent(
                    SHIORIEventFactory.headlinesenseComplete,
                    session: headlineSession,
                    balloon: headlineBalloon
                )
                return
            }
            for (index, item) in displayedItems.enumerated() {
                let phase = if displayedItems.count == 1 {
                    "First and Last"
                } else if index == 0 {
                    "First"
                } else if index == displayedItems.count - 1 {
                    "Last"
                } else {
                    "Next"
                }
                _ = await playInstallationEvent(
                    SHIORIEventFactory.headlinesenseFind(
                        name: headline.name,
                        url: item.url ?? headline.openURL?.absoluteString ?? sourceURL.absoluteString,
                        phase: phase,
                        headline: sanitizeNetworkText(item.title)
                    ),
                    session: headlineSession,
                    balloon: headlineBalloon
                )
            }
        } catch {
            let reason = error is NetworkFetchError ? "can't download" : "can't analyze"
            AppLogStore.shared.error(
                "HEADLINEセンサーエラー (\(headline.name)): \(error.localizedDescription)",
                category: "Headline",
                details: String(describing: error)
            )
            let handled = await playInstallationEvent(
                SHIORIEventFactory.headlinesenseFailure(reason: reason),
                session: headlineSession,
                balloon: headlineBalloon
            )
            if !handled {
                showError(error.localizedDescription)
            }
        }
    }

    private func selectAndInstallNar() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "nar") ?? .data, .zip]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.prompt = String(localized: "インストール")
        if panel.runModal() == .OK {
            installNars(from: panel.urls)
        }
    }

    private func selectAndImportSSPDirectory() {
        Task {
            let candidates = await Task.detached { SSPInstallationLocator().locate() }.value
            guard !candidates.isEmpty else {
                selectSSPDirectoryManually()
                return
            }
            let alert = NSAlert()
            alert.messageText = String(localized: "SSPが見つかった")
            alert.informativeText = String(localized: "取り込み元を選んで。ゴーストとバルーンをコピーする。同名のコンテンツは上書きしない。")
            let selection = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 520, height: 28))
            for candidate in candidates {
                selection.addItem(withTitle: "\(candidate.environment) — \(candidate.directory.path)")
            }
            alert.accessoryView = selection
            alert.addButton(withTitle: String(localized: "取り込む"))
            alert.addButton(withTitle: String(localized: "別のフォルダを選ぶ…"))
            alert.addButton(withTitle: String(localized: "キャンセル"))
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                let index = selection.indexOfSelectedItem
                if candidates.indices.contains(index) {
                    importSSPContents(from: candidates[index].directory)
                }
            case .alertSecondButtonReturn:
                selectSSPDirectoryManually()
            default: break
            }
        }
    }

    private func selectSSPDirectoryManually() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "選択")
        if panel.runModal() == .OK, let url = panel.url {
            importSSPContents(from: url)
        }
    }

    private func showError(_ message: String) {
        alertController.showError(message)
    }

    private func reloadHeadlines() {
        installedHeadlines = (try? HeadlineCatalog().load(from: ContentRoot.headlineReadDirectories)) ?? []
        configureContextMenu()
    }

    private func reloadPlugins(reportFailureFor requestedID: String? = nil) async {
        pluginInteractionGeneration = UUID()
        textInputWindowController.closePluginInput()
        textAreaWindowController.closePluginInput()
        for runtime in calledGhosts.values {
            runtime.closePluginInputs()
        }
        installedPlugins = (try? PluginCatalog().load(from: ContentRoot.pluginReadDirectories)) ?? []
        let allowsShioriFallback = networkSettings.allowsShioriFallback
        let windows = ContentRoot.windowsDLLSettings
        let stateDirectory = ContentRoot.contentDirectory.appending(path: "State/Plugins")
        let candidates = installedPlugins.filter { plugin in
            guard case .windowsDLL = plugin.runtime else { return true }
            return windows?.isConfiguredPlugin(plugin.moduleURL, directory: plugin.directory) == true ||
                ContentRoot.windowsPluginConfiguration(for: plugin) != nil
        }
        let failures = await pluginRuntime.reload(candidates) { plugin in
            if let windows, let transport = try WindowsEmulatedPluginTransport(plugin: plugin, settings: windows, stateDirectoryURL: stateDirectory) {
                return transport
            }
            let callback = pluginSaoriEventHandler(for: plugin.id)
            switch plugin.runtime {
            case .nativeSHIORI(.kagari):
                return try KagariPluginTransport(
                    plugin: plugin,
                    moduleURLOverride: plugin.moduleURL.pathExtension.lowercased() == "dll" ? nil : plugin.moduleURL,
                    resolver: .init(allowsFallback: allowsShioriFallback)
                )
            case let .nativeSHIORI(nativeKind):
                guard let kind = ConventionalShioriKind(shioriFilename: plugin.moduleURL.lastPathComponent)
                    ?? ConventionalShioriKind(shioriFilename: "\(nativeKind.rawValue).dll"),
                    let module = try UtataneModuleResolver(allowsFallback: allowsShioriFallback)
                    .moduleURL(for: kind, masterDirectoryURL: plugin.directory, declaredModuleFilename: plugin.moduleURL.lastPathComponent)
                else { throw NativeSHIORIPluginError.unsupportedRuntime }
                return try DynamicLibraryPluginTransport(
                    plugin: plugin, stateDirectoryURL: stateDirectory,
                    moduleURLOverride: module,
                    saoriCaller: nativeSaoriRegistry(for: plugin.directory, onEvent: callback),
                    saoriRootURL: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                        .appending(path: "Utatane/NativeSaori"),
                    moduleResolver: .init(allowsFallback: allowsShioriFallback),
                    onInternalSaoriEvent: callback
                )
            case .dynamicLibrary:
                return try DynamicLibraryPluginTransport(
                    plugin: plugin, stateDirectoryURL: stateDirectory,
                    saoriCaller: nativeSaoriRegistry(for: plugin.directory, onEvent: callback),
                    saoriRootURL: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                        .appending(path: "Utatane/NativeSaori"),
                    moduleResolver: .init(allowsFallback: allowsShioriFallback),
                    onInternalSaoriEvent: callback
                )
            case .windowsDLL:
                guard let configuration = ContentRoot.windowsPluginConfiguration(for: plugin) else {
                    throw NativeSHIORIPluginError.unsupportedRuntime
                }
                return try WindowsDLLPluginTransport(configuration: configuration)
            case .unavailable: throw NativeSHIORIPluginError.unsupportedRuntime
            }
        }
        _ = await pluginRuntime.broadcast(event: "version")
        await notifyPluginContent()
        for failure in failures {
            AppLogStore.shared.error(
                "プラグイン「\(failure.plugin.name)」を読み込めませんでした: \(failure.message)",
                category: "Plugin",
                details: failure.plugin.directory.path
            )
            if failure.plugin.id == requestedID {
                showError(failure.plugin.name + "\n" + failure.message)
            }
        }
    }

    private func notifyPluginContent() async {
        let indexed: ([String]) -> [Int: String] = { Dictionary(uniqueKeysWithValues: $0.enumerated().map { ($0.offset, $0.element) }) }
        _ = await pluginRuntime.broadcast(method: "NOTIFY", event: "installedballoonname", references: [0: installedBalloons.map(\.name).joined(separator: "\u{1}")])
        _ = await pluginRuntime.broadcast(method: "NOTIFY", event: "balloonpathlist", references: indexed(ContentRoot.balloonReadDirectories.map { $0.path.hasSuffix("/") ? $0.path : $0.path + "/" }))
        _ = await pluginRuntime.broadcast(method: "NOTIFY", event: "pluginpathlist", references: indexed(ContentRoot.pluginReadDirectories.map(\.path)))
    }

    private func sanitizeNetworkText(_ source: String) -> String {
        source
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\", with: "")
            .filter { character in
                !character.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
            }
            .prefix(4096)
            .description
    }

    private func handleSSTP(_ request: SSTPRequest) async -> SSTPResponse {
        let headerSummary = request.headers.map { "\($0.name): \($0.value)" }.joined(separator: "\n")
        AppLogStore.shared.debug("SSTP \(request.method) \(request.version)", category: "SSTP", details: headerSummary)
        if let command = request.value(for: "Command") {
            if request.method == "EXECUTE" {
                return await handleSSTPExecute(request, command: command)
            }
            return await handleMCPBridgeCommand(
                command,
                ghostID: request.value(for: "Ghost-ID"),
                script: request.value(for: "Script"),
                payload: request.value(for: "Payload")
            )
        }
        guard request.value(for: "Sender") != nil || request.value(for: "User-Agent") != nil else {
            return SSTPResponse(statusCode: 400, reason: "Bad Request")
        }
        guard let target = sstpTarget(for: request) else {
            let explicitlyTargeted = request.value(for: "Ghost") != nil
                || request.value(for: "ReceiverGhostName") != nil || request.value(for: "ReceiverGhostUUID") != nil
            return SSTPResponse(
                statusCode: explicitlyTargeted ? 404 : 503,
                reason: explicitlyTargeted ? "Not Found" : "Service Unavailable"
            )
        }
        let options = Set((request.value(for: "Option") ?? "").lowercased().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
        let owned = request.value(for: "ID") == target.ghost.rootDirectory.lastPathComponent
            || request.value(for: "ID") == SSTPFMORecord.identifier(for: target.ghost.rootDirectory)
        guard target.player.acceptsSSTP(owned: owned, queues: ["SEND", "NOTIFY"].contains(request.method) && options.contains("nobreak")) else {
            return SSTPResponse(statusCode: 409, reason: "Conflict")
        }
        if request.method == "COMMUNICATE" {
            guard target.ghost.allowsSSTPCommunicate else {
                return SSTPResponse(statusCode: 403, reason: "Forbidden")
            }
            return await handleSSTPCommunicate(request, target: target)
        }
        if request.method == "GIVE" {
            return await handleSSTPGive(request, target: target)
        }
        guard ["SEND", "NOTIFY"].contains(request.method) else {
            return SSTPResponse(statusCode: 501, reason: "Not Implemented")
        }
        let activeSession = target.session
        let activeBalloon = target.balloon
        let sstpSender = request.value(for: "Sender") ?? request.value(for: "User-Agent") ?? ""
        guard owned || (sstpQuietUntil.map { $0 <= Date() } ?? true) else {
            return SSTPResponse(statusCode: 409, reason: "Conflict")
        }
        if let until = sstpQuietUntil, until <= Date() {
            sstpQuietUntil = nil
        }
        var script: SakuraScript?
        if let eventID = request.value(for: "Event") {
            var references: [Int: String] = [:]
            for index in 0 ..< 256 {
                guard let value = request.value(for: "Reference\(index)") else { continue }
                references[index] = value
            }
            script = try? await activeSession.handle(event: .shiori(id: eventID, references: references))
        }
        if script == nil, let fallback = selectedSSTPScript(in: request, for: target) {
            script = SakuraScript(rawValue: fallback)
        }
        guard let script else {
            AppLogStore.shared.debug("SSTP: レスポンスなし 204", category: "SSTP")
            return SSTPResponse(statusCode: 204, reason: "No Content")
        }
        AppLogStore.shared.info("SSTPスクリプト再生", category: "SSTP", details: script.rawValue)
        if options.contains("nobreak") {
            target.player.enqueue(script, balloon: activeBalloon, sstpMessage: sstpSender, context: .init(flags: Array(options)))
        } else if let breakEvent = target.player.sstpBreakEvent {
            let breakResponse = try? await activeSession.handle(event: breakEvent)
            if let breakResponse, !breakResponse.rawValue.isEmpty {
                target.player.play(breakResponse, balloon: activeBalloon, sstpMessage: sstpSender, context: .init(flags: Array(options)))
                target.player.enqueue(script, balloon: activeBalloon, sstpMessage: sstpSender, context: .init(flags: Array(options)))
            } else {
                target.player.play(script, balloon: activeBalloon, sstpMessage: sstpSender, context: .init(flags: Array(options)))
            }
        } else {
            target.player.play(script, balloon: activeBalloon, sstpMessage: sstpSender, context: .init(flags: Array(options)))
        }
        return SSTPResponse(script: script.rawValue)
    }

    private typealias SSTPTarget = (
        ghost: InstalledGhost,
        session: GhostSession,
        player: SakuraScriptPlayer,
        balloon: BalloonDefinition,
        shell: InstalledShell
    )

    private func sstpTarget(for request: SSTPRequest) -> SSTPTarget? {
        let requestedName = request.value(for: "ReceiverGhostName") ?? request.value(for: "Ghost")
        let targets: [SSTPTarget] = {
            var result: [SSTPTarget] = []
            if let currentGhost, let session, let balloon, let selectedShell {
                result.append((currentGhost, session, scriptPlayer, balloon, selectedShell))
            }
            result.append(contentsOf: calledGhosts.values.map {
                ($0.ghost, $0.session, $0.player, $0.balloon, $0.shell)
            })
            return result
        }()
        if let uuid = request.value(for: "ReceiverGhostUUID") {
            return targets.first { SSTPFMORecord.matches(identifier: uuid, directory: $0.ghost.rootDirectory) }
        }
        guard let requestedName else {
            return targets.first { $0.ghost.allowsUnspecifiedSSTP }
        }
        return targets.first { target in
            let sakuraName = target.ghost.characterName(for: 0, shell: target.shell)
            return target.ghost.name.caseInsensitiveCompare(requestedName) == .orderedSame
                || sakuraName?.caseInsensitiveCompare(requestedName) == .orderedSame
        }
    }

    private func selectedSSTPScript(in request: SSTPRequest, for target: SSTPTarget) -> String? {
        let sakuraName = target.ghost.characterName(for: 0, shell: target.shell) ?? target.ghost.name
        let keroName = target.ghost.characterName(for: 1, shell: target.shell) ?? ""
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

    private func handleSSTPCommunicate(_ request: SSTPRequest, target: SSTPTarget) async -> SSTPResponse {
        guard let sender = request.value(for: "Sender"), let sentence = request.value(for: "Sentence") else {
            return SSTPResponse(statusCode: 400, reason: "Bad Request")
        }
        var references = [0: sender, 1: sentence]
        for index in 0 ..< 254 where request.value(for: "Reference\(index)") != nil {
            references[index + 2] = request.value(for: "Reference\(index)")
        }
        let conversation = Shiori2Compatibility.Conversation(age: max(0, Int(request.value(for: "Age") ?? "") ?? 0), surface: request.value(for: "Surface"), external: true)
        let script = try? await ExternalSHIORIPersonalityEngine.LegacyContext.$conversation.withValue(conversation) {
            try await target.session.handle(event: .shiori(id: "OnCommunicate", references: references))
        }
        if let script {
            target.player.play(script, balloon: target.balloon, sstpMessage: sender)
            return SSTPResponse(script: script.rawValue)
        }
        return SSTPResponse(statusCode: 204, reason: "No Content")
    }

    private func handleSSTPGive(_ request: SSTPRequest, target: SSTPTarget) async -> SSTPResponse {
        let event: GhostEvent
        if let document = request.value(for: "Document") {
            event = .shiori(id: "OnCommunicate", references: [0: "user", 1: document])
        } else if let song = request.value(for: "Song") {
            event = .shiori(id: "OnMusicPlay", references: [0: song])
        } else {
            return SSTPResponse(statusCode: 400, reason: "Bad Request")
        }
        if let script = try? await target.session.handle(event: event) {
            let sender = request.value(for: "Sender") ?? request.value(for: "User-Agent")
            target.player.play(script, balloon: target.balloon, sstpMessage: sender, context: .init(flags: (request.value(for: "Option") ?? "").lowercased().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }))
            return SSTPResponse(script: script.rawValue)
        }
        return SSTPResponse(statusCode: 204, reason: "No Content")
    }

    private func handleSSTPExecute(_ request: SSTPRequest, command: String) async -> SSTPResponse {
        guard let sender = request.value(for: "Sender") ?? request.value(for: "User-Agent") else {
            return SSTPResponse(statusCode: 400, reason: "Bad Request")
        }
        let parsed = parseSSTPCommand(command, request: request)
        let target = sstpTarget(for: request)
        if request.value(for: "ReceiverGhostUUID") != nil, target == nil {
            return SSTPResponse(statusCode: 404, reason: "Not Found")
        }
        let data: String?
        switch parsed.name.lowercased() {
        case "getfmo":
            data = refreshFMO()
        case "getname":
            guard let target else { return SSTPResponse(statusCode: 503, reason: "Service Unavailable") }
            data = [
                target.ghost.characterName(for: 0, shell: target.shell) ?? target.ghost.name,
                target.ghost.characterName(for: 1, shell: target.shell) ?? ""
            ].joined(separator: ",")
        case "getnames", "getghostnamelist":
            data = model.ghosts.map(\.name).joined(separator: "\r\n")
        case "getstatus":
            guard let target else { return SSTPResponse(statusCode: 503, reason: "Service Unavailable") }
            data = target.player.executionStatus
        case "getghostname": data = target?.ghost.name
        case "getshellname": data = target?.shell.name
        case "getballoonname": data = target?.balloon.name
        case "getversion": data = "Utatane/\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0")"
        case "getshortversion": data = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        case "getshellnamelist": data = target?.ghost.shells.map(\.name).joined(separator: "\r\n")
        case "getballoonnamelist": data = installedBalloons.map(\.name).joined(separator: "\r\n")
        case "getheadlinenamelist": data = installedHeadlines.map(\.name).joined(separator: "\r\n")
        case "getpluginnamelist": data = installedPlugins.map(\.name).joined(separator: "\r\n")
        case "quiet":
            sstpQuietUntil = Date().addingTimeInterval(16)
            return SSTPResponse(statusCode: 204, reason: "No Content")
        case "restore":
            sstpQuietUntil = nil
            return SSTPResponse(statusCode: 204, reason: "No Content")
        case "setcookie":
            guard parsed.parameters.count >= 2 else { return SSTPResponse(statusCode: 400, reason: "Bad Request") }
            sstpCookies[sender, default: [:]][parsed.parameters[0]] = parsed.parameters[1]
            return SSTPResponse(statusCode: 204, reason: "No Content")
        case "getcookie":
            guard let name = parsed.parameters.first else { return SSTPResponse(statusCode: 400, reason: "Bad Request") }
            data = sstpCookies[sender]?[name] ?? ""
        case "getproperty":
            guard let name = parsed.parameters.first else { return SSTPResponse(statusCode: 400, reason: "Bad Request") }
            if let value = target?.player.runtimePropertyValue(for: name) {
                data = value
            } else {
                await registerCurrentGhostProperties()
                data = try? await propertySystem.value(for: name)
            }
        case "setproperty":
            guard parsed.parameters.count >= 2 else { return SSTPResponse(statusCode: 400, reason: "Bad Request") }
            do {
                if try target?.player.setRuntimeProperty(parsed.parameters[1], for: parsed.parameters[0]) != true {
                    try await propertySystem.setValue(parsed.parameters[1], for: parsed.parameters[0])
                }
                return SSTPResponse(statusCode: 204, reason: "No Content")
            } catch {
                return SSTPResponse(statusCode: 420, reason: "Refuse")
            }
        case "compressarchive":
            guard parsed.parameters.count >= 2 else { return SSTPResponse(statusCode: 400, reason: "Bad Request") }
            let options = Array(parsed.parameters.dropFirst(2))
            _ = await handleArchive(.compress(
                archivePath: parsed.parameters[0],
                sourceDirectoryPath: parsed.parameters[1],
                eventID: sstpOption("--event", in: options),
                password: sstpOption("--password", in: options)
            ))
            return SSTPResponse(statusCode: 204, reason: "No Content")
        case "extractarchive":
            guard parsed.parameters.count >= 2 else { return SSTPResponse(statusCode: 400, reason: "Bad Request") }
            let options = Array(parsed.parameters.dropFirst(2))
            _ = await handleArchive(.extract(
                archivePath: parsed.parameters[0],
                destinationPath: parsed.parameters[1],
                eventID: sstpOption("--event", in: options),
                password: sstpOption("--password", in: options)
            ))
            return SSTPResponse(statusCode: 204, reason: "No Content")
        case "moveasync":
            guard let target else { return SSTPResponse(statusCode: 503, reason: "Service Unavailable") }
            await target.player.executeAsynchronousMove(options: parsed.parameters)
            return SSTPResponse(statusCode: 204, reason: "No Content")
        case "dumpsurface":
            guard let target else { return SSTPResponse(statusCode: 503, reason: "Service Unavailable") }
            let archive = SakuraScriptArchiveCommand.dumpSurface(.init(arguments: parsed.parameters))
            if let runtime = calledGhosts[target.ghost.id] {
                _ = await runtime.handleArchive(archive)
            } else {
                _ = await handleArchive(archive)
            }
            return SSTPResponse(statusCode: 204, reason: "No Content")
        case "dumpballoon":
            guard let target else { return SSTPResponse(statusCode: 503, reason: "Service Unavailable") }
            let archive = SakuraScriptArchiveCommand.dumpBalloon(.init(arguments: parsed.parameters))
            if let runtime = calledGhosts[target.ghost.id] {
                _ = await runtime.handleArchive(archive)
            } else {
                _ = await handleArchive(archive)
            }
            return SSTPResponse(statusCode: 204, reason: "No Content")
        default:
            return SSTPResponse(statusCode: 501, reason: "Not Implemented")
        }
        guard let data else { return SSTPResponse(statusCode: 404, reason: "Not Found") }
        return SSTPResponse(additionalData: data)
    }

    private func parseSSTPCommand(_ command: String, request: SSTPRequest) -> (name: String, parameters: [String]) {
        if let open = command.firstIndex(of: "["), command.hasSuffix("]") {
            let name = String(command[..<open])
            let parameters = command[command.index(after: open) ..< command.index(before: command.endIndex)]

            return (name, SakuraScriptParser().splitArguments(String(parameters)))
        }
        let parameters = (0 ..< 256).compactMap { request.value(for: "Reference\($0)") }
        return (command, parameters)
    }

    private func sstpOption(_ name: String, in parameters: [String]) -> String? {
        let prefix = "\(name)="
        return parameters.first(where: { $0.lowercased().hasPrefix(prefix) }).map {
            String($0.dropFirst(prefix.count))
        }
    }

    private func handleMCPBridgeCommand(
        _ command: String,
        ghostID: String?,
        script: String?,
        payload: String? = nil
    ) async -> SSTPResponse {
        let arguments = payload.flatMap { Data(base64Encoded: $0) }.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let runtime = ghostID.flatMap { id in calledGhosts.values.first { $0.ghost.rootDirectory.lastPathComponent == id } }
        let selectsMain = ghostID == nil || ghostID == currentGhost?.rootDirectory.lastPathComponent
        switch command {
        case "GetActiveGhostList":
            return jsonSSTPResponse(activeGhostDescriptions())
        case "GetExpressionTable":
            guard let ghostID,
                  let shell = activeShell(for: ghostID),
                  let definition = try? shellLoader.load(from: shell.directory)
            else { return SSTPResponse(statusCode: 404, reason: "Ghost Not Found") }
            let imageIDs = (try? FileManager.default.contentsOfDirectory(atPath: shell.directory.path))?
                .compactMap(surfaceID(fromImageFilename:)) ?? []
            let aliases = definition.surfaceAliases.flatMap { scope, entries in
                entries.map { name, surfaces in
                    ["scope": scope, "name": name, "surfaces": surfaces] as [String: Any]
                }
            }
            return jsonSSTPResponse([
                "ghost_id": ghostID,
                "shell": shell.name,
                "surfaces": Array(Set(definition.surfaces.keys).union(imageIDs)).sorted(),
                "aliases": aliases
            ])
        case "GetStatus", "GetLog", "RaiseEvent", "Reload", "DumpSurface", "DumpBalloon":
            guard selectsMain || runtime != nil else { return SSTPResponse(statusCode: 404, reason: "Ghost Not Found") }
            guard let ghost = runtime?.ghost ?? currentGhost, let activeSession = runtime?.session ?? session else { return SSTPResponse(statusCode: 503, reason: "Service Unavailable") }
            let player = runtime?.player ?? scriptPlayer
            let activeBalloon = runtime?.balloon ?? balloon
            do {
                switch command {
                case "GetStatus": return jsonSSTPResponse(["ghost_id": ghost.rootDirectory.lastPathComponent, "status": player.executionStatus])
                case "GetLog":
                    let limit = arguments["limit"] as? Int ?? 100
                    guard (1 ... 500).contains(limit) else { throw CocoaError(.fileReadCorruptFile) }
                    let entries = AppLogStore.shared.snapshot().filter { ghostID == nil || $0.ghostName == ghost.name }.suffix(limit)
                    return jsonSSTPResponse(entries.map { ["time": ISO8601DateFormatter().string(from: $0.timestamp), "level": $0.level.rawValue, "category": $0.category, "message": $0.message, "details": $0.details ?? ""] })
                case "RaiseEvent":
                    guard let id = arguments["event"] as? String, !id.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
                    let references = arguments["references"] as? [String] ?? []
                    guard references.count <= 256 else { throw CocoaError(.fileReadCorruptFile) }
                    let response = try await activeSession.handle(event: .shiori(id: id, references: Dictionary(uniqueKeysWithValues: references.enumerated().map { ($0.offset, $0.element) })))
                    if let response, let activeBalloon {
                        player.play(response, balloon: activeBalloon)
                    }
                    return jsonSSTPResponse(["event": id, "script": response?.rawValue ?? ""])
                case "Reload":
                    let actions: [String: SakuraScriptContentAction] = ["ghost": .reloadGhost, "shell": .reloadShell, "balloon": .reloadBalloon, "shiori": .reloadShiori, "makoto": .reloadMakoto]
                    guard let action = actions[arguments["component"] as? String ?? "ghost"] else { throw CocoaError(.fileReadCorruptFile) }
                    player.onContentAction?(action)
                    return jsonSSTPResponse(["accepted": true])
                default:
                    guard let path = arguments["directory"] as? String, !path.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
                    let root = ghost.rootDirectory.resolvingSymlinksInPath().standardizedFileURL
                    let directory = (path.hasPrefix("/") ? URL(fileURLWithPath: path) : root.appending(path: "ghost/master").appending(path: path)).resolvingSymlinksInPath().standardizedFileURL
                    guard directory.path == root.path || directory.path.hasPrefix(root.path + "/") else { throw CocoaError(.fileWriteNoPermission) }
                    let scope = arguments["scope"] as? Int ?? 0
                    guard scope >= 0 else { throw CocoaError(.fileReadCorruptFile) }
                    let prefix = arguments["prefix"] as? String ?? (command == "DumpSurface" ? "surface" : "balloon")
                    let count: Int = if command == "DumpSurface" {
                        try (runtime?.surfaceController ?? surfaceWindowController).dumpSurfaceImages(to: directory, scope: scope, surfaceList: arguments["surface"] as? String, prefix: prefix)
                    } else {
                        try (runtime?.balloonController ?? balloonWindowController).dumpBalloonImage(to: directory, scope: scope, prefix: prefix, hiddenItems: Set(arguments["hide"] as? [String] ?? []))
                    }
                    return jsonSSTPResponse(["directory": directory.path, "count": count])
                }
            } catch { return SSTPResponse(statusCode: 420, reason: "Refuse") }
        case "SakuraScript":
            guard let script else { return SSTPResponse(statusCode: 400, reason: "Script Required") }
            let sakuraScript = SakuraScript(rawValue: script.replacingOccurrences(of: "\\n", with: "\n"))
            if let ghostID, ghostID != currentGhost?.rootDirectory.lastPathComponent {
                guard let runtime = calledGhosts.values.first(where: {
                    $0.ghost.rootDirectory.lastPathComponent == ghostID
                }) else { return SSTPResponse(statusCode: 404, reason: "Ghost Not Found") }
                runtime.player.play(sakuraScript, balloon: runtime.balloon)
            } else if let balloon {
                scriptPlayer.play(sakuraScript, balloon: balloon)
            } else {
                return SSTPResponse(statusCode: 503, reason: "Service Unavailable")
            }
            return SSTPResponse(statusCode: 204, reason: "No Content")
        default:
            return SSTPResponse(statusCode: 400, reason: "Unknown Command")
        }
    }

    private func activeGhostDescriptions() -> [[String: Any]] {
        var ghosts: [(InstalledGhost, InstalledShell?, BalloonDefinition?)] = []
        if let currentGhost {
            ghosts.append((currentGhost, selectedShell, balloon))
        }
        ghosts.append(contentsOf: calledGhosts.values.map { ($0.ghost, $0.shell, $0.balloon) })
        return ghosts.map { ghost, shell, balloon in
            [
                "id": ghost.rootDirectory.lastPathComponent,
                "name": ghost.name,
                "sakura_name": ghost.characters.first(where: { $0.scope == 0 })?.name ?? ghost.name,
                "kero_name": ghost.characters.first(where: { $0.scope == 1 })?.name ?? "",
                "shell": shell?.name ?? "",
                "balloon": balloon?.name ?? ""
            ]
        }
    }

    private func activeShell(for ghostID: String) -> InstalledShell? {
        if currentGhost?.rootDirectory.lastPathComponent == ghostID {
            return selectedShell
        }
        return calledGhosts.values.first {
            $0.ghost.rootDirectory.lastPathComponent == ghostID
        }?.shell
    }

    private func jsonSSTPResponse(_ object: Any) -> SSTPResponse {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8)
        else { return SSTPResponse(statusCode: 500, reason: "Serialization Error") }
        return SSTPResponse(script: json)
    }

    private func surfaceID(fromImageFilename filename: String) -> Int? {
        let name = filename.lowercased()
        guard name.hasPrefix("surface"), name.hasSuffix(".png") else { return nil }
        return Int(name.dropFirst("surface".count).dropLast(".png".count))
    }

    private func installNars(from urls: [URL]) {
        guard !urls.isEmpty else { return }
        let roots = NarInstallationRoots(
            ghostsDirectory: ContentRoot.ghostInstallationDirectory,
            balloonsDirectory: ContentRoot.balloonInstallationDirectory,
            headlinesDirectory: ContentRoot.headlineInstallationDirectory,
            pluginsDirectory: ContentRoot.pluginInstallationDirectory,
            calendarSkinsDirectory: ContentRoot.calendarSkinsDirectory,
            calendarPluginsDirectory: ContentRoot.calendarPluginsDirectory
        )
        let selectedGhostDirectory = currentGhost?.rootDirectory
        let activeGhostDirectories = activeGhostInstallTargets()
        let installSession = session
        let installBalloon = balloon
        Task {
            let statusToken = statusWindowController.show(
                urls.count == 1 ? "NARをインストール中…" : "NARを\(urls.count)件インストール中…"
            )
            defer { statusWindowController.hide(token: statusToken) }
            let securityScopedURLs = urls.filter { $0.startAccessingSecurityScopedResource() }
            defer {
                for url in securityScopedURLs {
                    url.stopAccessingSecurityScopedResource()
                }
                for url in urls where url.lastPathComponent.hasPrefix("utatane-url-drop-") {
                    try? FileManager.default.removeItem(at: url)
                }
            }
            AppLogStore.shared.info("NARインストール開始 (\(urls.count)件)", category: "Install", details: urls.map(\.path).joined(separator: "\n"))
            do {
                _ = await playInstallationEvent(
                    .shiori(id: "OnInstallBegin", references: [:]),
                    session: installSession,
                    balloon: installBalloon
                )
                var installedItems: [NarInstalledItem] = []
                var bootGhostDirectories: [String] = []
                for url in urls {
                    let result = try await Task.detached {
                        try NarInstaller().install(
                            archiveURL: url,
                            roots: roots,
                            selectedGhostDirectory: selectedGhostDirectory,
                            activeGhostDirectories: activeGhostDirectories
                        )
                    }.value
                    installedItems.append(contentsOf: result.items)
                    for item in result.items {
                        lastInstalledContentNames[item.type.rawValue] = item.name
                    }
                    if let bootGhostDirectory = result.bootGhostDirectory {
                        bootGhostDirectories.append(bootGhostDirectory)
                    }
                    let eventTarget = installationEventTarget(acceptedGhostName: result.acceptedGhostName)
                    if let acceptedGhostName = result.acceptedGhostName,
                       eventTarget.session !== installSession
                    {
                        _ = await playInstallationEvent(
                            .shiori(id: "OnInstallReroute", references: [
                                0: acceptedGhostName,
                                1: result.primaryType.rawValue,
                                2: result.items.first?.name ?? ""
                            ]),
                            session: installSession,
                            balloon: installBalloon
                        )
                    }
                    let references = installCompletionReferences(for: result.items)
                    let handled = await playInstallationEvent(
                        .shiori(id: "OnInstallCompleteEx", references: references),
                        session: eventTarget.session,
                        balloon: eventTarget.balloon
                    )
                    if !handled {
                        _ = await playInstallationEvent(
                            .shiori(id: "OnInstallComplete", references: legacyInstallCompletionReferences(for: result)),
                            session: eventTarget.session,
                            balloon: eventTarget.balloon
                        )
                    }
                }
                await model.load()
                let newlyInstalledGhosts = model.ghosts.filter { ghost in
                    installedItems.contains { item in
                        item.type == .ghost && item.url.standardizedFileURL == ghost.rootDirectory.standardizedFileURL
                    }
                }
                let shouldBootNewGhost = await offerMissingModules(for: newlyInstalledGhosts)
                let activeGhostID = currentGhost?.id
                if shouldBootNewGhost, let bootGhostDirectory = bootGhostDirectories.last,
                   let bootGhost = model.ghosts.first(where: {
                       $0.rootDirectory.lastPathComponent.caseInsensitiveCompare(bootGhostDirectory) == .orderedSame
                   })
                {
                    selectedGhostID = bootGhost.id
                } else if shouldBootNewGhost, selectedGhostID == nil {
                    selectedGhostID = model.ghosts.first?.id
                }
                showsOnboarding = model.ghosts.isEmpty
                updateDebugWindowVisibility()
                if let activeGhostID,
                   let refreshedGhost = model.ghosts.first(where: {
                       $0.id.standardizedFileURL == activeGhostID.standardizedFileURL
                   })
                {
                    currentGhost = refreshedGhost
                }
                installedBalloons = try balloonLoader.loadInstalled(from: ContentRoot.balloonReadDirectories)
                calendarWindowController.reloadSkins()
                reloadHeadlines()
                await reloadPlugins()
                configureContextMenu()

                if let lastGhost = installedItems.last(where: { $0.type == .ghost }) {
                    lastGhostName = lastGhost.name
                }
                if let lastObject = installedItems.last {
                    lastObjectName = lastObject.name
                }
                scriptPlayer.updateEnvironmentVariables([
                    "lastghostname": lastGhostName,
                    "lastobjectname": lastObjectName
                ])
                for runtime in calledGhosts.values {
                    runtime.updateEnvironmentVariables([
                        "lastghostname": lastGhostName,
                        "lastobjectname": lastObjectName
                    ])
                }

                AppLogStore.shared.info(
                    "NARインストール完了 (\(installedItems.count)件)",
                    category: "Install",
                    details: installedItems.map { "\($0.type): \($0.name)" }.joined(separator: "\n")
                )
                if urls.count > 1 {
                    _ = await playInstallationEvent(
                        .shiori(id: "OnInstallCompleteAll", references: installCompletionReferences(for: installedItems)),
                        session: installSession,
                        balloon: installBalloon
                    )
                }
                let completionToken = statusWindowController.show(
                    installedItems.count == 1
                        ? "「\(installedItems[0].name)」をインストールした"
                        : "\(installedItems.count)件をインストールした"
                )
                try? await Task.sleep(for: .seconds(2))
                statusWindowController.hide(token: completionToken)
            } catch {
                AppLogStore.shared.error(
                    "NARインストール失敗: \(error.localizedDescription)",
                    category: "Install",
                    details: String(describing: error)
                )
                if case let NarInstallError.refused(accept, type, name) = error {
                    _ = await playInstallationEvent(
                        .shiori(id: "OnInstallRefuse", references: [0: accept, 1: type, 2: name]),
                        session: installSession,
                        balloon: installBalloon
                    )
                } else {
                    _ = await playInstallationEvent(
                        .shiori(id: "OnInstallFailure", references: [0: installFailureReason(error)]),
                        session: installSession,
                        balloon: installBalloon
                    )
                }
                showError(error.localizedDescription)
            }
        }
    }

    private func offerMissingModules(for ghosts: [InstalledGhost]) async -> Bool {
        guard !ghosts.isEmpty else { return true }
        guard !isResolvingGhostModules else { return false }
        isResolvingGhostModules = true
        defer { isResolvingGhostModules = false }
        let supportURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "Utatane")
        let scanner = ContentRoot.moduleRequirements
        for ghost in ghosts {
            do { _ = try GhostModuleDeclaration.read(from: ghost.rootDirectory.appending(path: "ghost/master")) }
            catch {
                showError(String(localized: "必要モジュールの設定を読み込めない。utatane-modules.jsonを確認して。"))
                return false
            }
        }
        var explicitlySelected = Set<URL>()
        do {
            for ghost in ghosts where try GhostShioriSelectionStore().selection(for: ghost.id) != nil {
                explicitlySelected.insert(ghost.id)
            }
        } catch { showError(error.localizedDescription); return false }
        func unresolved(_ catalog: SignedModuleCatalog? = nil) -> [GhostModuleRequirement] {
            var seen = Set<String>()
            return ghosts.flatMap { ghost in
                scanner.unresolved(for: ghost, applicationSupportURL: supportURL, catalog: catalog)
                    .filter { !explicitlySelected.contains(ghost.id) || $0.kind.lowercased() != "shiori" }
            }
            .filter { seen.insert($0.kind + ":" + $0.id).inserted }
        }
        let needsDiscovery = diagnosticModuleCatalog == nil && ghosts.contains { scanner.needsCatalogDiscovery(for: $0, applicationSupportURL: supportURL) }
        guard !unresolved(diagnosticModuleCatalog).isEmpty || needsDiscovery else { return true }
        var offerLocal = !ContentRoot.windowsDLLCandidates(
            ghosts, explicit: explicitlySelected, scanner: scanner, support: supportURL, catalog: diagnosticModuleCatalog
        ).isEmpty
        while !Task.isCancelled {
            var catalog: SignedModuleCatalog?
            var fetchFailure: String?
            if offerLocal {
                // An installed ghost can start offline without waiting for the catalog.
                catalog = diagnosticModuleCatalog
            } else if let client = ModuleCatalogConfiguration.client {
                do { catalog = try await client.fetch(); diagnosticModuleCatalog = catalog }
                catch { fetchFailure = ModuleCatalogFailureMessage.describe(error) }
            } else {
                fetchFailure = String(localized: "設定の接続先を確認するか、手動導入の手順を確認して。")
            }
            guard !Task.isCancelled else { return false }
            let pending = unresolved(catalog)
            guard !pending.isEmpty else { return true }
            let inventory = ModuleCatalogInventory(applicationSupportURL: supportURL)
            let plan = catalog.map { ModuleInstallPlan(moduleIDs: pending.map(\.id), catalog: $0, inventory: inventory, requiredKinds: Dictionary(pending.map { ($0.id, $0.kind) }, uniquingKeysWith: { first, _ in first })) }
            let downloadable = plan?.moduleIDs ?? []
            let manual = pending.filter { !downloadable.contains($0.id) }
            let canUseWine = pending.allSatisfy { $0.sourceDLLURL.flatMap { ContentRoot.windowsDLLConfiguration(for: $0, allowBundledHost: true) } != nil }
            let affectedIDs = ghosts.filter { !scanner.unresolved(for: $0, applicationSupportURL: supportURL, catalog: catalog).isEmpty }.map(\.id.standardizedFileURL)
            // Build grants per file before catalog IDs are coalesced across ghosts.
            let grants = ContentRoot.windowsDLLCandidates(ghosts, explicit: explicitlySelected,
                                                          scanner: scanner, support: supportURL, catalog: catalog)
            let alert = NSAlert()
            if grants.isEmpty {
                alert.messageText = String(localized: "このゴーストに必要なモジュールがありません")
                var lines = pending.map { requirement in
                    let reason = downloadable.contains(requirement.id)
                        ? String(localized: "まとめて導入できる")
                        : moduleRequirementReason(plan?.unavailable.first { $0.id == requirement.id }?.reason)
                    return "\(requirement.kind): \(requirement.displayName) — \(reason)"
                }
                if let fetchFailure {
                    lines.append(fetchFailure)
                }
                alert.informativeText = lines.joined(separator: "\n")
            } else {
                WindowsDLLApprovalView.configure(alert, grants: grants)
            }
            var actions: [String] = []
            func button(_ action: String, _ title: String) {
                actions.append(action); alert.addButton(withTitle: title)
            }
            if !downloadable.isEmpty {
                button("download", String(localized: "まとめてダウンロード"))
            }
            if !grants.isEmpty {
                button("bundled", String(localized: "Windows版を許可して使う"))
                // Return should never authorize execution of downloaded code.
                alert.buttons.last?.keyEquivalent = ""
            }
            if offerLocal, catalog == nil, ModuleCatalogConfiguration.client != nil {
                button("catalog", String(localized: "macOS版を探す"))
            }
            if canUseWine {
                button("wine", String(localized: "Wineで起動"))
            }
            if !manual.isEmpty, grants.isEmpty || catalog != nil {
                button("manual", String(localized: "手動導入の手順"))
            }
            if catalog == nil, grants.isEmpty {
                button("retry", String(localized: "再試行"))
            }
            button("cancel", String(localized: "起動しない"))
            alert.buttons.last?.keyEquivalent = "\u{1b}"
            if !grants.isEmpty, downloadable.isEmpty {
                alert.window.defaultButtonCell = nil
            }
            let answer = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            guard actions.indices.contains(answer) else { return false }
            switch actions[answer] {
            case "catalog": offerLocal = false; continue
            case "bundled":
                do {
                    guard grants == ContentRoot.windowsDLLCandidates(ghosts, explicit: explicitlySelected,
                                                                     scanner: scanner, support: supportURL, catalog: catalog)
                    else { continue }
                    var saved = ContentRoot.windowsDLLApprovals
                    saved.allow(grants)
                    try UserDefaults.standard.set(saved.encoded(), forKey: WindowsDLLApprovals.preferenceKey)
                    winePreferredGhostIDs.subtract(affectedIDs)
                    return true
                } catch {
                    showError(error.localizedDescription)
                    return false
                }
            case "wine": winePreferredGhostIDs.formUnion(affectedIDs); return true
            case "manual": openModuleInstallationInstructions(); return false
            case "retry": continue
            case "download":
                guard let catalog, let client = ModuleCatalogConfiguration.client else { continue }
                let token = statusWindowController.show(String(localized: "モジュールを導入中…"))
                defer { statusWindowController.hide(token: token) }
                do {
                    let manager = ModuleCatalogManager(client: client)
                    _ = try await manager.install(moduleIDs: downloadable, catalog: catalog)
                    winePreferredGhostIDs.subtract(affectedIDs)
                    // Re-scan before startup. A partial batch remains installed;
                    // retry only downloads entries that are still missing.
                } catch {
                    if Task.isCancelled {
                        return false
                    }
                    AppLogStore.shared.error("モジュール導入に失敗", category: "Install", details: String(describing: error))
                    let failure = NSAlert()
                    failure.messageText = String(localized: "モジュールを導入できなかった")
                    failure.informativeText = ModuleCatalogFailureMessage.describe(error)
                    failure.addButton(withTitle: String(localized: "再試行"))
                    failure.addButton(withTitle: String(localized: "起動しない"))
                    if failure.runModal() != .alertFirstButtonReturn {
                        return false
                    }
                }
            default: return false
            }
        }
        return false
    }

    private func moduleRequirementReason(_ reason: ModuleInstallPlan.Reason?) -> String {
        switch reason {
        case .notInCatalog: String(localized: "カタログに掲載がない")
        case .manualOnly, .unsupportedKind: String(localized: "手動導入")
        case .unsupportedPlatform: String(localized: "このMacでは利用不可")
        case nil: String(localized: "カタログを未確認")
        }
    }

    private func openModuleInstallationInstructions() {
        guard let url = URL(string: "https://github.com/opera7133/utatane-modules") else { return }
        NSWorkspace.shared.open(url)
    }

    private func reloadCurrentGhost() {
        guard let activeGhost = currentGhost, !isTransitioningGhost else { return }
        Task {
            await model.load()
            guard let refreshedGhost = model.ghosts.first(where: {
                $0.id.standardizedFileURL == activeGhost.id.standardizedFileURL
            }) else {
                showError("再読み込み対象のゴーストが見つからない: \(activeGhost.name)")
                return
            }
            selectedGhostID = refreshedGhost.id
            await transition(to: refreshedGhost, forceReload: true)
        }
    }

    private func importSSPContents(from url: URL) {
        Task {
            let hasSecurityScope = url.startAccessingSecurityScopedResource()
            defer {
                if hasSecurityScope {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            do {
                let result = try await Task.detached {
                    try SSPContentImporter().importContents(
                        from: url,
                        ghostsDirectory: ContentRoot.ghostInstallationDirectory,
                        balloonsDirectory: ContentRoot.balloonInstallationDirectory
                    )
                }.value
                await model.load()
                let importedGhosts = model.ghosts.filter { ghost in
                    result.ghostDirectories.contains { $0.standardizedFileURL == ghost.rootDirectory.standardizedFileURL }
                }
                let shouldBootImportedGhost = await offerMissingModules(for: importedGhosts)
                installedBalloons = try balloonLoader.loadInstalled(from: ContentRoot.balloonReadDirectories)
                if shouldBootImportedGhost, selectedGhostID == nil {
                    selectedGhostID = importedGhosts.first?.id ?? model.ghosts.first?.id
                }
                showsOnboarding = model.ghosts.isEmpty
                updateDebugWindowVisibility()
            } catch {
                showError(error.localizedDescription)
            }
        }
    }

    private func showContentExplorer(preferredKind: ContentExplorerKind? = nil) {
        contentExplorerController.show(
            entries: contentExplorerEntries(),
            preferredKind: preferredKind,
            onActivate: activateContentExplorerEntry,
            onInstallModules: requestContentExplorerModuleInstallation,
            onCheckUpdate: requestContentExplorerUpdateCheck,
            onUpdate: requestContentExplorerUpdate,
            onCheckUpdates: requestContentExplorerUpdateChecks,
            onUpdateEntries: requestContentExplorerUpdates,
            onRepairEntries: requestContentExplorerRepairs,
            onCancelUpdate: cancelContentExplorerUpdates,
            onInstallModulesForEntries: requestContentExplorerBatchModuleInstallation,
            onRemoveEntries: requestContentExplorerBatchRemoval,
            onRemove: requestContentExplorerRemoval
        )
    }

    private func refreshContentExplorer() {
        guard contentExplorerController.isVisible else { return }
        contentExplorerController.update(entries: contentExplorerEntries())
    }

    private func contentExplorerEntries() -> [ContentExplorerEntry] {
        var entries: [ContentExplorerEntry] = []
        let contentSources = ContentRoot.contentSourceStore.sources
        let supportURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "Utatane")
        let moduleScanner = ContentRoot.moduleRequirements

        for ghost in model.ghosts {
            let missingModules = moduleScanner.unresolved(for: ghost, applicationSupportURL: supportURL)
            let isActive = currentGhost?.id == ghost.id || calledGhosts[ghost.id] != nil
            let updateURL = ContentNetworkUpdater.homeURL(in: ghost.rootDirectory)
            entries.append(ContentExplorerEntry(
                kind: .ghost,
                name: ghost.name,
                detail: [ghost.rootDirectory.lastPathComponent, ghost.legacyDiagnostic].compactMap(\.self).joined(separator: " / "),
                sourceName: contentSourceName(for: ghost.rootDirectory, kind: .ghost, in: contentSources),
                directory: ghost.rootDirectory,
                readmeURL: ghostReadme(ghost)?.url,
                updateURL: updateURL,
                removalContainer: removableContentContainer(for: ghost.rootDirectory, kind: .ghost),
                isActive: isActive,
                canUpdate: !isActive || currentGhost?.id == ghost.id,
                resolvesUpdateURLDynamically: currentGhost?.id == ghost.id,
                missingModuleNames: missingModules.map { "\($0.kind): \($0.displayName)" }
            ))
            for shell in ghost.shells {
                let readme = ReadmeResolver().resolve(
                    contentDirectory: shell.directory,
                    descriptorURL: shell.directory.appending(path: "descript.txt")
                )
                let isActiveShell = (currentGhost?.id == ghost.id && selectedShell?.id == shell.id)
                    || calledGhosts.values.contains {
                        $0.ghost.id == ghost.id && $0.shell.id == shell.id
                    }
                let shellContainer = ghost.rootDirectory.appending(path: "shell", directoryHint: .isDirectory)
                let updateURL = ContentNetworkUpdater.homeURL(in: shell.directory)
                entries.append(ContentExplorerEntry(
                    kind: .shell,
                    name: shell.name,
                    detail: ghost.name,
                    sourceName: contentSourceName(for: ghost.rootDirectory, kind: .ghost, in: contentSources),
                    directory: shell.directory,
                    parentDirectory: ghost.rootDirectory,
                    readmeURL: readme?.url,
                    updateURL: updateURL,
                    removalContainer: removableContentContainer(for: ghost.rootDirectory, kind: .ghost) == nil
                        || isActiveShell ? nil : shellContainer,
                    isActive: isActiveShell,
                    canUpdate: !isActiveShell
                ))
            }
        }

        entries.append(contentsOf: installedBalloons.map { installedBalloon in
            let readme = ReadmeResolver().resolve(
                contentDirectory: installedBalloon.directory,
                descriptorURL: installedBalloon.directory.appending(path: "descript.txt")
            )
            let isActive = balloon?.directory == installedBalloon.directory
                || calledGhosts.values.contains { $0.balloon.directory == installedBalloon.directory }
            let updateURL = ContentNetworkUpdater.homeURL(in: installedBalloon.directory)
            return ContentExplorerEntry(
                kind: .balloon,
                name: installedBalloon.name,
                detail: installedBalloon.directory.lastPathComponent,
                sourceName: contentSourceName(for: installedBalloon.directory, kind: .balloon, in: contentSources),
                directory: installedBalloon.directory,
                readmeURL: readme?.url,
                updateURL: updateURL,
                removalContainer: isActive ? nil : removableContentContainer(
                    for: installedBalloon.directory,
                    kind: .balloon
                ),
                isActive: isActive,
                canUpdate: !isActive || balloon?.directory == installedBalloon.directory
            )
        })

        entries.append(contentsOf: installedHeadlines.map { headline in
            ContentExplorerEntry(
                kind: .headline,
                name: headline.name,
                detail: headline.id.lastPathComponent,
                sourceName: contentSourceName(for: headline.id, kind: .headline, in: contentSources),
                directory: headline.id,
                readmeURL: headline.readmeURL,
                websiteURL: headline.openURL ?? headline.siteURL,
                updateURL: ContentNetworkUpdater.homeURL(in: headline.id),
                removalContainer: removableContentContainer(for: headline.id, kind: .headline)
            )
        })

        entries.append(contentsOf: installedPlugins.map { plugin in
            ContentExplorerEntry(
                kind: .plugin,
                name: plugin.name,
                detail: plugin.author ?? plugin.id,
                sourceName: contentSourceName(for: plugin.directory, kind: .plugin, in: contentSources),
                directory: plugin.directory,
                readmeURL: plugin.readmeURL,
                websiteURL: plugin.authorURL,
                updateURL: plugin.homeURL,
                removalContainer: removableContentContainer(for: plugin.directory, kind: .plugin),
                canActivate: canActivate(plugin)
            )
        })

        return entries.sorted { lhs, rhs in
            if lhs.kind != rhs.kind {
                let lhsIndex = ContentExplorerKind.allCases.firstIndex(of: lhs.kind) ?? 0
                let rhsIndex = ContentExplorerKind.allCases.firstIndex(of: rhs.kind) ?? 0
                return lhsIndex < rhsIndex
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    private func contentSourceName(
        for directory: URL,
        kind: ContentSourceKind,
        in sources: [ContentSource]
    ) -> String? {
        let path = directory.standardizedFileURL.path
        return sources
            .filter { $0.kind == kind }
            .sorted { $0.priority < $1.priority }
            .first { source in
                let rootPath = source.directory.standardizedFileURL.path
                return path == rootPath || path.hasPrefix(rootPath + "/")
            }?.name
    }

    private func removableContentContainer(for directory: URL, root: URL) -> URL? {
        SafeContentTrash.isDirectChild(directory, of: root) ? root : nil
    }

    private func removableContentContainer(for directory: URL, kind: ContentSourceKind) -> URL? {
        ContentRoot.contentSourceStore.enabledDirectories(for: kind).first {
            removableContentContainer(for: directory, root: $0) != nil
        }
    }

    private func activateContentExplorerEntry(_ entry: ContentExplorerEntry) {
        switch entry.kind {
        case .ghost:
            selectedGhostID = entry.directory
        case .shell:
            guard let ghost = model.ghosts.first(where: { $0.id == entry.parentDirectory }),
                  let shell = ghost.shells.first(where: { $0.id == entry.directory })
            else { return }
            if currentGhost?.id == ghost.id {
                select(shell: shell)
            } else {
                selectionStore.setShellDirectoryName(shell.directory.lastPathComponent, for: ghost.id)
                selectedGhostID = ghost.id
            }
        case .balloon:
            guard let selectedBalloon = installedBalloons.first(where: {
                $0.directory == entry.directory
            }) else { return }
            select(balloon: selectedBalloon)
        case .headline:
            guard let headline = installedHeadlines.first(where: { $0.id == entry.directory }) else { return }
            activate(headline)
        case .plugin:
            guard let plugin = installedPlugins.first(where: { $0.directory == entry.directory }) else { return }
            activate(plugin)
        }
    }

    private func requestContentExplorerModuleInstallation(_ entry: ContentExplorerEntry) {
        guard let ghost = model.ghosts.first(where: { $0.id == entry.directory }) else { return }
        Task {
            if await offerMissingModules(for: [ghost]) {
                selectedGhostID = ghost.id
            }
            refreshContentExplorer()
        }
    }

    private func requestContentExplorerBatchModuleInstallation(_ entries: [ContentExplorerEntry]) {
        let directories = Set(entries.map(\.directory))
        let ghosts = model.ghosts.filter { directories.contains($0.id) }
        guard !ghosts.isEmpty else { return }
        Task {
            _ = await offerMissingModules(for: ghosts)
            refreshContentExplorer()
        }
    }

    private func requestContentExplorerBatchRemoval(_ requested: [ContentExplorerEntry]) {
        guard !isTransitioningGhost, !isRemovingContentExplorerEntries else { return }
        let current = Dictionary(uniqueKeysWithValues: contentExplorerEntries().map { ($0.id, $0) })
        var seen = Set<String>()
        let entries = requested.compactMap { current[$0.id] }
            .filter { $0.removalContainer != nil && seen.insert($0.id).inserted }
            .sorted { lhs, rhs in
                let left = lhs.directory == currentGhost?.rootDirectory ? 2 : (lhs.isActive ? 1 : 0)
                let right = rhs.directory == currentGhost?.rootDirectory ? 2 : (rhs.isActive ? 1 : 0)
                return left == right ? lhs.id < rhs.id : left < right
            }
        guard !entries.isEmpty,
              alertController.confirmContentRemoval(name: entries.map(\.name).joined(separator: "\n"),
                                                    kind: entries[0].kind.title) else { return }
        isRemovingContentExplorerEntries = true
        Task {
            defer { isRemovingContentExplorerEntries = false }
            for entry in entries {
                await removeContentExplorerEntry(entry, asksConfirmation: false)
            }
        }
    }

    private func requestContentExplorerRemoval(_ entry: ContentExplorerEntry) {
        Task { await removeContentExplorerEntry(entry, asksConfirmation: true) }
    }

    private func requestContentExplorerUpdateCheck(_ entry: ContentExplorerEntry) {
        Task { await checkContentExplorerEntryUpdate(entry) }
    }

    private func requestContentExplorerUpdate(_ entry: ContentExplorerEntry) {
        Task { await updateContentExplorerEntry(entry) }
    }

    private func requestContentExplorerUpdateChecks(_ entries: [ContentExplorerEntry]) {
        startContentExplorerBatch(entries, operation: .check)
    }

    private func requestContentExplorerUpdates(_ entries: [ContentExplorerEntry]) {
        startContentExplorerBatch(entries, operation: .update)
    }

    private func requestContentExplorerRepairs(_ entries: [ContentExplorerEntry]) {
        startContentExplorerBatch(entries, operation: .repair)
    }

    private func startContentExplorerBatch(
        _ entries: [ContentExplorerEntry],
        operation: ContentUpdateOperation
    ) {
        guard contentUpdateTask == nil, !isUpdatingContent else { return }
        contentUpdateTask = Task {
            await runContentExplorerBatch(entries, operation: operation)
            contentUpdateTask = nil
        }
    }

    private func cancelContentExplorerUpdates() {
        contentUpdateTask?.cancel()
    }

    private func runContentExplorerBatch(
        _ entries: [ContentExplorerEntry],
        operation: ContentUpdateOperation
    ) async {
        let candidates = entries.filter { entry in
            entry.hasUpdateAction && (operation == .check || entry.canUpdate)
        }
        guard !isUpdatingContent, !candidates.isEmpty else { return }

        isUpdatingContent = true
        contentExplorerController.setUpdateState(isUpdating: true, status: "準備中…")
        let statusToken = statusWindowController.show("\(candidates.count)項目を処理中…")
        defer {
            isUpdatingContent = false
            contentExplorerController.setUpdateState(isUpdating: false)
            statusWindowController.hide(token: statusToken)
        }

        let targets: [ContentUpdateTarget]
        do {
            var resolvedTargets: [ContentUpdateTarget] = []
            for entry in candidates {
                try Task.checkCancellation()
                try await resolvedTargets.append(contentUpdateTarget(for: entry))
            }
            try Task.checkCancellation()
            targets = resolvedTargets
        } catch is CancellationError {
            return
        } catch {
            showError(error.localizedDescription)
            return
        }

        if operation != .check, candidates.contains(where: { $0.kind == .plugin }) {
            await pluginRuntime.unloadAll()
        }
        do {
            let result = try await ContentUpdateBatchJob().run(
                targets: targets,
                operation: operation,
                progress: { progress in
                    switch progress {
                    case let .targetBegin(target, index, total, attempt):
                        let retry = attempt > 1 ? "（再試行 \(attempt)）" : ""
                        contentExplorerController.setUpdateState(
                            isUpdating: true,
                            status: "\(index + 1)/\(total) \(target.name)\(retry)"
                        )
                    case let .targetProgress(target, itemProgress):
                        broadcastOtherUpdateProgress(
                            itemProgress,
                            kind: target.kind.rawValue,
                            reason: operation == .check ? "check" : operation == .repair ? "repair" : "manual"
                        )
                    case let .targetRetry(target, _, failureDescription):
                        AppLogStore.shared.warning(
                            "「\(target.name)」の更新処理を再試行します",
                            category: "Update",
                            details: failureDescription
                        )
                    case .targetComplete, .targetFailure:
                        break
                    }
                }
            )
            let resultRecords = result.items.map { item in
                ContentUpdateEventRecord(
                    name: item.target.name,
                    type: item.target.kind.rawValue,
                    succeeded: item.succeeded,
                    result: item.result.map { String($0.changedFiles.count) }
                        ?? item.failureReason
                        ?? "fileio",
                    failurePath: item.failurePath
                )
            }
            await broadcastContentUpdateResults(
                resultRecords,
                checkOnly: operation == .check,
                fromContentExplorer: operation != .check
            )
            if operation != .check {
                for kind in Set(candidates.map(\.kind)) {
                    await reloadContentCatalog(kind: kind)
                }
                configureContextMenu()
                refreshContentExplorer()
            }
            let summary = "\(result.succeededCount)件完了、\(result.failedCount)件失敗"
            AppLogStore.shared.info(
                "一括更新処理: \(summary)",
                category: "Update",
                details: result.items.compactMap { item in
                    item.failureDescription.map { "\(item.target.name): \($0)" }
                }.joined(separator: "\n")
            )
            if result.failedCount > 0 {
                showError("一括更新処理で\(result.failedCount)件失敗しました。開発用パレットのログを確認してください。")
            }
        } catch is CancellationError {
            AppLogStore.shared.info("一括更新処理を中止しました", category: "Update")
        } catch {
            AppLogStore.shared.error(
                "一括更新処理に失敗しました: \(error.localizedDescription)",
                category: "Update",
                details: String(describing: error)
            )
            showError(error.localizedDescription)
        }
    }

    private func contentUpdateTarget(for entry: ContentExplorerEntry) async throws -> ContentUpdateTarget {
        let homeURL: URL
        if let configured = entry.updateURL {
            homeURL = configured
        } else if entry.kind == .ghost,
                  currentGhost?.rootDirectory == entry.directory,
                  let session,
                  let value = try await session.handle(event: .shiori(id: "On_homeurl", references: [:])),
                  let configured = URL(string: value.rawValue.trimmingCharacters(in: .whitespacesAndNewlines))
        {
            homeURL = configured
        } else {
            throw ContentNetworkUpdateError.invalidHomeURL
        }
        return ContentUpdateTarget(
            kind: contentUpdateKind(for: entry.kind),
            name: entry.name,
            rootDirectory: entry.directory,
            homeURL: homeURL
        )
    }

    private func checkContentExplorerEntryUpdate(_ entry: ContentExplorerEntry) async {
        guard !isUpdatingContent, entry.hasUpdateAction else { return }
        if entry.kind == .ghost, currentGhost?.rootDirectory == entry.directory {
            await checkCurrentGhostUpdate()
            return
        }
        guard let homeURL = entry.updateURL else { return }

        isUpdatingContent = true
        let statusToken = statusWindowController.show("「\(entry.name)」の更新を確認中…")
        defer {
            isUpdatingContent = false
            statusWindowController.hide(token: statusToken)
        }

        do {
            let target = ContentUpdateTarget(
                kind: contentUpdateKind(for: entry.kind),
                name: entry.name,
                rootDirectory: entry.directory,
                homeURL: homeURL
            )
            let result = try await ContentUpdateJob().run(target: target, operation: .check)
            broadcastEvent(SHIORIEventFactory.updateCheckComplete(
                changedFiles: result.changedFiles,
                updateType: entry.kind.rawValue
            ))
            await broadcastContentUpdateResult(
                entry: entry,
                checkOnly: true,
                succeeded: true,
                result: String(result.changedFiles.count)
            )
            AppLogStore.shared.info(
                result.changedFiles.isEmpty
                    ? "「\(entry.name)」は最新です（確認のみ）"
                    : "「\(entry.name)」に\(result.changedFiles.count)件の更新があります",
                category: "Update",
                details: result.changedFiles.isEmpty ? nil : result.changedFiles.joined(separator: "\n")
            )
        } catch {
            let failureReason = updateFailureReason(error)
            broadcastEvent(SHIORIEventFactory.updateCheckFailure(failureReason: failureReason))
            await broadcastContentUpdateResult(
                entry: entry,
                checkOnly: true,
                succeeded: false,
                result: failureReason,
                failurePath: updateFailurePath(error)
            )
            AppLogStore.shared.error(
                "「\(entry.name)」の更新確認に失敗しました: \(error.localizedDescription)",
                category: "Update",
                details: String(describing: error)
            )
            showError(error.localizedDescription)
        }
    }

    private func broadcastContentUpdateResult(
        entry: ContentExplorerEntry,
        checkOnly: Bool,
        succeeded: Bool,
        result: String,
        failurePath: String? = nil,
        fromContentExplorer: Bool = false
    ) async {
        let record = ContentUpdateEventRecord(
            name: entry.name,
            type: entry.kind.rawValue,
            succeeded: succeeded,
            result: result,
            failurePath: failurePath
        )
        await broadcastContentUpdateResults(
            [record],
            checkOnly: checkOnly,
            fromContentExplorer: fromContentExplorer
        )
    }

    private func broadcastContentUpdateResults(
        _ records: [ContentUpdateEventRecord],
        checkOnly: Bool,
        fromContentExplorer: Bool = false
    ) async {
        if fromContentExplorer, !checkOnly {
            let event = SHIORIEventFactory.updateResultExplorer(
                records: records.map(\.legacyValue)
            )
            if let session, let balloon {
                _ = await playInstallationEvent(event, session: session, balloon: balloon)
            }
            for runtime in calledGhosts.values {
                runtime.send(event)
            }
            return
        }
        let extended = SHIORIEventFactory.updateResultExtended(
            records: records.map(\.extendedValue),
            checkOnly: checkOnly
        )
        let legacy = SHIORIEventFactory.updateResultLegacy(
            records: records.map(\.legacyValue),
            checkOnly: checkOnly
        )
        if let session, let balloon {
            let handled = await playInstallationEvent(extended, session: session, balloon: balloon)
            if !handled {
                _ = await playInstallationEvent(legacy, session: session, balloon: balloon)
            }
        }
        for runtime in calledGhosts.values {
            runtime.send(extended, fallingBackTo: legacy)
        }
    }

    private func updateContentExplorerEntry(_ entry: ContentExplorerEntry) async {
        guard !isUpdatingContent, entry.canUpdate else { return }

        if entry.kind == .ghost, currentGhost?.rootDirectory == entry.directory {
            await updateCurrentGhost(fromContentExplorer: true)
            refreshContentExplorer()
            return
        }
        if entry.kind == .balloon, balloon?.directory == entry.directory {
            await updateCurrentBalloon(fromContentExplorer: true)
            refreshContentExplorer()
            return
        }
        if entry.kind == .plugin,
           let plugin = installedPlugins.first(where: { $0.directory == entry.directory })
        {
            await update(plugin: plugin, fromContentExplorer: true)
            refreshContentExplorer()
            return
        }

        guard !entry.isActive, let homeURL = entry.updateURL else { return }
        isUpdatingContent = true
        let reason = "manual"
        let statusToken = statusWindowController.show("「\(entry.name)」を更新中…")
        defer {
            isUpdatingContent = false
            statusWindowController.hide(token: statusToken)
        }

        broadcastEvent(SHIORIEventFactory.updateOtherBegin(
            name: entry.name,
            path: entry.directory.path,
            updateType: entry.kind.rawValue,
            reason: reason
        ))
        do {
            let target = ContentUpdateTarget(
                kind: contentUpdateKind(for: entry.kind),
                name: entry.name,
                rootDirectory: entry.directory,
                homeURL: homeURL
            )
            let result = try await ContentUpdateJob().run(
                target: target,
                operation: .update,
                progress: { progress in
                    broadcastOtherUpdateProgress(
                        progress,
                        kind: entry.kind.rawValue,
                        reason: reason
                    )
                }
            )
            await reloadContentCatalog(kind: entry.kind)
            configureContextMenu()
            refreshContentExplorer()
            AppLogStore.shared.info(
                result.changedFiles.isEmpty
                    ? "「\(entry.name)」は最新です"
                    : "「\(entry.name)」を更新しました (\(result.changedFiles.count)ファイル)",
                category: "Update",
                details: result.changedFiles.isEmpty ? nil : result.changedFiles.joined(separator: "\n")
            )
            broadcastEvent(SHIORIEventFactory.updateOtherComplete(
                changedFiles: result.changedFiles,
                updateType: entry.kind.rawValue,
                reason: reason
            ))
            await broadcastContentUpdateResult(
                entry: entry,
                checkOnly: false,
                succeeded: true,
                result: String(result.changedFiles.count),
                fromContentExplorer: true
            )
        } catch {
            AppLogStore.shared.error(
                "「\(entry.name)」の更新に失敗しました: \(error.localizedDescription)",
                category: "Update",
                details: String(describing: error)
            )
            broadcastEvent(SHIORIEventFactory.updateOtherFailure(
                failureReason: updateFailureReason(error),
                failurePath: updateFailurePath(error),
                updateType: entry.kind.rawValue,
                reason: reason
            ))
            await broadcastContentUpdateResult(
                entry: entry,
                checkOnly: false,
                succeeded: false,
                result: updateFailureReason(error),
                failurePath: updateFailurePath(error),
                fromContentExplorer: true
            )
            showError(error.localizedDescription)
        }
    }

    private func contentUpdateKind(for kind: ContentExplorerKind) -> ContentUpdateTarget.Kind {
        switch kind {
        case .ghost: .ghost
        case .shell: .shell
        case .balloon: .balloon
        case .headline: .headline
        case .plugin: .plugin
        }
    }

    private func requestSelfVanish(
        calledRuntime: CalledGhostRuntime?,
        replacement: String?,
        asksConfirmation: Bool
    ) {
        guard let ghost = calledRuntime?.ghost ?? currentGhost,
              let removalContainer = removableContentContainer(for: ghost.rootDirectory, kind: .ghost)
        else {
            showError("このゴーストはUtataneが管理する削除可能な場所にないため、アンインストールできない。")
            return
        }
        let entry = ContentExplorerEntry(
            kind: .ghost,
            name: ghost.name,
            detail: ghost.rootDirectory.lastPathComponent,
            directory: ghost.rootDirectory,
            removalContainer: removalContainer,
            isActive: true
        )
        Task {
            await removeContentExplorerEntry(
                entry,
                asksConfirmation: asksConfirmation,
                preferredReplacement: replacement,
                calledRuntime: calledRuntime
            )
        }
    }

    private func removeContentExplorerEntry(
        _ entry: ContentExplorerEntry,
        asksConfirmation: Bool,
        preferredReplacement: String? = nil,
        calledRuntime explicitCalledRuntime: CalledGhostRuntime? = nil
    ) async {
        guard let removalContainer = entry.removalContainer else { return }
        guard entry.kind != .ghost || !isTransitioningGhost else { return }
        let ghost = entry.kind == .ghost
            ? model.ghosts.first(where: { $0.rootDirectory == entry.directory })
            : nil
        let calledRuntime = explicitCalledRuntime
            ?? ghost.flatMap { calledGhosts[$0.id] }
        let isCurrentGhost = ghost?.id == currentGhost?.id && calledRuntime == nil

        if entry.kind == .ghost, asksConfirmation {
            if let calledRuntime {
                calledRuntime.player.cancel()
                await calledRuntime.prepareVanish()
            } else if isCurrentGhost {
                scriptPlayer.cancel()
                await playCurrentVanishEvent("OnVanishSelecting")
            }
        }

        if asksConfirmation, !alertController.confirmContentRemoval(
            name: entry.name,
            kind: entry.kind.title
        ) {
            if entry.kind == .ghost {
                if let calledRuntime {
                    await calledRuntime.cancelVanish()
                } else if isCurrentGhost {
                    await playCurrentVanishEvent("OnVanishCancel")
                }
            }
            return
        }

        do {
            if let ghost, isCurrentGhost {
                try await vanishCurrentGhost(
                    ghost,
                    removalContainer: removalContainer,
                    preferredReplacement: preferredReplacement
                )
            } else if let ghost, let calledRuntime {
                try await vanishCalledGhost(
                    ghost,
                    runtime: calledRuntime,
                    removalContainer: removalContainer
                )
            } else {
                try SafeContentTrash().moveToTrash(entry.directory, directChildOf: removalContainer)
                await reloadContentCatalog(kind: entry.kind)
            }
            AppLogStore.shared.info(
                "「\(entry.name)」をゴミ箱へ移動しました",
                category: "Content"
            )
        } catch {
            showError(error.localizedDescription)
        }
        configureContextMenu()
        refreshContentExplorer()
    }

    private func playCurrentVanishEvent(_ eventID: String) async {
        guard let session, let balloon,
              let script = try? await session.handle(event: .shiori(id: eventID, references: [:]))
        else { return }
        await scriptPlayer.playAndWait(script, balloon: balloon)
    }

    private func vanishCurrentGhost(
        _ ghost: InstalledGhost,
        removalContainer: URL,
        preferredReplacement: String?
    ) async throws {
        guard !isTransitioningGhost else { return }
        httpRequests.cancel(reportFailure: false)
        isTransitioningGhost = true
        defer {
            isTransitioningGhost = false
            if session != nil {
                scriptPlayer.keyboardGamepad.activate()
            }
        }

        let vanishScript = await closeCurrentGhost(reason: .vanish)
        guard !scriptPlayer.didCancelVanishPlayback else { return }
        clearCurrentGhostPresentation()
        do {
            try SafeContentTrash().moveToTrash(ghost.rootDirectory, directChildOf: removalContainer)
        } catch {
            _ = await activate(ghost, startup: .boot)
            selectedGhostID = ghost.id
            throw error
        }

        await model.load()
        showsOnboarding = model.ghosts.isEmpty
        let replacement = preferredReplacement.flatMap { target in
            model.ghosts.first { matches(target, name: $0.name, directory: $0.rootDirectory) }
        } ?? model.ghosts.first
        guard let replacement else {
            selectedGhostID = nil
            showGhostPicker(requiresSelection: true)
            return
        }
        switch await activate(replacement, startup: .vanished(from: ghost, script: vanishScript)) {
        case .success:
            selectedGhostID = replacement.id
        case let .failure(error):
            selectedGhostID = nil
            throw error
        }
    }

    private func vanishCalledGhost(
        _ ghost: InstalledGhost,
        runtime: CalledGhostRuntime,
        removalContainer: URL
    ) async throws {
        let vanishScript = await runtime.stopForVanish()
        guard !runtime.player.didCancelVanishPlayback else { return }
        calledGhosts[ghost.id] = nil
        shioriActive.remove(ghost.id)
        refreshFMO()
        do {
            try SafeContentTrash().moveToTrash(ghost.rootDirectory, directChildOf: removalContainer)
        } catch {
            call(ghost)
            throw error
        }
        await model.load()
        await notifyOtherGhostVanished(ghost, vanishScript: vanishScript)
    }

    private func notifyOtherGhostVanished(_ ghost: InstalledGhost, vanishScript: String) async {
        let references = [
            0: ghost.characters.first(where: { $0.scope == 0 })?.name ?? ghost.name,
            1: vanishScript,
            2: ghost.name
        ]
        if let session, let balloon {
            var mainReferences = references
            mainReferences[7] = selectedShell?.name ?? ""
            let otherScript = try? await session.handle(event: .shiori(
                id: "OnOtherGhostVanished",
                references: mainReferences
            ))
            if let otherScript {
                scriptPlayer.play(otherScript, balloon: balloon)
            } else if let fallback = try? await session.handle(event: .shiori(
                id: "OnVanished",
                references: mainReferences
            )) {
                scriptPlayer.play(fallback, balloon: balloon)
            }
        }
        for runtime in calledGhosts.values {
            await runtime.notifyOtherGhostVanished(references: references)
        }
    }

    private func clearCurrentGhostPresentation() {
        scriptPlayer.cancel()
        surfaceWindowController.resetContent()
        balloonWindowController.resetContent()
        speechHistoryPresenter?.discard()
        speechHistoryPresenter = nil
        speechHistoryWindowController.close()
        httpRequests.cancel(reportFailure: false)
        clearMainSession()
        currentGhost = nil
        selectedShell = nil
        balloon = nil
        selectedGhostID = nil
    }

    private func reloadContentCatalog(kind: ContentExplorerKind) async {
        switch kind {
        case .ghost, .shell:
            await model.load()
        case .balloon:
            installedBalloons = (try? balloonLoader.loadInstalled(
                from: ContentRoot.balloonReadDirectories
            )) ?? []
        case .headline:
            reloadHeadlines()
        case .plugin:
            await reloadPlugins()
        }
    }

    private func showContentFolder() {
        do {
            try FileManager.default.createDirectory(
                at: ContentRoot.contentDirectory,
                withIntermediateDirectories: true
            )
            NSWorkspace.shared.open(ContentRoot.contentDirectory)
        } catch {
            showError(error.localizedDescription)
        }
    }

    private func playInstallationEvent(
        _ event: GhostEvent,
        session: GhostSession?,
        balloon: BalloonDefinition?
    ) async -> Bool {
        guard let session, let balloon else { return false }
        do {
            guard let script = try await session.handle(event: event) else { return false }
            scriptPlayer.play(script, balloon: balloon)
            return true
        } catch {
            return false
        }
    }

    private func installFailureReason(_ error: Error) -> String {
        guard let error = error as? NarInstallError else { return "unsupported" }
        switch error {
        case .unreadableArchive, .commandFailed, .symbolicLink, .unsafeEntry,
             .tooManyEntries, .extractedContentTooLarge:
            return "extraction"
        case .missingInstallFile, .ambiguousInstallFile, .unsupportedTextEncoding,
             .invalidDirectoryName, .missingSourceDirectory, .shellRequiresGhost,
             .supplementRequiresGhost:
            return "invalid type"
        case .unsupportedType, .missingArchive, .archiveTooLarge, .destinationExists, .refused:
            return "unsupported"
        }
    }

    private func activeGhostInstallTargets() -> [String: URL] {
        var targets: [String: URL] = [:]
        func add(_ ghost: InstalledGhost) {
            targets[ghost.name] = ghost.rootDirectory
            for character in ghost.characters {
                if let name = character.name, !name.isEmpty {
                    targets[name] = ghost.rootDirectory
                }
            }
        }
        if let currentGhost {
            add(currentGhost)
        }
        for runtime in calledGhosts.values {
            add(runtime.ghost)
        }
        return targets
    }

    private func installationEventTarget(
        acceptedGhostName: String?
    ) -> (session: GhostSession?, balloon: BalloonDefinition?) {
        guard let acceptedGhostName else { return (session, balloon) }
        if let currentGhost, ghost(currentGhost, matches: acceptedGhostName) {
            return (session, balloon)
        }
        if let runtime = calledGhosts.values.first(where: { ghost($0.ghost, matches: acceptedGhostName) }) {
            return (runtime.session, runtime.balloon)
        }
        return (session, balloon)
    }

    private func installCompletionReferences(for items: [NarInstalledItem]) -> [Int: String] {
        let separator = "\u{1}"
        return [
            0: items.map(\.type.rawValue).joined(separator: separator),
            1: items.map(\.name).joined(separator: separator),
            2: items.map(\.url.path).joined(separator: separator)
        ]
    }

    private func legacyInstallCompletionReferences(for result: NarInstallResult) -> [Int: String] {
        let identifier = result.items.count > 1 && result.items.contains(where: { $0.type == .balloon })
            ? "\(result.primaryType.rawValue) with balloon"
            : result.primaryType.rawValue
        return [
            0: identifier,
            1: result.items.first?.name ?? "",
            2: result.items.dropFirst().first?.name ?? ""
        ]
    }

    private func requestApplicationTermination(
        reason: String,
        menuScope: Int,
        windowScope: Int
    ) {
        applicationDelegate.runtimeTasks.stop()
        sstpServer.stop()
        ipMessengerWindowController.stop()
        networkStatusMonitor.stop()
        Task {
            for runtime in Array(calledGhosts.values) + Array(cachedCalledGhosts.values) {
                _ = await runtime.stopForApplicationTermination(
                    reason: reason,
                    menuScope: menuScope,
                    windowScope: windowScope
                )
            }
            for id in Array(calledGhosts.keys) + Array(cachedCalledGhosts.keys) {
                shioriActive.remove(id)
            }
            calledGhosts.removeAll()
            refreshFMO()
            cachedCalledGhosts.removeAll()
            _ = await closeCurrentGhost(reason: .closeAll(
                reason: reason,
                menuScope: menuScope,
                windowScope: windowScope
            ))
            scriptPlayer.cancel()
            surfaceWindowController.hideAll()
            await pluginRuntime.unloadAll()
            applicationDelegate.completeTermination()
        }
    }
}

func desktopWallpaperGhostEvent(_ event: DesktopWallpaperChangeEvent) -> GhostEvent {
    switch event.delivery {
    case .event:
        .shiori(id: "OnDesktopWallpaperChange", references: event.references)
    case .notification:
        .notification(id: "OnDesktopWallpaperChange", references: event.references)
    }
}

@MainActor
func startupInformationEvents(
    ghost: InstalledGhost,
    shell: InstalledShell,
    balloon: BalloonDefinition,
    shellDefinition: ShellDefinition,
    installedGhosts: [InstalledGhost]? = nil,
    installedBalloons: [BalloonDefinition]? = nil,
    installedHeadlines: [InstalledHeadline] = [],
    installedPlugins: [InstalledPlugin] = [],
    installedCalendarSkinNames: [String]? = nil,
    windowMode: GhostWindowMode,
    speechSynthesisEnabled: Bool = false,
    speechRecognitionEnabled: Bool = false,
    configuredBiffNames: [String] = [],
    surfaceWindowNumbers: [Int] = [],
    balloonWindowNumbers: [Int] = [],
    date: Date = Date(),
    otherGhosts: [String] = []
) -> [(id: String, references: [Int: String])] {
    let process = ProcessInfo.processInfo
    let locale = Locale.current
    let languageCode = locale.language.languageCode?.identifier ?? ""
    let countryCode = locale.region?.identifier ?? ""
    let mainName = ghost.characters.first(where: { $0.scope == 0 })?.name ?? ghost.name
    let partnerName = ghost.characters.first(where: { $0.scope == 1 })?.name ?? ""
    let surfaceList = shellDefinition.surfaces.keys.sorted().map(String.init).joined(separator: ",")
    let physicalMemoryKB = process.physicalMemory / 1024
    let timeZone = TimeZone.current
    let languageName = locale.localizedString(forLanguageCode: languageCode) ?? languageCode
    let ghosts = (installedGhosts ?? [ghost]).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    let balloons = (installedBalloons ?? [balloon]).sorted {
        $0.name.localizedStandardCompare($1.name) == .orderedAscending
    }
    let calendarSkinNames = installedCalendarSkinNames ?? CalendarSkinLoader()
        .load(from: ContentRoot.calendarSkinReadDirectories)
        .map(\.name)
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? version
    let indexed: ([String]) -> [Int: String] = { values in
        Dictionary(uniqueKeysWithValues: values.enumerated().map { ($0.offset, $0.element) })
    }
    var events: [(id: String, references: [Int: String])] = [
        ("basewareversion", [0: version, 1: "Utatane", 2: build]),
        ("OnWindowModeChange", windowMode.startupChangeReferences),
        ("OnSpeechSynthesisStatus", [0: speechSynthesisEnabled ? "1" : "0"]),
        ("OnVoiceRecognitionStatus", [0: speechRecognitionEnabled ? "1" : "0"]),
        ("uniqueid", [0: ghost.rootDirectory.lastPathComponent]),
        ("capability", indexed([
            "request.charset", "request.sender", "request.securitylevel", "request.id",
            "request.event", "request.reference", "response.charset", "response.sender",
            "response.value", "response.reference"
        ])),
        ("ownerghostname", [0: ghost.name]),
        ("hwnd", [
            0: surfaceWindowNumbers.map(String.init).joined(separator: "\u{1}"),
            1: balloonWindowNumbers.map(String.init).joined(separator: "\u{1}")
        ]),
        ("otherghostname", indexed(otherGhosts.sorted())),
        ("installedsakuraname", indexed(ghosts.map {
            $0.characters.first(where: { $0.scope == 0 })?.name ?? $0.name
        })),
        ("installedkeroname", indexed(ghosts.map {
            $0.characters.first(where: { $0.scope == 1 })?.name ?? ""
        })),
        ("installedghostname", indexed(ghosts.map(\.name))),
        ("installedshellname", indexed(ghost.shells.map(\.name).sorted())),
        ("installedballoonname", indexed(balloons.map(\.name))),
        ("installedheadlinename", indexed(installedHeadlines.map(\.name).sorted())),
        ("installedcalendarskinname", indexed(calendarSkinNames.sorted())),
        ("installedcalendarpluginname", [:]),
        ("ghostpathlist", indexed(ContentRoot.ghostReadDirectories.map(\.path))),
        ("balloonpathlist", indexed(ContentRoot.balloonReadDirectories.map(\.path))),
        ("headlinepathlist", indexed(ContentRoot.headlineReadDirectories.map(\.path))),
        ("installedplugin", indexed(installedPlugins.map { [$0.name, $0.id].joined(separator: "\u{1}") })),
        ("configuredbiffname", indexed(configuredBiffNames)),
        ("pluginpathlist", indexed(ContentRoot.pluginReadDirectories.map(\.path))),
        ("calendarskinpathlist", [0: ContentRoot.calendarSkinsDirectory.path]),
        ("calendarpluginpathlist", [0: ContentRoot.calendarPluginsDirectory.path]),
        ("rateofusegraph", GhostUsageHistory.references(ghosts)),
        ("enable_log", [0: "1"]),
        ("enable_debug", [0: _isDebugAssertConfiguration() ? "1" : "0"]),
        ("OnNotifySelfInfo", [
            0: ghost.name, 1: mainName, 2: partnerName,
            3: shell.name, 4: shell.directory.path,
            5: balloon.name, 6: balloon.directory.path
        ]),
        ("OnNotifyBalloonInfo", [
            0: balloon.name, 1: balloon.directory.path,
            2: BalloonLoader().surfaceList(in: balloon.directory)
        ]),
        ("OnNotifyShellInfo", [0: shell.name, 1: shell.directory.path, 2: surfaceList]),
        ("OnNotifyUserInfo", [0: NSUserName(), 1: NSFullUserName(), 2: "", 3: "undef"])
    ]
    if let holiday = HolidayInfo.today(at: date, countryCode: countryCode, userDirectory: ContentRoot.contentDirectory.appending(path: "calendar")) {
        events.append((id: "OnNotifyHolidayInfo", references: holiday.references))
    }
    events += [
        ("OnNotifyOSInfo", [
            0: "macOS,\(process.operatingSystemVersionString),macOS",
            1: "\(process.processorCount)-core,0,\(process.activeProcessorCount) active cores",
            2: "\(physicalMemoryKB),\(physicalMemoryKB)",
            3: String(Int(process.systemUptime / 60))
        ]),
        ("OnNotifyFontInfo", Dictionary(uniqueKeysWithValues: NSFontManager.shared.availableFonts
                .sorted().enumerated().map { ($0.offset, $0.element) })),
        ("OnNotifyInternationalInfo", [
            0: String(-(timeZone.secondsFromGMT() / 60)),
            1: timeZone.isDaylightSavingTime() ? "1" : "0",
            2: countryCode,
            3: languageCode
        ]),
        ("OnDarkTheme", darkThemeReferences()),
        ("OnLanguageChange", [0: languageName, 1: locale.identifier, 2: "", 3: ""])
    ]
    return events
}

@MainActor
func darkThemeReferences() -> [Int: String] {
    let isDark = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    return [0: isDark ? "1" : "0", 1: isDark ? "1" : "0"]
}

enum URLDropDownloadError: Error {
    case httpStatus(Int)
    case invalidResponse
}

func downloadDroppedNar(from url: URL) async throws -> URL {
    let (temporaryURL, response) = try await URLSession.shared.download(from: url)
    guard let response = response as? HTTPURLResponse else { throw URLDropDownloadError.invalidResponse }
    guard (200 ..< 300).contains(response.statusCode) else {
        throw URLDropDownloadError.httpStatus(response.statusCode)
    }
    let destination = FileManager.default.temporaryDirectory.appending(
        path: "utatane-url-drop-\(UUID().uuidString).nar",
        directoryHint: .notDirectory
    )
    try FileManager.default.moveItem(at: temporaryURL, to: destination)
    return destination
}

func urlDropFailureReason(_ error: Error) -> String {
    if case let URLDropDownloadError.httpStatus(status) = error {
        return String(status)
    }
    if let error = error as? URLError, error.code == .timedOut {
        return "timeout"
    }
    return "fileio"
}

func xUkagakaLinkValues(_ url: URL) -> [String: String]? {
    guard url.scheme?.caseInsensitiveCompare("x-ukagaka-link") == .orderedSame,
          let separator = url.absoluteString.firstIndex(of: ":")
    else { return nil }
    let payload = url.absoluteString[url.absoluteString.index(after: separator)...]
    let pairs: [(String, String)] = payload.split(separator: "&").compactMap { field in
        let pair = field.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        guard pair.count == 2,
              let key = String(pair[0]).removingPercentEncoding,
              let value = String(pair[1]).removingPercentEncoding
        else { return nil }
        return (key.lowercased(), value)
    }
    return pairs.reduce(into: [String: String]()) { values, pair in
        values[pair.0] = pair.1
    }
}

func narCreationEventReferences(sourceURL: URL, archiveURL: URL) -> [Int: String] {
    let metadata = try? NarInstaller().readInstallMetadata(
        from: sourceURL.appending(path: "install.txt", directoryHint: .notDirectory)
    )
    let baseType = metadata?["type"]?.lowercased() ?? "ghost"
    let identifier = metadata?["balloon.directory"] != nil && ["ghost", "shell"].contains(baseType)
        ? "\(baseType) with balloon"
        : baseType
    return [
        0: metadata?["name"] ?? sourceURL.lastPathComponent,
        1: archiveURL.path,
        2: identifier
    ]
}

func linkEventReferences(_ label: String?, _ id: String?, _ arguments: [String]) -> [Int: String] {
    guard let label, let id else { return [:] }
    return Dictionary(uniqueKeysWithValues: ([label, id] + arguments).enumerated().map {
        ($0.offset, $0.element)
    })
}

@MainActor
private final class UtataneApplicationDelegate: NSObject, NSApplicationDelegate {
    let runtimeTasks = ApplicationRuntimeTasks()
    var fmoPublisher: FMOPublisher?
    let runtimeWindow = RuntimeHostWindowLifetime()
    var onTerminationRequest: ((String, Int, Int) -> Void)?
    private var onOpenNar: (([URL]) -> Void)?
    private var pendingNarURLs: [URL] = []
    private var onOpenURL: (([URL]) -> Void)?
    private var pendingURLs: [URL] = []

    private var isAwaitingTermination = false
    private var isTerminationApproved = false
    private var terminationReason = "user"
    private var terminationMenuScope = 0
    private var terminationWindowScope = 0

    override init() {
        super.init()
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(workspaceWillPowerOff),
            name: NSWorkspace.willPowerOffNotification,
            object: nil
        )
    }

    deinit {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    @objc private func workspaceWillPowerOff() {
        terminationReason = "system"
    }

    func terminate(menuScope: Int, windowScope: Int) {
        guard !isAwaitingTermination else { return }
        terminationMenuScope = menuScope
        terminationWindowScope = windowScope
        ApplicationTermination.request()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_: Notification) {
        runtimeTasks.stop()
        fmoPublisher?.stop()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if isTerminationApproved {
            return .terminateNow
        }
        guard let onTerminationRequest else {
            return .terminateNow
        }
        if !isAwaitingTermination {
            isAwaitingTermination = true
            onTerminationRequest(terminationReason, terminationMenuScope, terminationWindowScope)
        }
        return .terminateLater
    }

    func completeTermination() {
        guard isAwaitingTermination else { return }
        isTerminationApproved = true
        NSApplication.shared.reply(toApplicationShouldTerminate: true)
    }

    func setOpenNarHandler(_ handler: @escaping ([URL]) -> Void) {
        onOpenNar = handler
        guard !pendingNarURLs.isEmpty else { return }
        let urls = pendingNarURLs
        pendingNarURLs.removeAll()
        handler(urls)
    }

    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        let urls = filenames.map { URL(fileURLWithPath: $0) }.filter {
            $0.pathExtension.caseInsensitiveCompare("nar") == .orderedSame
        }
        guard !urls.isEmpty else {
            sender.reply(toOpenOrPrint: .failure)
            return
        }
        if let onOpenNar {
            onOpenNar(urls)
        } else {
            pendingNarURLs.append(contentsOf: urls)
        }
        sender.reply(toOpenOrPrint: .success)
    }

    func setOpenURLHandler(_ handler: @escaping ([URL]) -> Void) {
        onOpenURL = handler
        guard !pendingURLs.isEmpty else { return }
        let urls = pendingURLs
        pendingURLs.removeAll()
        handler(urls)
    }

    func application(_: NSApplication, open urls: [URL]) {
        // AppKit prefers this delegate method over openFiles when both exist.
        let archives = urls.filter {
            $0.isFileURL && $0.pathExtension.caseInsensitiveCompare("nar") == .orderedSame
        }
        if !archives.isEmpty {
            if let onOpenNar {
                onOpenNar(archives)
            } else {
                pendingNarURLs.append(contentsOf: archives)
            }
        }
        let links = urls.filter { $0.scheme?.caseInsensitiveCompare("x-ukagaka-link") == .orderedSame }
        guard !links.isEmpty else { return }
        if let onOpenURL {
            onOpenURL(links)
        } else {
            pendingURLs.append(contentsOf: links)
        }
    }
}

enum AppError: LocalizedError {
    case missingResource(String)
    case unsupportedShiori(String?)
    case windowsShioriUnavailable

    var errorDescription: String? {
        switch self {
        case let .missingResource(name):
            String(localized: "アプリ内リソースが見つからない: \(name)")
        case let .unsupportedShiori(filename):
            String(localized: "このゴーストのSHIORIにはまだ対応していない: \(filename ?? "SHIORI不明")")
        case .windowsShioriUnavailable:
            String(localized: "このWindows SHIORIを使うにはWineと対応するDLLホストの設定が必要")
        }
    }
}

private struct WelcomeView: View {
    let installNar: () -> Void
    let importSSP: () -> Void
    let showContentFolder: () -> Void

    var body: some View {
        VStack(spacing: 22) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .scaledToFit()
                .frame(width: 88, height: 88)

            VStack(spacing: 8) {
                Text("Utataneへようこそ")
                    .font(.title.bold())
                Text("表示するゴーストがまだありません。NARをインストールするか、\n展開済みのSSPフォルダからゴーストとバルーンを取り込んでください。")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 10) {
                Button("NARをインストール…", action: installNar)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                Button("SSPフォルダから取り込む…", action: importSSP)
                    .controlSize(.large)
                Button("コンテンツフォルダをFinderで表示", action: showContentFolder)
                    .buttonStyle(.link)
            }

            Text("SSP本体をZIPから展開したあと、そのフォルダを選択できます。")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(36)
        .frame(minWidth: 520, minHeight: 430)
    }
}

private struct DebugWindowReader: NSViewRepresentable {
    let onWindowAvailable: @MainActor (NSWindow) -> Void

    func makeNSView(context _: Context) -> DebugWindowReaderView {
        DebugWindowReaderView(onWindowAvailable: onWindowAvailable)
    }

    func updateNSView(_ nsView: DebugWindowReaderView, context _: Context) {
        nsView.onWindowAvailable = onWindowAvailable
    }
}

private final class DebugWindowReaderView: NSView {
    var onWindowAvailable: @MainActor (NSWindow) -> Void

    init(onWindowAvailable: @escaping @MainActor (NSWindow) -> Void) {
        self.onWindowAvailable = onWindowAvailable
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        Task { @MainActor [onWindowAvailable] in
            onWindowAvailable(window)
        }
    }
}

enum ContentRoot {
    static var windowsDLLApprovals: WindowsDLLApprovals {
        WindowsDLLApprovals(data: UserDefaults.standard.data(forKey: WindowsDLLApprovals.preferenceKey) ?? Data())
    }

    private static var bundledWindowsHost: URL? {
        // An explicit developer configuration stays separate from interactive approvals.
        let environment = ProcessInfo.processInfo.environment
        let helper = Bundle.main.bundleURL.appending(path: "Contents/Helpers/utatane-windows-dll-host")
        guard environment["UTATANE_WINDOWS_DLL_NATIVE_HOST"] == nil,
              FileManager.default.isExecutableFile(atPath: helper.path) else { return nil }
        return helper
    }

    static var windowsDLLSettings: WindowsEmulatedDLLSettings? {
        if let helper = bundledWindowsHost {
            return WindowsEmulatedDLLSettings(bundledHelper: helper, approvals: windowsDLLApprovals)
        }
        return WindowsEmulatedDLLSettings(environment: ProcessInfo.processInfo.environment)
    }

    static func windowsShioriCandidate(for ghost: InstalledGhost) -> WindowsDLLApproval? {
        guard bundledWindowsHost != nil, ghost.shioriMacOSFilename == nil,
              let dll = shioriModuleURL(for: ghost) else { return nil }
        return WindowsDLLApproval(dll: dll, master: ghost.rootDirectory.appending(path: "ghost/master"),
                                  role: .shiori, ghostName: ghost.name)
    }

    static func windowsDLLCandidates(_ ghosts: [InstalledGhost], explicit: Set<URL>, scanner: GhostModuleRequirements,
                                     support: URL, catalog: SignedModuleCatalog?) -> [WindowsDLLApproval]
    {
        guard bundledWindowsHost != nil else { return [] }
        var grants: [WindowsDLLApproval] = []
        for ghost in ghosts {
            let master = ghost.rootDirectory.appending(path: "ghost/master")
            let pending = scanner.unresolved(for: ghost, applicationSupportURL: support, catalog: catalog)
                .filter { !explicit.contains(ghost.id) || $0.kind != "SHIORI" }
            let windowsShiori = !explicit.contains(ghost.id) && (pending.contains { $0.kind == "SHIORI" } ||
                shioriModuleURL(for: ghost).map { windowsDLLSettings?.isConfiguredShiori($0, masterDirectory: master) == true } == true)
            if windowsShiori {
                guard let directory = shioriModuleURL(for: ghost)?.resolvingSymlinksInPath().deletingLastPathComponent(),
                      pending.filter({ $0.kind == "SAORI" }).allSatisfy({ $0.sourceDLLURL?.resolvingSymlinksInPath().path.hasPrefix(directory.path + "/") == true }) else { return [] }
            }
            for requirement in pending {
                guard let file = requirement.sourceDLLURL,
                      let role = WindowsDLLApproval.Role(rawValue: requirement.kind),
                      role != .shiori || ghost.shioriMacOSFilename == nil,
                      let grant = WindowsDLLApproval(dll: file, master: master, role: role, ghostName: ghost.name)
                else { return [] }
                grants.append(grant)
            }
        }
        return grants
    }

    static var moduleRequirements: GhostModuleRequirements {
        let settings = windowsDLLSettings
        return GhostModuleRequirements(
            configuredWindowsShiori: { settings?.isConfiguredShiori($0, masterDirectory: $1) == true },
            configuredWindowsSaori: { settings?.approvesSaori($0) == true }
        )
    }

    static var contentDirectory: URL {
        if let override = ProcessInfo.processInfo.environment["UTATANE_CONTENT_ROOT"],
           !override.isEmpty
        {
            return URL(filePath: override, directoryHint: .isDirectory)
        }

        return FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )[0].appending(path: "Utatane", directoryHint: .isDirectory)
    }

    static func prepareDirectories() throws {
        for directory in [
            contentDirectory,
            ghostsDirectory,
            balloonsDirectory,
            headlinesDirectory,
            pluginsDirectory,
            calendarSkinsDirectory,
            calendarPluginsDirectory
        ] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
    }

    static func installBundledContent() throws {
        guard let bundledRoot = Bundle.main.resourceURL?.appending(
            path: "Bundled",
            directoryHint: .isDirectory
        ) else { return }
        try BundledContentInstaller().install(
            from: bundledRoot,
            ghostsDirectory: ghostsDirectory,
            balloonsDirectory: balloonsDirectory
        )
    }

    static func variableStoreURL(for ghost: InstalledGhost) -> URL {
        contentDirectory
            .appending(path: "State", directoryHint: .isDirectory)
            .appending(path: ghost.rootDirectory.lastPathComponent, directoryHint: .isDirectory)
            .appending(path: "variables.json", directoryHint: .notDirectory)
    }

    static func dialogueURL(for ghost: InstalledGhost) -> URL? {
        if let override = ProcessInfo.processInfo.environment["UTATANE_DIALOGUE_PATH"] {
            return URL(filePath: override, directoryHint: .notDirectory)
        }

        #if DEBUG
            let localDialogue = repositoryRoot
                .appending(path: "Content/Local/Converted", directoryHint: .isDirectory)
                .appending(path: "\(ghost.rootDirectory.lastPathComponent).json", directoryHint: .notDirectory)
            if FileManager.default.fileExists(atPath: localDialogue.path) {
                return localDialogue
            }
        #endif

        return Bundle.main.url(forResource: "default-dialogue", withExtension: "json")
    }

    static func materiaFirstConfiguration(
        for ghost: InstalledGhost
    ) -> WindowsShioriProcessConfiguration? {
        guard let shioriFilename = ghost.shioriFilename else { return nil }
        let environment = ProcessInfo.processInfo.environment
        let fileManager = FileManager.default

        let wineExecutableURL: URL
        let winePrefixURL: URL
        let hostExecutableURL: URL
        let materiaExecutableURL: URL

        let defaults = UserDefaults.standard
        guard let winePath = environment["UTATANE_WINE_EXECUTABLE"]
            ?? defaults.string(forKey: "windowsShiori.wineExecutablePath"),
            !winePath.isEmpty,
            let prefixPath = environment["UTATANE_WINE_PREFIX"]
            ?? defaults.string(forKey: "windowsShiori.winePrefixPath"),
            !prefixPath.isEmpty
        else { return nil }
        wineExecutableURL = URL(filePath: winePath, directoryHint: .notDirectory)
        winePrefixURL = URL(filePath: prefixPath, directoryHint: .isDirectory)

        #if DEBUG
            let local = repositoryRoot.appending(path: "Content/Local", directoryHint: .isDirectory)
            hostExecutableURL = environment["UTATANE_MATERIA_HOST"].map {
                URL(filePath: $0, directoryHint: .notDirectory)
            } ?? local.appending(path: "MateriaBridge/materia.exe", directoryHint: .notDirectory)
            materiaExecutableURL = environment["UTATANE_MATERIA_EXE"].map {
                URL(filePath: $0, directoryHint: .notDirectory)
            } ?? local.appending(path: "materia.exe", directoryHint: .notDirectory)
        #else
            guard let hostPath = environment["UTATANE_MATERIA_HOST"],
                  let materiaPath = environment["UTATANE_MATERIA_EXE"]
            else {
                return nil
            }
            hostExecutableURL = URL(filePath: hostPath, directoryHint: .notDirectory)
            materiaExecutableURL = URL(filePath: materiaPath, directoryHint: .notDirectory)
        #endif

        let shioriDLLURL = ghost.rootDirectory
            .appending(path: "ghost/master", directoryHint: .isDirectory)
            .appending(path: shioriFilename, directoryHint: .notDirectory)
        let required = [wineExecutableURL, winePrefixURL, hostExecutableURL, materiaExecutableURL, shioriDLLURL]
        guard required.allSatisfy({ fileManager.fileExists(atPath: $0.path) }) else { return nil }
        return WindowsShioriProcessConfiguration(
            wineExecutableURL: wineExecutableURL,
            winePrefixURL: winePrefixURL,
            hostExecutableURL: hostExecutableURL,
            materiaExecutableURL: materiaExecutableURL,
            shioriDLLURL: shioriDLLURL
        )
    }

    static func windowsPluginCandidate(for plugin: InstalledPlugin) -> WindowsDLLApproval? {
        guard bundledWindowsHost != nil, plugin.moduleURL.pathExtension.lowercased() == "dll" else { return nil }
        return WindowsDLLApproval(dll: plugin.moduleURL, master: plugin.directory, role: .plugin, ghostName: plugin.name)
    }

    static func isWindowsPluginApproved(_ plugin: InstalledPlugin) -> Bool {
        windowsDLLSettings?.isConfiguredPlugin(plugin.moduleURL, directory: plugin.directory) == true
    }

    static func windowsPluginConfiguration(for plugin: InstalledPlugin) -> WindowsDLLModuleProcessConfiguration? {
        guard case let .windowsDLL(dllURL) = plugin.runtime else { return nil }
        // A changed DLL awaiting reapproval must not silently switch to Wine.
        if windowsDLLApprovals.entries.contains(where: { $0.role == .plugin && $0.path == dllURL.path }) {
            return nil
        }
        return windowsDLLConfiguration(for: dllURL)
    }

    static func windowsDLLConfiguration(
        for dllURL: URL,
        charset: String = "Shift_JIS", allowBundledHost: Bool = false
    ) -> WindowsDLLModuleProcessConfiguration? {
        let environment = ProcessInfo.processInfo.environment
        let defaults = UserDefaults.standard
        let fileManager = FileManager.default
        guard let winePath = environment["UTATANE_WINE_EXECUTABLE"]
            ?? defaults.string(forKey: "windowsShiori.wineExecutablePath"),
            !winePath.isEmpty,
            let prefixPath = environment["UTATANE_WINE_PREFIX"]
            ?? defaults.string(forKey: "windowsShiori.winePrefixPath"),
            !prefixPath.isEmpty
        else { return nil }

        let wineURL = URL(filePath: winePath, directoryHint: .notDirectory)
        let prefixURL = URL(filePath: prefixPath, directoryHint: .isDirectory)
        let hostURL: URL
        if let override = environment["UTATANE_WINDOWS_DLL_HOST"] {
            hostURL = URL(filePath: override)
        } else if allowBundledHost, let bundled = Bundle.main.url(forResource: "utatane-dll-host", withExtension: "exe") {
            hostURL = bundled
        } else {
            #if DEBUG
                hostURL = repositoryRoot.appending(path: "Content/Local/WindowsDLLBridge/utatane-dll-host.exe")
            #else
                return nil
            #endif
        }
        guard [wineURL, prefixURL, hostURL, dllURL].allSatisfy({
            fileManager.fileExists(atPath: $0.path)
        }) else { return nil }
        return WindowsDLLModuleProcessConfiguration(
            wineExecutableURL: wineURL,
            winePrefixURL: prefixURL,
            hostExecutableURL: hostURL,
            dllURL: dllURL,
            charset: charset
        )
    }

    static func localNativeShioriModuleURL(for ghost: InstalledGhost) -> URL? {
        let master = ghost.rootDirectory.appending(path: "ghost/master")
        return NativeShioriLibraryLocator.firstExisting(in: NativeShioriLibraryLocator.candidates(
            moduleID: nil, masterDirectory: master, declaredFilename: ghost.effectiveShioriFilename
        ))
    }

    static func shioriModuleURL(for ghost: InstalledGhost) -> URL? {
        let filename = ghost.effectiveShioriFilename.replacingOccurrences(of: "\\", with: "/")
        guard !filename.isEmpty, !filename.hasPrefix("/")
        else { return nil }
        let masterDirectory = ghost.rootDirectory.appending(path: "ghost/master", directoryHint: .isDirectory)
        let moduleURL = masterDirectory.appending(path: filename, directoryHint: .notDirectory).standardizedFileURL
        let masterPath = masterDirectory.standardizedFileURL.path
        guard moduleURL.path.hasPrefix(masterPath + "/"),
              FileManager.default.fileExists(atPath: moduleURL.path)
        else { return nil }
        return moduleURL
    }

    static func windowsHeadlineConfiguration() -> WindowsHeadlineHostConfiguration? {
        let environment = ProcessInfo.processInfo.environment
        let defaults = UserDefaults.standard
        let fileManager = FileManager.default
        guard let winePath = environment["UTATANE_WINE_EXECUTABLE"]
            ?? defaults.string(forKey: "windowsShiori.wineExecutablePath"),
            !winePath.isEmpty,
            let prefixPath = environment["UTATANE_WINE_PREFIX"]
            ?? defaults.string(forKey: "windowsShiori.winePrefixPath"),
            !prefixPath.isEmpty
        else { return nil }

        let hostURL: URL
        if let override = environment["UTATANE_WINDOWS_DLL_HOST"] {
            hostURL = URL(filePath: override, directoryHint: .notDirectory)
        } else {
            #if DEBUG
                hostURL = repositoryRoot.appending(
                    path: "Content/Local/WindowsDLLBridge/utatane-dll-host.exe",
                    directoryHint: .notDirectory
                )
            #else
                guard let bundledHost = Bundle.main.url(
                    forResource: "utatane-dll-host",
                    withExtension: "exe"
                ) else { return nil }
                hostURL = bundledHost
            #endif
        }
        let wineURL = URL(filePath: winePath, directoryHint: .notDirectory)
        let prefixURL = URL(filePath: prefixPath, directoryHint: .isDirectory)
        guard [wineURL, prefixURL, hostURL].allSatisfy({ fileManager.fileExists(atPath: $0.path) }) else {
            return nil
        }
        return WindowsHeadlineHostConfiguration(
            wineExecutableURL: wineURL,
            winePrefixURL: prefixURL,
            hostExecutableURL: hostURL
        )
    }

    static func headlineCacheURL(for headline: InstalledHeadline) -> URL {
        contentDirectory
            .appending(path: "Cache/Headline", directoryHint: .isDirectory)
            .appending(path: headline.id.lastPathComponent, directoryHint: .isDirectory)
            .appending(path: "latest.html", directoryHint: .notDirectory)
    }

    static var ghostsDirectory: URL {
        if let override = ProcessInfo.processInfo.environment["UTATANE_GHOSTS_ROOT"] {
            return URL(filePath: override, directoryHint: .isDirectory)
        }

        #if DEBUG
            let localGhosts = repositoryRoot.appending(
                path: "Content/Local/Ghosts",
                directoryHint: .isDirectory
            )
            if FileManager.default.fileExists(atPath: localGhosts.path) {
                return localGhosts
            }
        #endif

        return contentDirectory.appending(path: "Ghosts", directoryHint: .isDirectory)
    }

    static var ghostReadDirectories: [URL] {
        #if DEBUG
            let bundled = repositoryRoot.appending(path: "Content/Bundled/Ghosts", directoryHint: .isDirectory)
            return [bundled] + contentSourceStore.enabledDirectories(for: .ghost)
        #else
            return contentSourceStore.enabledDirectories(for: .ghost)
        #endif
    }

    static var ghostInstallationDirectory: URL {
        contentSourceStore.installationDirectory(for: .ghost) ?? ghostsDirectory
    }

    static var balloonsDirectory: URL {
        if let override = ProcessInfo.processInfo.environment["UTATANE_BALLOONS_ROOT"] {
            return URL(filePath: override, directoryHint: .isDirectory)
        }

        #if DEBUG
            let localBalloons = repositoryRoot.appending(
                path: "Content/Local/Balloons",
                directoryHint: .isDirectory
            )
            if FileManager.default.fileExists(atPath: localBalloons.path) {
                return localBalloons
            }
        #endif

        return contentDirectory.appending(path: "Balloons", directoryHint: .isDirectory)
    }

    static var balloonReadDirectories: [URL] {
        #if DEBUG
            let bundled = repositoryRoot.appending(path: "Content/Bundled/Balloons", directoryHint: .isDirectory)
            return [bundled] + contentSourceStore.enabledDirectories(for: .balloon)
        #else
            return contentSourceStore.enabledDirectories(for: .balloon)
        #endif
    }

    static var balloonInstallationDirectory: URL {
        contentSourceStore.installationDirectory(for: .balloon) ?? balloonsDirectory
    }

    static var headlinesDirectory: URL {
        if let override = ProcessInfo.processInfo.environment["UTATANE_HEADLINES_ROOT"] {
            return URL(filePath: override, directoryHint: .isDirectory)
        }

        #if DEBUG
            let localHeadlines = repositoryRoot.appending(
                path: "Content/Local/Headline",
                directoryHint: .isDirectory
            )
            if FileManager.default.fileExists(atPath: localHeadlines.path) {
                return localHeadlines
            }
        #endif

        return contentDirectory.appending(path: "Headline", directoryHint: .isDirectory)
    }

    static var headlineReadDirectories: [URL] {
        contentSourceStore.enabledDirectories(for: .headline)
    }

    static var headlineInstallationDirectory: URL {
        contentSourceStore.installationDirectory(for: .headline) ?? headlinesDirectory
    }

    static var pluginsDirectory: URL {
        if let override = ProcessInfo.processInfo.environment["UTATANE_PLUGINS_ROOT"] {
            return URL(filePath: override, directoryHint: .isDirectory)
        }
        return contentDirectory.appending(path: "Plugins", directoryHint: .isDirectory)
    }

    static var calendarSkinsDirectory: URL {
        contentDirectory.appending(path: "Calendar/Skins", directoryHint: .isDirectory)
    }

    static var calendarSkinReadDirectories: [URL] {
        #if DEBUG
            [repositoryRoot.appending(path: "Content/Local/Skins", directoryHint: .isDirectory), calendarSkinsDirectory]
        #else
            [calendarSkinsDirectory]
        #endif
    }

    static var calendarPluginsDirectory: URL {
        contentDirectory.appending(path: "Calendar/Plugins", directoryHint: .isDirectory)
    }

    static var calendarSchedulesURL: URL {
        contentDirectory.appending(path: "Calendar/schedules.json", directoryHint: .notDirectory)
    }

    static var pluginReadDirectories: [URL] {
        #if DEBUG
            let local = repositoryRoot.appending(path: "Content/Local/Plugins", directoryHint: .isDirectory)
            return [local] + contentSourceStore.enabledDirectories(for: .plugin)
        #else
            return contentSourceStore.enabledDirectories(for: .plugin)
        #endif
    }

    static var pluginInstallationDirectory: URL {
        contentSourceStore.installationDirectory(for: .plugin) ?? pluginsDirectory
    }

    static var contentSourceStore: ContentSourceStore {
        ContentSourceStore(defaultSources: [
            ContentSource(
                id: "standard.ghost",
                kind: .ghost,
                name: String(localized: "ゴースト"),
                directory: ghostsDirectory,
                isBuiltIn: true
            ),
            ContentSource(
                id: "standard.balloon",
                kind: .balloon,
                name: String(localized: "バルーン"),
                directory: balloonsDirectory,
                isBuiltIn: true
            ),
            ContentSource(
                id: "standard.headline",
                kind: .headline,
                name: String(localized: "ヘッドライン"),
                directory: headlinesDirectory,
                isBuiltIn: true
            ),
            ContentSource(
                id: "standard.plugin",
                kind: .plugin,
                name: String(localized: "プラグイン"),
                directory: pluginsDirectory,
                isBuiltIn: true
            )
        ])
    }

    static var repositoryRoot: URL {
        URL(filePath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }
}
