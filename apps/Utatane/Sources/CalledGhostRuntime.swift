import AppKit
import UniformTypeIdentifiers
import UtataneBalloon
import UtataneContent
import UtataneCore
import UtataneNativeSaori
import UtataneNetwork
import UtatanePlatformMacOS
import UtataneRuntime
import UtataneSakuraScript
import UtataneShell

@MainActor
final class CalledGhostRuntime {
    let ghost: InstalledGhost
    let surfaceController: SurfaceWindowController
    let balloonController: BalloonWindowController
    let player: SakuraScriptPlayer
    let session: GhostSession
    let eventDelivery: SuspendingGhostEventDelivery
    private var isCached = false
    private var isCacheTransitioning = false
    private var isStopping = false

    var acceptsKeyboardGamepadInput: Bool {
        !isCached && !isStopping
    }

    private let shellLoader: ShellLoader
    private let selectionStore: ContentSelectionStore
    private let weatherProvider = CurrentWeatherProvider()
    private let webSocketManager = WebSocketSessionManager()
    private let propertySystem: PropertySystem
    private let presentationSession: GhostPresentationSession?
    private let presentationGeometry: any PresentationGeometryProviding
    private let textInputWindowController = TextInputWindowController()
    private let textAreaWindowController = TextInputWindowController()
    private let systemDialogController = SystemDialogController()
    private let fileWatchManager = SakuraScriptFileWatchManager()
    private let speechHistoryStore: SpeechHistoryStore
    private let speechHistoryWindowController: SpeechHistoryWindowController
    private let speechHistoryPresenter: SpeechHistoryPresenter?
    private let speechSynthesizer = SpeechSynthesisRouter()
    private var integratesSpeechHistory: Bool
    private let speechRecognitionEnabled: Bool
    private let configuredBiffNames: [String]
    private var speechHistoryTextScale: CGFloat = 1
    private var weatherTask: Task<Void, Never>?
    private var sntpCoordinator: SNTPEventCoordinator?
    private let httpRequests = HTTPRequestTracker()
    private var teachHistory: [String] = []
    func finishLegacyTeach(retry: Bool) {
        if retry {
            _ = teachHistory.popLast()
        } else {
            teachHistory.removeAll()
        }
    }

    private var pendingHourTimeSignal = false
    private let periodicEventRunner = CoalescingTaskRunner()
    private let mouseEventCoordinator = MouseEventResponseCoordinator()
    private var windowMode: GhostWindowMode
    private var windowLevelBehavior: GhostWindowLevelBehavior = .always
    private(set) var shell: InstalledShell
    private(set) var balloon: BalloonDefinition

    var layoutPresetStageFrame: CGRect? {
        presentationSession?.layoutPresetStageFrame
    }

    func restoreLayoutPreset(_ preset: LayoutPresetGhost) {
        presentationSession?.restoreLayoutPresetStageFrame(preset.stageFrame)
        surfaceController.restoreLayoutPresetPositions(preset.positions)
        balloonController.restoreLayoutPresetPositions(preset.balloonPositions)
    }

    var contextMenuItems: ((Int) -> [SurfaceContextMenuItem])? {
        didSet { surfaceController.contextMenuItems = { [weak self] scope in self?.contextMenuItems?(scope) ?? [] } }
    }

    var currentDate: () -> Date = Date.init
    var installedGhosts: (() -> [InstalledGhost])?
    var onError: ((Error) -> Void)?
    var onCommunication: ((String, String) -> Void)?
    var onNarDrop: (([URL]) -> Void)?
    var onCalendarURLDrop: ((URL) async throws -> Void)?
    var onWallpaperDrop: ((URL) async -> Bool)?
    var onOpenUsageGraph: (() -> Void)?
    var onOpenMessenger: (() -> Void)?
    var onContentAction: ((SakuraScriptContentAction) -> Void)?
    var onComponentLifecycle: ((SakuraScriptComponent, Bool) async -> Void)?
    var onShioriDebugMode: ((Bool) -> Void)?
    var onOtherEvent: ((String, String, [String], Bool) async -> Void)?
    var onOtherGhostTalk: ((String, String) -> Void)?
    var onTrayBalloon: ((SakuraScriptTrayBalloon) -> Void)?
    var onOtherSurfaceChange: ((String, Int, Int) -> Void)?
    var onOtherGhostTalkModeChange: ((SakuraScriptOtherGhostTalkMode) -> Void)?
    var onOtherSurfaceChangeNotificationsChange: ((Bool) -> Void)?
    var onTalkPlayback: ((SakuraScriptTalkPhase, SakuraScript, SakuraScriptPlaybackContext) -> Void)?
    var sharedListProperties: (() -> [String: String])?
    var onExternalPropertyGet: ((String) async -> String?)?
    var onExternalPropertySet: ((String, String) async -> Bool)?
    var onEmptyRecycleBin: ((String) async -> [Int: String])?
    var onCheckMail: ((String?, GhostSession) async -> SakuraScript?)?
    var onSelectRectangle: ((Int, Bool) async -> GhostEvent?)?
    var onSchedule: ((SakuraScriptScheduleCommand) -> GhostEvent)?
    var onSurfaceChanged: ((Int, Int?, Int) -> Void)?
    var onSpeechSynthesisActivity: (@MainActor @Sendable (Bool) -> Void)? {
        didSet { player.onSpeechSynthesisActivity = onSpeechSynthesisActivity }
    }

    init(
        ghost: InstalledGhost,
        balloons: [BalloonDefinition],
        shellLoader: ShellLoader,
        selectionStore: ContentSelectionStore,
        defaultBalloonDirectoryName: String?,
        personalityEngine: any PersonalityEngine,
        scriptTranslators: [any PersonalityScriptTranslator] = [],
        characterDelayMilliseconds: Int,
        dialogueDismissalMilliseconds: Int,
        speechSynthesisEnabled: Bool,
        speechVoiceSettingsByScope: [Int: UtataneSettingsStore.SpeechVoiceSettings],
        speechRecognitionEnabled: Bool,
        configuredBiffNames: [String],
        speechHistoryStore: SpeechHistoryStore,
        integratesSpeechHistory: Bool,
        windowMode: GhostWindowMode,
        presentationSession: GhostPresentationSession? = nil,
        presentationGeometry: any PresentationGeometryProviding = SystemPresentationGeometryProvider()
    ) throws {
        let effectivePresentationGeometry = presentationSession?.geometryProvider ?? presentationGeometry
        self.ghost = ghost
        self.shellLoader = shellLoader
        self.selectionStore = selectionStore
        self.speechHistoryStore = speechHistoryStore
        speechHistoryWindowController = SpeechHistoryWindowController(store: speechHistoryStore)
        let historyContext = SpeechHistoryContext(
            ghostIdentifier: ghost.id.path,
            ghostName: ghost.name,
            speakerNames: Dictionary(uniqueKeysWithValues: ghost.characters.compactMap { character in
                character.name.map { (character.scope, $0) }
            })
        )
        speechHistoryPresenter = presentationSession.map {
            SpeechHistoryPresenter(
                store: speechHistoryStore,
                context: historyContext,
                presentationSession: $0
            )
        }
        self.integratesSpeechHistory = integratesSpeechHistory
        self.speechRecognitionEnabled = speechRecognitionEnabled
        self.configuredBiffNames = configuredBiffNames
        self.windowMode = windowMode
        self.presentationSession = presentationSession
        self.presentationGeometry = effectivePresentationGeometry
        var propertyValues = Self.propertyValues(for: ghost).merging(
            MacOSPropertySnapshot.values(geometryProvider: effectivePresentationGeometry)
        ) { current, _ in current }
        propertyValues["baseware.windowmode"] = windowMode.sspIdentifier
        propertySystem = PropertySystem(configuration: .init(
            basewareName: "Utatane",
            basewareVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
            values: propertyValues
        ))

        guard let selectedShell = selectionStore.resolveShell(for: ghost) else {
            throw AppError.missingResource("shell")
        }
        guard let selectedBalloon = selectionStore.resolveBalloon(
            for: ghost,
            from: balloons,
            defaultDirectoryName: defaultBalloonDirectoryName
        ) else {
            throw AppError.missingResource("balloon")
        }
        shell = selectedShell
        balloon = selectedBalloon

        let positionStore = WindowPositionStore()
        positionStore.setContentID(ghost.id)
        if let presentationSession {
            surfaceController = SurfaceWindowController(
                positionStore: positionStore,
                presentationSession: presentationSession
            )
            balloonController = BalloonWindowController(
                positionStore: positionStore,
                presentationSession: presentationSession
            )
        } else {
            surfaceController = SurfaceWindowController(
                positionStore: positionStore,
                geometryProvider: effectivePresentationGeometry
            )
            balloonController = BalloonWindowController(
                positionStore: positionStore,
                geometryProvider: effectivePresentationGeometry
            )
        }
        player = SakuraScriptPlayer(
            surfaceWindowController: surfaceController,
            balloonWindowController: balloonController,
            geometryProvider: effectivePresentationGeometry
        )
        session = GhostSession(
            personalityEngine: personalityEngine,
            scriptTranslators: scriptTranslators,
            variableStore: GhostVariableStore(fileURL: ContentRoot.variableStoreURL(for: ghost)),
            logStore: .shared,
            ghostName: ghost.name,
            requestStatus: { [player] in await player.executionStatus },
            onNotificationScript: { [weak gamepad = player.keyboardGamepad] script in
                await gamepad?.executeNotificationScript(script)
            }
        )
        eventDelivery = SuspendingGhostEventDelivery(session: session)
        player.configurePlayback(
            characterDelayMilliseconds: characterDelayMilliseconds,
            postDialogueDismissalMilliseconds: dialogueDismissalMilliseconds
        )
        player.configureSpeechSynthesis(
            synthesizer: speechSynthesisEnabled ? speechSynthesizer : nil,
            configuration: speechSynthesisEnabled ? { scope in
                (speechVoiceSettingsByScope[scope] ?? .init()).synthesisConfiguration
            } : nil
        )
        player.configureShellMenu(ghost.shells, selected: selectedShell.id)
        player.configure(resourceBaseDirectory: ghost.rootDirectory.appending(
            path: "ghost/master",
            directoryHint: .isDirectory
        ))
        player.configureSpeechHistory(
            store: speechHistoryStore,
            context: historyContext
        )
        configureCharacterEnvironment(for: selectedShell)
        configureCallbacks()
        player.keyboardGamepad.onEvents = { [weak self] events in self?.send(events) }
        presentationSession?.onDisplayChange = { [weak self] events in self?.send(events) }
        surfaceController.onUserDressupChange = { [weak self] changes in
            Task { [weak self] in
                guard let self else { return }
                if let response = await player.notifyDressupChanges(changes, source: "user") {
                    player.play(response, balloon: balloon)
                }
            }
        }
    }

    func closePluginInputs() {
        textInputWindowController.closePluginInput()
        textAreaWindowController.closePluginInput()
    }

    func showPluginInput(command: SakuraScriptInputCommand, scope: Int, ownerID: UUID,
                         isCurrent: @escaping @MainActor @Sendable () -> Bool,
                         sendEvent: @escaping @MainActor @Sendable (GhostEvent) async -> SakuraScript?,
                         playResponse: @escaping @MainActor @Sendable (SakuraScript) -> Void) async -> SakuraScript?
    {
        let appearance = command.kind == .textArea
            ? TextInputWindowController.Appearance.textArea(balloon: balloon, balloonID: command.balloonID,
                                                            scope: scope, surfaceID: balloonController.displayedSurfaceID(for: scope))
            : textInputAppearance(style: .input, balloonID: command.balloonID)
        let controller = command.kind == .textArea ? textAreaWindowController : textInputWindowController
        return await controller.showScriptInput(command: command, appearance: appearance, ownerID: ownerID, isCurrent: isCurrent, sendEvent: sendEvent, playResponse: playResponse)
    }

    func start(
        caller: InstalledGhost,
        desktopWallpaperEvent: DesktopWallpaperChangeEvent? = nil
    ) async throws -> String? {
        try await start(
            event: SHIORIEventFactory.ghostCalled(
                callerCharacterName: caller.characters.first(where: { $0.scope == 0 })?.name ?? caller.name,
                callerScript: "",
                callerGhostName: caller.name,
                callerGhostPath: caller.rootDirectory.path,
                shellName: shell.name
            ),
            desktopWallpaperEvent: desktopWallpaperEvent
        )
    }

    func startAfterGhostChange(
        previousGhost: InstalledGhost,
        previousShellName: String,
        changeScript: String,
        desktopWallpaperEvent: DesktopWallpaperChangeEvent? = nil
    ) async throws -> String? {
        try await start(
            event: SHIORIEventFactory.ghostChanged(
                previousCharacterName: previousGhost.characters.first(where: { $0.scope == 0 })?.name
                    ?? previousGhost.name,
                previousScript: changeScript,
                previousGhostName: previousGhost.name,
                previousGhostPath: previousGhost.rootDirectory.path,
                shellName: shell.name
            ),
            desktopWallpaperEvent: desktopWallpaperEvent
        )
    }

    private func start(
        event: GhostEvent,
        desktopWallpaperEvent: DesktopWallpaperChangeEvent?
    ) async throws -> String? {
        try show(shell: shell)
        surfaceController.setPresentationHidden(true)
        _ = try? await session.start(event: SHIORIEventFactory.initialize())
        GhostUsageHistory.store.begin(GhostUsageHistory.identity(ghost))
        if let definition = try? shellLoader.load(from: shell.directory)
            .applyingPresentationDefaults(from: ghost)
        {
            for event in startupInformationEvents(
                ghost: ghost,
                shell: shell,
                balloon: balloon,
                shellDefinition: definition,
                installedGhosts: installedGhosts?(),
                windowMode: windowMode,
                speechSynthesisEnabled: player.isSpeechSynthesisEnabled,
                speechRecognitionEnabled: speechRecognitionEnabled,
                configuredBiffNames: configuredBiffNames,
                date: currentDate()
            ) {
                _ = try? await eventDelivery.handle(event: .notification(
                    id: event.id,
                    references: event.references
                ))
            }
            for event in presentationGeometry.displayChangeEvents(isInitial: true) {
                _ = try? await eventDelivery.handle(event: event)
            }
            await player.notifyInitialDressupInfo()
            for event in surfaceController.displayHandoverInitializationEvents() {
                _ = try? await eventDelivery.handle(event: .notification(
                    id: "OnDisplayHandover",
                    references: event.references
                ))
            }
        }
        if let desktopWallpaperEvent {
            _ = try? await eventDelivery.handle(event: desktopWallpaperGhostEvent(desktopWallpaperEvent))
        }
        if let event = await MacOSOSUpdateHistorySampler().event() {
            _ = try? await eventDelivery.handle(event: event)
        }
        let script = try await session.handle(
            event: event,
            fallingBackTo: SHIORIEventFactory.boot(shellName: shell.name)
        )
        surfaceController.setPresentationHidden(false)
        if let script {
            player.play(script, balloon: balloon)
        }
        player.keyboardGamepad.activate()
        return script?.rawValue
    }

    func send(_ event: GhostEvent) {
        send([event])
    }

    private func dispatchMouseEvent(_ event: GhostMouseEvent) {
        mouseEventCoordinator.submit(
            event,
            request: requestMouseEvent,
            receive: receiveMouseResponse
        )
    }

    private func requestMouseEvent(_ event: GhostEvent) async -> PersonalityResponse? {
        do {
            return try await eventDelivery.response(for: event)
        } catch {
            AppLogStore.shared.error(
                "マウスイベント処理エラー: \(error.localizedDescription)",
                category: "SHIORI",
                details: String(describing: error),
                ghostName: ghost.name
            )
            onError?(error)
            return nil
        }
    }

    private func receiveMouseResponse(_ response: PersonalityResponse) {
        if let script = response.script, !script.rawValue.isEmpty {
            player.play(script, balloon: balloon)
        }
        forwardCommunication(response)
    }

    func send(_ event: GhostEvent, fallingBackTo fallback: GhostEvent) {
        Task {
            do {
                let response = try await eventDelivery.response(for: event)
                if let script = response?.script, !script.rawValue.isEmpty {
                    player.play(script, balloon: balloon)
                    if let response {
                        forwardCommunication(response)
                    }
                    return
                }
                guard let fallbackResponse = try await eventDelivery.response(for: fallback) else { return }
                if let script = fallbackResponse.script, !script.rawValue.isEmpty {
                    player.play(script, balloon: balloon)
                }
                forwardCommunication(fallbackResponse)
            } catch {
                AppLogStore.shared.error(
                    "SHIORIイベント処理エラー: \(error.localizedDescription)",
                    category: "SHIORI",
                    details: "Event: \(event)\nFallback: \(fallback)\nError: \(error)",
                    ghostName: ghost.name
                )
                onError?(error)
            }
        }
    }

    func sendWindowModeChange(references: [Int: String]) {
        send([
            .shiori(id: "OnWindowModeChange", references: references)
        ] + presentationGeometry.displayChangeEvents())
    }

    private func send(_ events: [GhostEvent]) {
        Task {
            do {
                for event in events {
                    guard let response = try await eventDelivery.response(for: event) else { continue }
                    if let script = response.script {
                        player.play(script, balloon: balloon, context: event.playbackContext)
                    }
                    forwardCommunication(response)
                }
            } catch {
                AppLogStore.shared.error(
                    "SHIORIイベント処理エラー: \(error.localizedDescription)",
                    category: "SHIORI",
                    details: "Events: \(events)\nError: \(error)",
                    ghostName: ghost.name
                )
                onError?(error)
            }
        }
    }

    func sendNowPlayingTrack(_ track: NowPlayingTrack) {
        let route = track.sspEventRoute
        Task {
            do {
                let extended = try await eventDelivery.response(for: .shiori(
                    id: route.extendedEventID,
                    references: track.sspExtendedReferences
                ))
                if let extended {
                    forwardCommunication(extended)
                    if let script = extended.script, !script.rawValue.isEmpty {
                        player.play(script, balloon: balloon)
                        return
                    }
                }
                guard let legacyEventID = route.legacyEventID,
                      let legacy = try await eventDelivery.response(for: .shiori(
                          id: legacyEventID,
                          references: [0: track.title, 1: track.artist]
                      )) else { return }
                if let script = legacy.script, !script.rawValue.isEmpty {
                    player.play(script, balloon: balloon)
                }
                forwardCommunication(legacy)
            } catch {
                AppLogStore.shared.error(
                    "再生情報イベント処理エラー: \(error.localizedDescription)",
                    category: "SHIORI",
                    details: "Title: \(track.title)\nError: \(error)",
                    ghostName: ghost.name
                )
                onError?(error)
            }
        }
    }

    func sendSecondChange(references: [Int: String]) {
        guard !eventDelivery.isSuspended, !isStopping else { return }
        let canTalk = player.canTalk
        var references = references
        // UKADOC / SSP standard: 1 for talkable, 0 while dialogue is being played.
        references[3] = canTalk ? "1" : "0"
        periodicEventRunner.submit { [self] in
            do {
                guard let response = try await eventDelivery.response(for: .shiori(
                    id: "OnSecondChange",
                    references: references
                )) else { return }
                guard !Task.isCancelled, player.canTalk else { return }
                if let script = response.script {
                    player.enqueuePeriodic(script, balloon: balloon, eventID: "OnSecondChange")
                }
                forwardCommunication(response)
            } catch {
                AppLogStore.shared.error(
                    "OnSecondChangeエラー: \(error.localizedDescription)",
                    category: "SHIORI",
                    details: String(describing: error),
                    ghostName: ghost.name
                )
                onError?(error)
            }
        }
    }

    func sendTimedEvent(id: String, references: [Int: String], waitsUntilTalkable: Bool) {
        guard !eventDelivery.isSuspended, !isStopping else { return }
        let canTalk = player.canTalk
        guard !waitsUntilTalkable || canTalk else { return }
        var references = references
        references[3] = canTalk ? "1" : "0"
        Task {
            guard let response = try? await eventDelivery.response(for: .shiori(id: id, references: references)) else {
                return
            }
            guard canTalk else { return }
            if let script = response.script {
                player.play(script, balloon: balloon)
            }
            forwardCommunication(response)
        }
    }

    func scheduleHourTimeSignal() {
        pendingHourTimeSignal = true
    }

    func flushHourTimeSignal(references: [Int: String]) {
        guard pendingHourTimeSignal, player.canTalk else { return }
        pendingHourTimeSignal = false
        sendTimedEvent(id: "OnHourTimeSignal", references: references, waitsUntilTalkable: true)
    }

    func communicate(from sender: String, sentence: String) async -> PersonalityResponse? {
        let response = try? await eventDelivery.response(for: .shiori(
            id: "OnCommunicate",
            references: [0: sender, 1: sentence]
        ))
        if let script = response?.script {
            player.play(script, balloon: balloon)
        }
        return response
    }

    func handleInternalSaoriEvent(_ event: InternalSaoriEvent) async {
        guard event.isCurrent else { return }
        let request = GhostEvent.shiori(id: event.id, references: event.references)
        let script = try? await eventDelivery.handle(event: request)
        guard event.isCurrent else { return }
        if let script, !script.rawValue.isEmpty {
            player.play(script, balloon: balloon, context: request.playbackContext)
        }
    }

    @discardableResult
    func handleExternalEvent(id: String, arguments: [String], reflectsResponse: Bool) async -> Bool {
        guard let response = try? await eventDelivery.handle(event: .shiori(
            id: id,
            references: Dictionary(uniqueKeysWithValues: arguments.enumerated().map {
                ($0.offset, $0.element)
            })
        )) else { return !reflectsResponse }
        if reflectsResponse, !response.rawValue.isEmpty {
            player.play(response, balloon: balloon)
        }
        return true
    }

    func extensionProperty(named name: String) async -> String? {
        try? await eventDelivery.handle(event: .shiori(id: "property.get", references: [0: name]))?.rawValue
    }

    func setExtensionProperty(named name: String, value: String) async -> Bool {
        do {
            _ = try await eventDelivery.handle(event: .shiori(
                id: "property.set",
                references: [0: name, 1: value]
            ))
            return true
        } catch {
            return false
        }
    }

    func notify(_ event: GhostEvent) async {
        _ = try? await eventDelivery.handle(event: event)
    }

    func prepareVanish() async {
        await playAndWait(eventID: "OnVanishSelecting")
    }

    func cancelVanish() async {
        await playAndWait(eventID: "OnVanishCancel")
    }

    func notifyOtherGhostVanished(references: [Int: String]) async {
        var references = references
        references[7] = shell.name
        let otherScript = try? await eventDelivery.handle(event: .shiori(
            id: "OnOtherGhostVanished",
            references: references
        ))
        if let otherScript {
            player.play(otherScript, balloon: balloon)
            return
        }
        if let fallback = try? await eventDelivery.handle(event: .shiori(
            id: "OnVanished",
            references: references
        )) {
            player.play(fallback, balloon: balloon)
        }
    }

    func stop(menuScope: Int = 0, windowScope: Int = 0) async -> String {
        await stop(reason: .closeDetailed(
            reason: "user",
            menuScope: menuScope,
            windowScope: windowScope
        ))
    }

    func stopForApplicationTermination(
        reason: String,
        menuScope: Int,
        windowScope: Int
    ) async -> String {
        await stop(reason: .closeAll(
            reason: reason,
            menuScope: menuScope,
            windowScope: windowScope
        ))
    }

    func stopForVanish() async -> String {
        await stop(reason: .vanish)
    }

    func stopForGhostChange(to ghost: InstalledGhost, raisesChangingEvent: Bool = true) async -> String {
        await stop(reason: raisesChangingEvent ? .ghostChangingDetailed(
            name: ghost.characters.first(where: { $0.scope == 0 })?.name ?? ghost.name,
            mode: "manual",
            ghostName: ghost.name,
            path: ghost.rootDirectory.path
        ) : .silent)
    }

    func suspendToCache() async -> Bool {
        guard !isCached, !isCacheTransitioning, !isStopping else { return false }
        isCacheTransitioning = true
        defer { isCacheTransitioning = false }
        // Record suspension before awaiting SHIORI so termination can unpause
        // the renderer for its final script even during OnCacheSuspend.
        isCached = true
        let releaseEvents = player.keyboardGamepad.releaseEvents()
        GhostUsageHistory.store.end(ghost.rootDirectory.path)
        eventDelivery.setSuspended(true)
        fileWatchManager.setSuspended(true)
        periodicEventRunner.cancel()
        mouseEventCoordinator.cancel()
        player.setSuspended(true)
        surfaceController.setSuspended(true)
        balloonController.setPresentationHidden(true)
        speechHistoryPresenter?.hide()
        speechHistoryWindowController.close()
        for event in releaseEvents {
            _ = try? await session.handle(event: event)
        }
        _ = try? await session.handle(event: .shiori(id: "OnCacheSuspend", references: [:]))
        guard !isStopping else { return false }
        return true
    }

    func restoreFromCache() async -> Bool {
        guard isCached, !isCacheTransitioning, !isStopping else { return false }
        isCacheTransitioning = true
        defer { isCacheTransitioning = false }
        let script = try? await session.handle(event: .shiori(id: "OnCacheRestore", references: [:]))
        guard !isStopping else { return false }
        surfaceController.setSuspended(false)
        balloonController.setPresentationHidden(false)
        player.setSuspended(false)
        isCached = false
        GhostUsageHistory.store.begin(GhostUsageHistory.identity(ghost), countsBoot: false)
        eventDelivery.setSuspended(false)
        fileWatchManager.setSuspended(false)
        if let script {
            player.play(script, balloon: balloon)
        }
        return true
    }

    private func stop(reason: GhostStopReason) async -> String {
        GhostUsageHistory.store.end(ghost.rootDirectory.path)
        isStopping = true
        textAreaWindowController.close()
        if reason != .vanish {
            eventDelivery.finish()
        } else {
            eventDelivery.setSuspended(false)
        }
        player.cancel()
        if reason != .vanish {
            player.discardSoundPlayback()
        }
        player.setSuspended(false)
        if isCached {
            surfaceController.setPresentationHidden(true)
            surfaceController.setSuspended(false)
        }
        var finalScript = ""
        if reason == .vanish {
            if let script = try? await session.handle(event: .shiori(id: "OnVanishSelected", references: [:])) {
                finalScript = script.rawValue
                await player.playAndWait(
                    script,
                    balloon: balloon,
                    context: .init(eventID: "OnVanishSelected")
                )
                if player.didCancelVanishPlayback {
                    isStopping = false
                    eventDelivery.setSuspended(isCached)
                    fileWatchManager.setSuspended(isCached)
                    player.setSuspended(isCached)
                    surfaceController.setSuspended(isCached)
                    surfaceController.setPresentationHidden(false)
                    return finalScript
                }
            }
            player.keyboardGamepad.reset()
            _ = try? await session.handle(event: SHIORIEventFactory.destroy())
            await session.shutdown()
        } else {
            player.keyboardGamepad.reset()
            _ = try? await session.handle(event: SHIORIEventFactory.destroy())
            if let script = try? await session.stop(reason: reason) {
                finalScript = script.rawValue
                await player.playAndWait(script, balloon: balloon)
            }
        }
        eventDelivery.finish()
        weatherTask?.cancel()
        weatherTask = nil
        periodicEventRunner.cancel()
        mouseEventCoordinator.cancel()
        await webSocketManager.cancelAll()
        httpRequests.cancel(reportFailure: false)
        fileWatchManager.cancelAll()
        player.cancel()
        player.discardSoundPlayback()
        surfaceController.resetContent()
        balloonController.resetContent()
        speechHistoryPresenter?.discard()
        speechHistoryWindowController.close()
        return finalScript
    }

    private func playAndWait(eventID: String) async {
        guard let script = try? await eventDelivery.handle(event: .shiori(id: eventID, references: [:])) else {
            return
        }
        await player.playAndWait(script, balloon: balloon)
    }

    func setIntegratesSpeechHistory(_ integrates: Bool) {
        integratesSpeechHistory = integrates
        if !integrates {
            speechHistoryPresenter?.hide()
        }
    }

    func setWindowMode(_ mode: GhostWindowMode) async {
        windowMode = mode
        await propertySystem.register(values: ["baseware.windowmode": mode.sspIdentifier])
    }

    func showSpeechHistory() {
        if integratesSpeechHistory, speechHistoryPresenter?.show() == true {
            speechHistoryWindowController.close()
            return
        }
        speechHistoryWindowController.show(
            ghostIdentifier: ghost.id.path,
            ghostName: ghost.name,
            textScale: speechHistoryTextScale
        )
    }

    func select(shell newShell: InstalledShell, raisesChangingEvent: Bool = true) {
        do {
            let previousShell = shell
            if raisesChangingEvent {
                send(SHIORIEventFactory.shellChanging(
                    newShellName: newShell.name,
                    previousShellName: previousShell.name,
                    newShellPath: newShell.directory.path
                ))
            }
            try show(shell: newShell)
            send(SHIORIEventFactory.shellChanged(
                shellName: newShell.name,
                ghostName: ghost.name,
                shellPath: newShell.directory.path
            ))
        } catch {
            AppLogStore.shared.error(
                "シェル切り替えエラー「\(newShell.name)」: \(error.localizedDescription)",
                category: "Shell",
                details: String(describing: error),
                ghostName: ghost.name
            )
            onError?(error)
        }
    }

    func select(balloon newBalloon: BalloonDefinition, preservingPlayback: Bool = false) {
        if preservingPlayback {
            guard balloon.directory != newBalloon.directory else { return }
            player.useBalloonDuringPlayback(newBalloon)
        } else {
            player.cancel()
        }
        balloon = newBalloon
        selectionStore.setBalloonDirectoryName(newBalloon.directory.lastPathComponent, for: ghost.id)
        send(SHIORIEventFactory.balloonChange(
            name: newBalloon.name,
            path: newBalloon.directory.path
        ))
    }

    func configurePlayback(characterDelayMilliseconds: Int, dismissalMilliseconds: Int) {
        player.configurePlayback(
            characterDelayMilliseconds: characterDelayMilliseconds,
            postDialogueDismissalMilliseconds: dismissalMilliseconds
        )
    }

    func configureSpeechSynthesis(
        enabled: Bool,
        settingsByScope: [Int: UtataneSettingsStore.SpeechVoiceSettings]
    ) {
        player.configureSpeechSynthesis(
            synthesizer: enabled ? speechSynthesizer : nil,
            configuration: enabled ? { scope in
                (settingsByScope[scope] ?? .init()).synthesisConfiguration
            } : nil
        )
    }

    func configureDisplay(
        shellPercent: Int,
        automaticallyFitsLargeSurfaces: Bool,
        balloonPercent: Int,
        textPercent: Int,
        windowLevelBehavior: GhostWindowLevelBehavior
    ) {
        surfaceController.setDisplayScale(Double(shellPercent) / 100)
        surfaceController.setAutomaticallyFitsLargeSurfaces(automaticallyFitsLargeSurfaces)
        balloonController.setDisplayScale(
            Double(balloonPercent) / 100,
            textScale: Double(textPercent) / 100,
            surfaceScale: Double(shellPercent) / 100
        )
        speechHistoryTextScale = CGFloat(textPercent) / 100
        speechHistoryPresenter?.setTextScale(speechHistoryTextScale)
        self.windowLevelBehavior = windowLevelBehavior
        applyWindowLevel(isTalking: player.isDialogueActive)
    }

    func configureWindowLevel(_ behavior: GhostWindowLevelBehavior) {
        windowLevelBehavior = behavior
        applyWindowLevel(isTalking: player.isDialogueActive)
    }

    private func applyWindowLevel(isTalking: Bool) {
        let staysOnTop = windowLevelBehavior.staysOnTop(isTalking: isTalking)
        surfaceController.setStayOnTop(staysOnTop)
        balloonController.setStayOnTop(staysOnTop)
    }

    func resetWindowPositions() {
        Task { await player.resetWindowPositionsFromMenu(balloon: balloon) }
    }

    func reloadShell() {
        do {
            try show(shell: shell, preservingPlayback: true)
        } catch {
            onError?(error)
        }
    }

    private func show(shell newShell: InstalledShell, preservingPlayback: Bool = false) throws {
        if !preservingPlayback {
            player.cancel()
        }
        let definition = try shellLoader.load(from: newShell.directory)
            .applyingPresentationDefaults(from: ghost)
        balloonController.configure(shell: definition)
        let defaultSurfaces = Dictionary(uniqueKeysWithValues: ghost.characters.map { ($0.scope, $0.defaultSurfaceID) })
        if preservingPlayback {
            try player.reloadShell(definition, defaultSurfaceIDs: defaultSurfaces)
        } else {
            try surfaceController.show(shell: definition, defaultSurfaceIDs: defaultSurfaces)
        }
        player.configure(defaultBalloonSurfaceIDs: Dictionary(uniqueKeysWithValues: ghost.characters.map {
            ($0.scope, $0.defaultBalloonSurfaceID)
        }))
        player.currentMenuShell = newShell.id
        shell = newShell
        updateCharacterEnvironment(for: newShell)
        selectionStore.setShellDirectoryName(newShell.directory.lastPathComponent, for: ghost.id)
    }

    private func configureCharacterEnvironment(for shell: InstalledShell) {
        player.configure(environmentVariables: [
            "selfname": ghost.characterName(for: 0, shell: shell) ?? ghost.name,
            "selfname2": ghost.secondaryCharacterName(shell: shell) ?? ghost.name,
            "keroname": ghost.characterName(for: 1, shell: shell) ?? ""
        ])
    }

    private func updateCharacterEnvironment(for shell: InstalledShell) {
        player.updateEnvironmentVariables([
            "selfname": ghost.characterName(for: 0, shell: shell) ?? ghost.name,
            "selfname2": ghost.secondaryCharacterName(shell: shell) ?? ghost.name,
            "keroname": ghost.characterName(for: 1, shell: shell) ?? ""
        ])
    }

    private func currentSurfaceReferences() -> [Int: String] {
        Dictionary(uniqueKeysWithValues: [0, 1].compactMap { scope in
            surfaceController.surfaceID(for: scope).map { (scope, String($0)) }
        })
    }

    private func configureCallbacks() {
        player.onTranslate = { [weak self] script, context in
            guard let self, context.eventID != "OnTranslate",
                  let translated = try? await eventDelivery.handle(event: .shiori(
                      id: "OnTranslate",
                      references: context.translateReferences(script: script)
                  )), !translated.rawValue.isEmpty
            else { return nil }
            return translated
        }
        player.onOtherGhostTalkModeChange = { [weak self] mode in
            self?.onOtherGhostTalkModeChange?(mode)
        }
        player.onOtherSurfaceChangeNotificationsChange = { [weak self] enabled in
            self?.onOtherSurfaceChangeNotificationsChange?(enabled)
        }
        player.onTalkPlayback = { [weak self] phase, script, context in
            self?.onTalkPlayback?(phase, script, context)
        }
        surfaceController.onMouseEvent = { [weak self] event in
            guard let self else { return }
            if event.kind == .down {
                AppLogStore.shared.debug("Surface mouse down: scope=\(event.scope), region=\(event.region ?? "(none)"), x=\(event.x), y=\(event.y), timecritical=\(player.isTimeCritical)",
                                         category: "Input", ghostName: ghost.name)
            }
            guard !player.isTimeCritical else { return }
            dispatchMouseEvent(event)
        }
        surfaceController.onMouseGesture = { [weak self] event in
            guard let self, !player.isTimeCritical else { return }
            send(.shiori(id: "OnMouseGesture", references: event.references))
        }
        surfaceController.onSurfaceChange = { [weak self] scope, previous, current in
            guard let self else { return }
            send(surfaceController.surfaceChangeEvent(scope: scope, surfaceID: current))
            onSurfaceChanged?(scope, previous, current)
        }
        surfaceController.onDisplayHandover = { [weak self] event in
            self?.send(.shiori(id: "OnDisplayHandover", references: event.references))
        }
        surfaceController.onNarDrop = { [weak self] _, urls in self?.onNarDrop?(urls) }
        surfaceController.onFileDropping = { [weak self] scope, urls in
            guard let event = FileDropEventRouter.dropping(scope: scope, urls: urls) else { return }
            self?.send(event)
        }
        surfaceController.onFileDrop = { [weak self] scope, urls in
            self?.sendFileDropEvents(scope: scope, urls: urls)
        }
        surfaceController.onURLDropping = { [weak self] scope, url in
            self?.send(.shiori(id: "OnURLDragDropping", references: [0: url.absoluteString, 1: String(scope)]))
        }
        surfaceController.onURLDrop = { [weak self] scope, url in
            self?.handleURLDrop(scope: scope, url: url)
        }
        surfaceController.onTextDrop = { [weak self] scope, value in
            self?.send(SHIORIEventFactory.textDrop(value, scope: scope))
        }
        player.onError = { [weak self] error in
            guard let self else { return }
            AppLogStore.shared.error(
                "スクリプト実行エラー: \(error.localizedDescription)",
                category: "Script",
                details: String(describing: error),
                ghostName: ghost.name
            )
            onError?(error)
        }
        player.onDialogueContent = { [weak self] in
            self?.surfaceController.setPresentationHidden(false)
            self?.applyWindowLevel(isTalking: true)
        }
        player.onPlaybackFinished = { [weak self] in
            self?.surfaceController.setPresentationHidden(false)
            self?.applyWindowLevel(isTalking: false)
        }
        player.onSurfaceRestore = { [weak self] in
            guard let self else { return }
            send(.shiori(id: "OnSurfaceRestore", references: currentSurfaceReferences()))
        }
        player.onBalloonClose = { [weak self] script in
            self?.send(.shiori(id: "OnBalloonClose", references: [0: script]))
        }
        player.onBalloonTimeout = { [weak self] script in
            self?.send(.shiori(id: "OnBalloonTimeout", references: [0: script, 1: "0"]))
        }
        player.onBalloonBreak = { [weak self] script, scope, position in
            self?.send(.shiori(id: "OnBalloonBreak", references: [
                0: script, 1: String(scope), 2: String(position)
            ]))
        }
        player.onVanishButtonHold = { [weak self] script, scope, position in
            self?.send(.shiori(id: "OnVanishButtonHold", references: [
                0: script, 1: String(scope), 2: String(position)
            ]))
        }
        player.onChoice = { [weak self] id, arguments in
            if let url = URL(string: id), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) {
                NSWorkspace.shared.open(url)
            } else {
                self?.send(.choice(id: id, arguments: arguments))
            }
        }
        player.onChoiceSelection = { [weak self] label, id, arguments in
            self?.sendChoiceSelection(label: label, id: id, arguments: arguments)
        }
        player.onChoiceSelectEx = nil
        player.onAnchorSelectEx = { [weak self] label, id, arguments in
            self?.sendAnchorSelection(label: label, id: id, arguments: arguments)
        }
        player.onAnchorSelect = nil
        player.onChoiceEnter = { [weak self] label, id, arguments in
            self?.send(.shiori(id: "OnChoiceEnter", references: linkEventReferences(label, id, arguments)))
        }
        player.onChoiceHover = { [weak self] label, id, arguments in
            self?.send(.shiori(id: "OnChoiceHover", references: linkEventReferences(label, id, arguments)))
        }
        player.onAnchorEnter = { [weak self] label, id, arguments in
            self?.send(.shiori(id: "OnAnchorEnter", references: linkEventReferences(label, id, arguments)))
        }
        player.onAnchorHover = { [weak self] label, id, arguments in
            self?.send(.shiori(id: "OnAnchorHover", references: linkEventReferences(label, id, arguments)))
        }
        player.onSoundSpectrum = { [weak self] references in
            guard let self, !isStopping, !eventDelivery.isSuspended else { return }
            do {
                guard let response = try await eventDelivery.response(for: .shiori(id: "OnSoundSpectrum", references: references)) else { return }
                guard !Task.isCancelled else { return }
                if let script = response.script {
                    player.enqueuePeriodic(script, balloon: balloon, eventID: "OnSoundSpectrum")
                }
                forwardCommunication(response)
            } catch {
                AppLogStore.shared.error("OnSoundSpectrumエラー: \(error.localizedDescription)", category: "SHIORI", ghostName: ghost.name)
            }
        }
        player.onSoundStop = { [weak self] file, reason in
            self?.send(.shiori(id: "OnSoundStop", references: [0: file, 1: reason]))
        }
        player.onSoundLoop = { [weak self] file in
            self?.send(.shiori(id: "OnSoundLoop", references: [0: file]))
        }
        player.onSoundError = { [weak self] file, error in
            let nsError = error as NSError
            self?.send(.shiori(id: "OnSoundError", references: [
                0: "play", 1: String(nsError.code), 2: file, 3: error.localizedDescription
            ]))
        }
        player.onChoiceTimeout = { [weak self] script in
            self?.send(.shiori(id: "OnChoiceTimeout", references: [0: script]))
        }
        player.onTrayBalloon = { [weak self] command in
            self?.onTrayBalloon?(command)
        }
        player.onOpen = { [weak self] target in
            if target.lowercased() == "rateofusegraph" {
                self?.onOpenUsageGraph?(); return
            }
            if target.caseInsensitiveCompare("messenger") == .orderedSame {
                self?.onOpenMessenger?()
                return
            }
            if target.caseInsensitiveCompare("backlogviewer") == .orderedSame {
                self?.showSpeechHistory()
                return
            }
            guard let self else { return }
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
        player.onContentAction = { [weak self] action in self?.onContentAction?(action) }
        player.onComponentLifecycle = { [weak self] component, loads in
            await self?.onComponentLifecycle?(component, loads)
        }
        player.onShioriDebugMode = { [weak self] enabled in self?.onShioriDebugMode?(enabled) }
        player.onOtherEvent = { [weak self] target, id, arguments, reflectsResponse in
            await self?.onOtherEvent?(target, id, arguments, reflectsResponse)
        }
        player.onEmbeddedNotification = { [weak self] id, arguments in
            _ = try? await self?.eventDelivery.handle(event: .notification(id: id, references:
                Dictionary(uniqueKeysWithValues: arguments.enumerated().map { ($0.offset, $0.element) })))
        }
        player.onAsynchronousMoveComplete = { [weak self] id, arguments in
            self?.send(.shiori(id: id, references: Dictionary(
                uniqueKeysWithValues: arguments.enumerated().map { ($0.offset, $0.element) }
            )))
        }
        player.onEmbeddedEvent = { [weak self] id, arguments in
            guard let self else { return nil }
            return try? await eventDelivery.handle(event: .shiori(
                id: id,
                references: Dictionary(uniqueKeysWithValues: arguments.enumerated().map {
                    ($0.offset, $0.element)
                })
            ))
        }
        player.onPropertyValue = { [weak self] property in
            guard let self else { return nil }
            if let value = await onExternalPropertyGet?(property) {
                return value
            }
            await propertySystem.replaceListSnapshot(sharedListProperties?() ?? [:])
            await propertySystem.register(values: MacOSPropertySnapshot.values(
                geometryProvider: presentationGeometry
            ).merging(["currentghost.status": player.executionStatus]) { _, new in new })
            return try? await propertySystem.value(for: property)
        }
        player.onGetProperties = { [weak self] eventID, properties in
            guard let self else { return nil }
            await propertySystem.replaceListSnapshot(sharedListProperties?() ?? [:])
            await propertySystem.register(values: MacOSPropertySnapshot.values(
                geometryProvider: presentationGeometry
            ).merging(["currentghost.status": player.executionStatus]) { _, new in new })
            let storedValues = await propertySystem.values(for: properties)
            let values = properties.enumerated().map { index, property in
                player.runtimePropertyValue(for: property) ?? storedValues[index]
            }
            return try? await eventDelivery.handle(event: .shiori(
                id: eventID,
                references: Dictionary(uniqueKeysWithValues: values.enumerated().map { ($0.offset, $0.element) })
            ))
        }
        player.onSetProperty = { [weak self] property, value in
            guard let self else { return }
            if await onExternalPropertySet?(property, value) == true {
                return
            }
            try? await propertySystem.setValue(value, for: property)
        }
        player.onSystemDialog = { [weak self] command in
            guard let self else { return nil }
            let result = systemDialogController.show(command)
            let eventID = command.id.hasPrefix("On")
                ? command.id
                : (result.value == nil ? "OnSystemDialogCancel" : "OnSystemDialog")
            var references = [0: command.kind.rawValue, 1: command.id]
            if let value = result.value {
                references[2] = value
            }
            return try? await eventDelivery.handle(event: .shiori(id: eventID, references: references))
        }
        player.onCloseSystemDialog = { [weak self] id in
            self?.systemDialogController.close(id: id)
        }
        player.onInputBox = { [weak self] command in
            guard let self else { return nil }
            defer {
                if command.id.caseInsensitiveCompare("OnEyesightgameInput") == .orderedSame {
                    onContentAction?(.closeFIRSTEyesight)
                }
            }
            let autocomplete = try? await eventDelivery.handle(event: .shiori(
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

                    onSubmit: { [weak self] value in
                        guard let self else { return }
                        Task {
                            if let response = try? await eventDelivery.handle(event: SHIORIEventFactory.userInput(
                                id: command.id,
                                value: value,
                                supplementalValue: command.supplementalValue,
                                additionalReferences: command.references
                            )), !response.rawValue.isEmpty {
                                player.play(response, balloon: balloon)
                            }
                        }
                    },
                    onCancel: { [weak self] timedOut in
                        guard let self else { return }
                        Task {
                            let response = try? await eventDelivery.handle(event: SHIORIEventFactory.userInputCancel(
                                id: command.id,
                                timedOut: timedOut
                            ))
                            if let response, !response.rawValue.isEmpty {
                                player.play(response, balloon: balloon)
                            } else if timedOut,
                                      let fallback = try? await eventDelivery.handle(event: SHIORIEventFactory.userInput(
                                          id: command.id,
                                          value: "timeout",
                                          supplementalValue: command.supplementalValue,
                                          additionalReferences: command.references
                                      )), !fallback.rawValue.isEmpty
                            {
                                player.play(fallback, balloon: balloon)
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
                let response = try? await eventDelivery.handle(event: SHIORIEventFactory.userInputCancel(
                    id: command.id,
                    timedOut: timedOut
                ))
                if timedOut, response?.rawValue.isEmpty != false {
                    return try? await eventDelivery.handle(event: SHIORIEventFactory.userInput(
                        id: command.id,
                        value: "timeout",
                        supplementalValue: command.supplementalValue,
                        additionalReferences: command.references
                    ))
                }
                return response
            }
            return try? await eventDelivery.handle(event: SHIORIEventFactory.userInput(
                id: command.id,
                value: value,
                supplementalValue: command.supplementalValue,
                additionalReferences: command.references
            ))
        }
        player.onTextAreaBox = { [weak self] command, scope in
            guard let self else { return nil }
            return await textAreaWindowController.showTextArea(
                command: command,
                appearance: .textArea(balloon: balloon, balloonID: command.balloonID, scope: scope, surfaceID: balloonController.displayedSurfaceID(for: scope)),
                sendEvent: { [weak self] event in
                    guard let self, !isStopping else { return nil }
                    return try? await eventDelivery.handle(event: event)
                },
                playResponse: { [weak self] response in
                    guard let self, !response.rawValue.isEmpty else { return }
                    player.play(response, balloon: balloon)
                }
            )
        }
        player.onCloseTextAreaBox = { [weak self] id in self?.textAreaWindowController.close(id: id) }
        player.onCloseInputBox = { [weak self] id in
            self?.textInputWindowController.close(id: id)
        }
        player.onHTTP = { [weak self] request in
            guard let self else { return nil }
            let task = httpRequests.start(url: request.url) { [weak self] lease -> SakuraScript? in
                guard let self, lease.isActive, !Task.isCancelled else { return nil }
                let response = await handleHTTP(request, lease: lease)
                guard lease.isActive, !Task.isCancelled else { return nil }
                if !request.waitsForCompletion, let response, !response.rawValue.isEmpty {
                    player.play(response, balloon: balloon)
                }
                return response
            }
            if request.waitsForCompletion {
                return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
            }
            return nil
        }
        player.onCancelHTTP = { [weak self] url in self?.cancelHTTP(url: url) }
        player.onSchedule = { [weak self] command in
            guard let self, let event = onSchedule?(command) else { return nil }
            return try? await eventDelivery.handle(event: event)
        }
        player.onFileWatch = { [weak self] command in
            guard let self else { return nil }
            let master = ghost.rootDirectory.appending(path: "ghost/master", directoryHint: .isDirectory)
            guard let event = fileWatchManager.handle(command, masterDirectory: master, notify: { [weak self] event in
                self?.send(event)
            }) else { return nil }
            return try? await eventDelivery.handle(event: event)
        }
        player.onNetworkDiagnostic = { [weak self] command in
            guard let self else { return nil }
            return await handleNetworkDiagnostic(command)
        }
        player.onEmptyRecycleBin = { [weak self] in
            guard let self, let references = await onEmptyRecycleBin?(
                ghost.characters.first(where: { $0.scope == 0 })?.name ?? ghost.name
            ) else { return nil }
            return try? await eventDelivery.handle(event: .shiori(
                id: "OnRecycleBinEmpty",
                references: references
            ))
        }
        player.onCheckMail = { [weak self] account in
            guard let self else { return nil }
            return await onCheckMail?(account, session)
        }
        player.onSelectRectangle = { [weak self] scope, enabled in
            guard let self, let event = await onSelectRectangle?(scope, enabled) else { return nil }
            return try? await eventDelivery.handle(event: event)
        }
        player.onWebSocket = { [weak self] command in
            await self?.handleWebSocket(command)
        }
        player.onArchive = { [weak self] command in
            guard let self else { return nil }
            return await handleArchive(command)
        }
        player.onCommunicateBox = { [weak self] initialValue in
            guard let self else { return nil }
            let autocomplete = try? await eventDelivery.handle(event: .shiori(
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
                return try? await eventDelivery.handle(event: SHIORIEventFactory.communicateInputCancel)
            }
            return try? await eventDelivery.handle(event: .shiori(
                id: "OnCommunicate",
                references: [0: "user", 1: value]
            ))
        }
        player.onTeachBox = { [weak self] initialValue in
            guard let self else { return nil }
            _ = try? await eventDelivery.handle(event: SHIORIEventFactory.teachStart)
            let autocomplete = try? await eventDelivery.handle(event: .shiori(
                id: "inputbox.autocomplete",
                references: [0: "teachbox"]
            ))
            guard let value = await textInputWindowController.showPrompt(
                title: String(localized: "文字を入力"),
                initialValue: initialValue,
                autocompleteValues: TextInputWindowController.autocompleteValues(
                    from: autocomplete?.rawValue
                ),
                actionTitle: String(localized: "OK"),
                appearance: textInputAppearance(style: .teach)
            ) else {
                return try? await eventDelivery.handle(event: SHIORIEventFactory.teachInputCancel)
            }
            teachHistory.append(value)
            return try? await eventDelivery.handle(event: SHIORIEventFactory.teach(history: teachHistory))
        }
        player.onOtherGhostTalk = { [weak self] target, script in
            self?.onOtherGhostTalk?(target, script)
        }
        player.onOtherSurfaceChange = { [weak self] target, scope, surfaceID in
            self?.onOtherSurfaceChange?(target, scope, surfaceID)
        }
        player.onWeatherGet = { [weak self] eventID in
            guard let self else { return nil }
            weatherTask?.cancel()
            weatherTask = Task { [weak self] in
                await self?.fetchWeatherAndPlay(eventID: eventID)
            }
            return nil
        }
        player.onSNTPStart = { [weak self] in
            guard let self else { return nil }
            if sntpCoordinator == nil {
                sntpCoordinator = SNTPEventCoordinator { [weak self] id, references in
                    guard let self else { return nil }
                    return try? await eventDelivery.handle(event: .shiori(id: id, references: references))
                }
            }
            return await sntpCoordinator?.start()
        }
        player.onSNTPCorrect = { [weak self] in
            await self?.sntpCoordinator?.correct()
        }
    }

    func nativeShioriProperty(_ property: String) async -> String? {
        if let value = player.runtimePropertyValue(for: property) {
            return value
        }
        await propertySystem.replaceListSnapshot(sharedListProperties?() ?? [:])
        await propertySystem.register(values: MacOSPropertySnapshot.values(geometryProvider: presentationGeometry))
        return try? await propertySystem.value(for: property)
    }

    private static func propertyValues(for ghost: InstalledGhost) -> [String: String] {
        var values = [
            "currentghost.name": ghost.name,
            "currentghost.sakuraname": ghost.characters.first(where: { $0.scope == 0 })?.name ?? ghost.name,
            "currentghost.keroname": ghost.characters.first(where: { $0.scope == 1 })?.name ?? "",
            "currentghost.path": ghost.rootDirectory.path,
            "currentghost.shelllist.count": String(ghost.shells.count)
        ]
        for (index, shell) in ghost.shells.enumerated() {
            let prefix = "currentghost.shelllist.index(\(index))"
            values["\(prefix).name"] = shell.name
            values["\(prefix).path"] = shell.directory.path
            values["\(prefix).index"] = String(index)
            values["currentghost.shelllist(\(shell.name)).name"] = shell.name
            values["currentghost.shelllist(\(shell.name)).path"] = shell.directory.path
            values["currentghost.shelllist(\(shell.name)).index"] = String(index)
        }
        values["currentghost.shelllist.current.name"] = ghost.shells.first?.name ?? ""
        values["currentghost.shelllist.current.path"] = ghost.shells.first?.directory.path ?? ""
        values["currentghost.shelllist.current.index"] = "0"
        return values
    }

    func play(_ script: SakuraScript) {
        player.play(script, balloon: balloon)
    }

    func changeSurface(to surfaceID: Int, scope: Int = 0) {
        try? surfaceController.changeSurface(scope: scope, to: surfaceID)
    }

    private func sendFileDropEvents(scope: Int, urls: [URL]) {
        guard !urls.isEmpty else { return }
        for event in FileDropEventRouter.directoryEvents(scope: scope, urls: urls) {
            send(event)
        }
        Task {
            do {
                let responses = try await FileDropEventRouter.responses(scope: scope, urls: urls) {
                    try await self.eventDelivery.response(for: $0)
                }
                if !responses.isEmpty {
                    for (index, response) in responses.enumerated() {
                        if let script = response.script {
                            if index == 0 {
                                player.play(script, balloon: balloon)
                            } else {
                                player.enqueue(script, balloon: balloon)
                            }
                        }
                        forwardCommunication(response)
                    }
                    return
                }
                if urls.count == 1, let url = urls.first, await onWallpaperDrop?(url) == true {
                    send(.shiori(id: "OnWallpaperChange", references: [0: url.path]))
                    return
                }
                guard let url = urls.first,
                      let viewerEvent = FileDropEventRouter.viewerOpened(scope: scope, urls: urls),
                      NSWorkspace.shared.open(url)
                else { return }
                send(viewerEvent)
            } catch {
                AppLogStore.shared.error(
                    "ファイルドロップ処理エラー: \(error.localizedDescription)",
                    category: "SHIORI",
                    details: "Files: \(urls.map(\.path).joined(separator: "\n"))",
                    ghostName: ghost.name
                )
            }
        }
    }

    private func handleURLDrop(scope: Int, url: URL) {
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
                if let response = try await eventDelivery.response(for: .shiori(
                    id: "OnURLQuery",
                    references: queryReferences
                )), let script = response.script {
                    player.play(script, balloon: balloon)
                    forwardCommunication(response)
                    return
                }
                if isCalendar {
                    guard let onCalendarURLDrop else { throw CocoaError(.featureUnsupported) }
                    try await onCalendarURLDrop(url)
                    return
                }
                guard plannedAction == "nar" else { return }
                send(.shiori(id: "OnURLDropping", references: [
                    0: url.absoluteString, 1: String(scope)
                ]))
                let localURL = try await downloadDroppedNar(from: url)
                send(.shiori(id: "OnURLDropped", references: [
                    0: localURL.path, 1: url.absoluteString, 2: String(scope)
                ]))
                onNarDrop?([localURL])
            } catch {
                send(.shiori(id: "OnURLDropFailure", references: [
                    0: "", 1: urlDropFailureReason(error), 2: url.absoluteString, 3: String(scope)
                ]))
            }
        }
    }

    func updateEnvironmentVariables(_ variables: [String: String]) {
        player.updateEnvironmentVariables(variables)
    }

    private func handleHTTP(_ command: SakuraScriptHTTPRequest, lease: HTTPRequestTracker.Lease) async -> SakuraScript? {
        let masterDirectory = ghost.rootDirectory.appending(path: "ghost/master", directoryHint: .isDirectory)
        var started: TimeInterval?
        let destination = SakuraScriptHTTPRequestBuilder.destination(command, masterDirectory: masterDirectory, invocationID: lease.id)
        do {
            let prepared = try SakuraScriptHTTPRequestBuilder.prepare(command, masterDirectory: masterDirectory,
                                                                      allowedRoots: [ContentRoot.contentDirectory] + ContentRoot.ghostReadDirectories + ContentRoot.balloonReadDirectories)
            let request = prepared.request
            let progress: HTTPTransferClient.ProgressHandler? = if command.notifiesProgress {
                { [weak self] data, response in
                    guard let self, lease.isActive,
                          let event = SakuraScriptHTTPEventSupport.progressEvent(
                              command: command,
                              data: data,
                              response: response,
                              masterDirectory: masterDirectory,
                              destination: destination
                          )
                    else { return }
                    _ = try? await eventDelivery.handle(event: event)
                }
            } else {
                nil
            }
            let streaming: HTTPTransferClient.StreamingHandler? = if command.streamingMode != nil {
                { [weak self] value, response in
                    guard let self, lease.isActive,
                          let event = SakuraScriptHTTPEventSupport.streamingEvent(
                              command: command,
                              value: value,
                              response: response,
                              masterDirectory: masterDirectory,
                              destination: destination
                          )
                    else { return }
                    _ = try? await eventDelivery.handle(event: event)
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
                _ = try? await eventDelivery.handle(event: event)
            }
            try Task.checkCancellation()
            started = nil
            if let event = HTTPTransferClient.infoEvent(command: command, elapsed: elapsed, response: httpResponse, redirects: transfer.redirects) {
                _ = try? await eventDelivery.handle(event: event)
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
                return try? await eventDelivery.handle(event: event)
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
                    return try await eventDelivery.handle(event: SHIORIEventFactory.executeRSSComplete(
                        eventID: eventID,
                        records: records
                    ))
                } catch {
                    guard let eventID = command.eventID else { return nil }
                    return try? await eventDelivery.handle(event: SHIORIEventFactory.executeRSSFailure(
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
                    return try await eventDelivery.handle(event: SakuraScriptCalendarSupport.completeEvent(
                        data: data,
                        command: command
                    ))
                } catch {
                    return try? await eventDelivery.handle(event: SakuraScriptCalendarSupport.failureEvent(
                        command: command,
                        reason: "parse",
                        cookie: cookie,
                        headers: headers
                    ))
                }
            }

            let result = try httpResult()
            guard let eventID = command.eventID else { return nil }
            return try await eventDelivery.handle(event: SHIORIEventFactory.executeHTTPComplete(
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
                _ = try? await eventDelivery.handle(event: event)
            }
            if (error as NSError).domain == NSURLErrorDomain,
               (error as NSError).code == NSURLErrorTimedOut
            {
                let timeout = min(max(command.timeoutSeconds ?? 60, 0.1), 300)
                send(.shiori(id: "OnNetworkHeavy", references: [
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
            return try? await eventDelivery.handle(event: event)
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

    func handleArchive(_ command: SakuraScriptArchiveCommand) async -> SakuraScript? {
        let runner = ArchiveOperationRunner()
        let masterDirectory = ghost.rootDirectory.appending(path: "ghost/master", directoryHint: .isDirectory)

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
                return try await eventDelivery.handle(event: SHIORIEventFactory.extractArchiveComplete(
                    eventID: eventID,
                    fileCount: result.fileCount,
                    compressedBytes: result.compressedBytes,
                    uncompressedBytes: result.uncompressedBytes
                ))
            } catch let error as ArchiveOperationError {
                guard let eventID else { return nil }
                return try? await eventDelivery.handle(event: SHIORIEventFactory.extractArchiveFailure(
                    eventID: eventID,
                    reason: error.errorCode
                ))
            } catch {
                guard let eventID else { return nil }
                return try? await eventDelivery.handle(event: SHIORIEventFactory.extractArchiveFailure(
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
                return try await eventDelivery.handle(event: SHIORIEventFactory.compressArchiveComplete(
                    eventID: eventID,
                    fileCount: result.fileCount,
                    compressedBytes: result.compressedBytes,
                    uncompressedBytes: result.uncompressedBytes
                ))
            } catch let error as ArchiveOperationError {
                guard let eventID else { return nil }
                return try? await eventDelivery.handle(event: SHIORIEventFactory.compressArchiveFailure(
                    eventID: eventID,
                    reason: error.errorCode
                ))
            } catch {
                guard let eventID else { return nil }
                return try? await eventDelivery.handle(event: SHIORIEventFactory.compressArchiveFailure(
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
                panel.nameFieldStringValue = "\(ghost.name).nar"
                panel.allowedContentTypes = [.init(filenameExtension: "nar")!]
                guard panel.runModal() == .OK, let url = panel.url else { return nil }
                archiveURL = url
            }
            let sourceURL = sourceDirectoryPath.map(resolvePath) ?? ghost.rootDirectory
            do {
                let references = narCreationEventReferences(sourceURL: sourceURL, archiveURL: archiveURL)
                _ = try? await eventDelivery.handle(event: .shiori(id: "OnNarCreating", references: references))
                let result = try runner.compress(destinationArchiveURL: archiveURL, sourceDirectoryURL: sourceURL)
                let standardResponse = try? await eventDelivery.handle(event: .shiori(
                    id: "OnNarCreated",
                    references: references
                ))
                guard let eventID else { return standardResponse }
                let id = eventID.hasPrefix("On") ? eventID : "OnCreateNarComplete"
                return try await eventDelivery.handle(event: .shiori(id: id, references: [
                    0: eventID,
                    1: String(result.fileCount),
                    2: String(result.compressedBytes),
                    3: String(result.uncompressedBytes)
                ])) ?? standardResponse
            } catch let error as ArchiveOperationError {
                guard let eventID else { return nil }
                let id = eventID.hasPrefix("On") ? "\(eventID)Failure" : "OnCreateNarFailure"
                return try? await eventDelivery.handle(event: .shiori(id: id, references: [
                    0: eventID,
                    1: error.errorCode
                ]))
            } catch {
                guard let eventID else { return nil }
                let id = eventID.hasPrefix("On") ? "\(eventID)Failure" : "OnCreateNarFailure"
                return try? await eventDelivery.handle(event: .shiori(id: id, references: [
                    0: eventID,
                    1: "open failed"
                ]))
            }
        case let .dumpSurface(command):
            let destinationURL = command.directoryPath.map(resolvePath)
                ?? masterDirectory.appending(path: "var", directoryHint: .isDirectory)
            do {
                let root = ghost.rootDirectory.resolvingSymlinksInPath().standardizedFileURL.path
                let destination = destinationURL.resolvingSymlinksInPath().standardizedFileURL.path
                guard destination == root || destination.hasPrefix(root + "/") else {
                    throw CocoaError(.fileWriteNoPermission)
                }
                let count = try surfaceController.dumpSurfaceImages(
                    to: destinationURL,
                    scope: command.scope,
                    surfaceList: command.surfaceList,
                    prefix: command.prefix,
                    cropsFromZero: command.cropsFromZero,
                    animationID: command.animationID
                )
                guard let eventID = command.eventID else { return nil }
                let id = eventID.hasPrefix("On") ? eventID : "OnDumpSurfaceComplete"
                return try await eventDelivery.handle(event: .shiori(id: id, references: [
                    0: String(count)
                ]))
            } catch {
                guard let eventID = command.eventID else { return nil }
                let id = eventID.hasPrefix("On") ? "\(eventID)Failure" : "OnDumpSurfaceFailure"
                return try? await eventDelivery.handle(event: .shiori(id: id, references: [
                    0: destinationURL.path
                ]))
            }
        case let .dumpBalloon(command):
            let destinationURL = command.directoryPath.map(resolvePath)
                ?? masterDirectory.appending(path: "var", directoryHint: .isDirectory)
            do {
                let root = ghost.rootDirectory.resolvingSymlinksInPath().standardizedFileURL.path
                let destination = destinationURL.resolvingSymlinksInPath().standardizedFileURL.path
                guard destinationURL.lastPathComponent != ".utatane-rejected-path",
                      destination == root || destination.hasPrefix(root + "/")
                else {
                    throw CocoaError(.fileWriteNoPermission)
                }
                let count = try balloonController.dumpBalloonImage(
                    to: destinationURL, scope: command.scope, prefix: command.prefix, hiddenItems: command.hiddenItems
                )
                guard let eventID = command.eventID else { return nil }
                let id = eventID.hasPrefix("On") ? eventID : "OnDumpBalloonComplete"
                return try await eventDelivery.handle(event: .shiori(id: id, references: [
                    0: String(count)
                ]))
            } catch {
                guard let eventID = command.eventID else { return nil }
                let id = eventID.hasPrefix("On") ? "\(eventID)Failure" : "OnDumpBalloonFailure"
                return try? await eventDelivery.handle(event: .shiori(id: id, references: [
                    0: destinationURL.path
                ]))
            }
        case let .createUpdateData(outputPath, eventID):
            let targetURL = outputPath.flatMap { $0.isEmpty ? nil : resolvePath($0) }
                ?? ghost.rootDirectory.appending(path: "updates2.dau")
            do {
                _ = try? await eventDelivery.handle(event: .shiori(id: "OnUpdatedataCreating", references: [:]))
                let generator = UpdateDataGenerator()
                guard targetURL.lastPathComponent != ".utatane-rejected-path" else {
                    throw CocoaError(.fileWriteNoPermission)
                }
                let result = try outputPath?.isEmpty != false
                    ? generator.generateStandard(in: ghost.rootDirectory)
                    : generator.generate(in: ghost.rootDirectory, outputURL: targetURL)
                let standardResponse = try? await eventDelivery.handle(event: .shiori(
                    id: "OnUpdatedataCreated",
                    references: [:]
                ))
                guard let eventID else { return standardResponse }
                let id = eventID.hasPrefix("On") ? eventID : "OnCreateUpdateDataComplete"
                return try await eventDelivery.handle(event: .shiori(id: id, references: [
                    0: String(result.fileCount),
                    1: targetURL.path
                ])) ?? standardResponse
            } catch {
                guard let eventID else { return nil }
                let id = eventID.hasPrefix("On") ? "\(eventID)Failure" : "OnCreateUpdateDataFailure"
                return try? await eventDelivery.handle(event: .shiori(id: id, references: [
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

    private func cancelHTTP(url: String?) {
        httpRequests.cancel(url: url)
    }

    private func handleNetworkDiagnostic(_ command: SakuraScriptNetworkDiagnostic) async -> SakuraScript? {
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
                _ = try? await self.eventDelivery.handle(event: .shiori(id: id, references: [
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
            return try? await eventDelivery.handle(event: .shiori(id: id, references: [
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
            return try? await eventDelivery.handle(event: SHIORIEventFactory.nsLookup(
                id: id,
                eventLabel: eventID,
                host: host,
                reverse: reverse,
                result: result.succeeded && !value.isEmpty ? value : nil
            ))
        }
    }

    private func sendAnchorSelection(label: String, id: String, arguments: [String]) {
        Task {
            do {
                let extended = try await eventDelivery.response(for: SHIORIEventFactory.anchorSelectExtended(
                    label: label,
                    id: id,
                    arguments: arguments
                ))
                if let extended {
                    forwardCommunication(extended)
                    if let script = extended.script, !script.rawValue.isEmpty {
                        player.interrupt(with: script, balloon: balloon)
                        return
                    }
                }

                guard let legacy = try await eventDelivery.response(for: SHIORIEventFactory.anchorSelect(id: id)) else {
                    return
                }
                if let script = legacy.script, !script.rawValue.isEmpty {
                    player.interrupt(with: script, balloon: balloon)
                }
                forwardCommunication(legacy)
            } catch {
                AppLogStore.shared.error(
                    "アンカー選択イベント処理エラー: \(error.localizedDescription)",
                    category: "SHIORI",
                    details: "Anchor: \(id)\nError: \(error)",
                    ghostName: ghost.name
                )
                onError?(error)
            }
        }
    }

    private func sendChoiceSelection(label: String, id: String, arguments: [String]) {
        if let url = URL(string: id), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) {
            NSWorkspace.shared.open(url)
            return
        }
        Task {
            do {
                let extended = try await eventDelivery.response(for: SHIORIEventFactory.choiceSelectExtended(
                    label: label,
                    id: id,
                    arguments: arguments
                ))
                if let extended {
                    forwardCommunication(extended)
                    if let script = extended.script, !script.rawValue.isEmpty {
                        player.play(script, balloon: balloon)
                        return
                    }
                }

                guard let legacy = try await eventDelivery.response(for: SHIORIEventFactory.choiceSelect(
                    id: id,
                    arguments: arguments
                )) else { return }
                if let script = legacy.script, !script.rawValue.isEmpty {
                    player.play(script, balloon: balloon)
                }
                forwardCommunication(legacy)
            } catch {
                AppLogStore.shared.error(
                    "選択肢イベント処理エラー: \(error.localizedDescription)",
                    category: "SHIORI",
                    details: "Choice: \(id)\nError: \(error)",
                    ghostName: ghost.name
                )
                onError?(error)
            }
        }
    }

    private func textInputAppearance(
        style: BalloonInputStyle,
        balloonID: Int? = nil
    ) -> TextInputWindowController.Appearance {
        let loader = BalloonLoader()
        let id = balloonID ?? style.rawValue
        let effective = loader.effectiveInputDefinition(for: balloon, id: id)
        return TextInputWindowController.Appearance(
            balloon: effective,
            backgroundImageURL: loader.inputImageURL(id: id, in: balloon)
        )
    }

    private func handleWebSocket(_ command: SakuraScriptWebSocketCommand) async {
        switch command {
        case let .connect(url, eventID, headerLines, protocolName, info):
            await webSocketManager.connect(
                url: url,
                eventID: eventID,
                headers: Self.webSocketHeaders(headerLines),
                protocolName: protocolName, info: info
            ) { [weak self] event in
                await self?.handleWebSocketEvent(event)
            }
        case let .sendText(url, value): await webSocketManager.sendText(url: url, value: value)
        case let .sendBinary(url, value): await webSocketManager.sendBinary(url: url, value: value)
        case let .close(url, code): await webSocketManager.close(url: url, code: code)
        case let .cancel(url): await webSocketManager.cancel(url: url)
        }
    }

    private func handleWebSocketEvent(_ event: WebSocketSessionEvent) async {
        let payload = event.shioriEvent
        guard let response = try? await eventDelivery.handle(event: .shiori(id: payload.id, references: payload.references)),
              !response.rawValue.isEmpty
        else { return }
        player.play(response, balloon: balloon)
    }

    private static func webSocketHeaders(_ lines: [String]) -> [String: String] {
        Dictionary(uniqueKeysWithValues: lines.compactMap { line -> (String, String)? in
            let fields = line.split(separator: ":", maxSplits: 1).map(String.init)
            guard fields.count == 2 else { return nil }
            return (fields[0], fields[1].trimmingCharacters(in: .whitespaces))
        })
    }

    private func fetchWeatherAndPlay(eventID: String) async {
        let script = await handleWeatherGet(eventID: eventID)
        guard !isStopping, !Task.isCancelled else { return }
        player.play(script, balloon: balloon)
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
        if let response = try? await eventDelivery.handle(event: .shiori(id: eventID, references: references)),
           !response.rawValue.isEmpty
        {
            return response
        }
        return SakuraScript(rawValue: "\\0\\s[6]\(fallback)\\e")
    }

    private func forwardCommunication(_ response: PersonalityResponse) {
        guard let target = response.references[0], !target.isEmpty,
              let sentence = response.references[1], !sentence.isEmpty else { return }
        onCommunication?(target, sentence)
    }
}
