import AppKit
import CoreText
import UtataneBalloon
import UtataneCore
import UtataneSakuraScript
import UtataneShell

public enum SakuraScriptOpenTargetResolver {
    public static func resolve(_ target: String, relativeTo masterDirectory: URL) -> URL? {
        guard let url = URL(string: target), let scheme = url.scheme?.lowercased() else {
            return nil
        }
        switch scheme {
        case "http", "https", "mailto":
            return url
        case "file":
            let absoluteURL = URL(fileURLWithPath: url.path).standardizedFileURL
            if FileManager.default.fileExists(atPath: absoluteURL.path) {
                return absoluteURL
            }
            let relativePath = url.path.drop(while: { $0 == "/" })
            guard !relativePath.isEmpty else { return nil }
            let root = masterDirectory.standardizedFileURL
            let candidate = root.appending(path: String(relativePath)).standardizedFileURL
            guard candidate.path.hasPrefix(root.path + "/"),
                  FileManager.default.fileExists(atPath: candidate.path)
            else { return nil }
            return candidate
        default:
            return nil
        }
    }
}

public enum SakuraScriptPlaybackPolicy: Sendable, Equatable {
    case trusted
    case externalMessage
}

public struct SakuraScriptPlaybackContext: Sendable, Equatable {
    public let eventID: String?
    public let references: [Int: String]
    public let flags: [String]
    public let pluginOrigin: SakuraScriptPluginOrigin?

    public init(eventID: String? = nil, references: [Int: String] = [:], flags: [String] = [], pluginOrigin: SakuraScriptPluginOrigin? = nil) {
        self.eventID = eventID
        self.references = references
        self.flags = flags
        self.pluginOrigin = pluginOrigin
    }
}

public enum SakuraScriptTalkPhase: Sendable, Equatable {
    case before
    case after
}

func filteredSakuraScriptTokens(
    _ tokens: [SakuraScriptToken],
    policy: SakuraScriptPlaybackPolicy
) -> [SakuraScriptToken] {
    guard policy == .externalMessage else { return tokens }
    return tokens.filter { allowsSakuraScriptToken($0, policy: policy) }
}

private func allowsSakuraScriptToken(_ token: SakuraScriptToken, policy: SakuraScriptPlaybackPolicy) -> Bool {
    guard policy == .externalMessage else { return true }
    return switch token {
    case .text,
         .scope,
         .surface,
         .namedSurface,
         .animation,
         .stopAnimation,
         .pauseAnimation,
         .resumeAnimation,
         .balloonSurface,
         .lineBreak,
         .cursorMove,
         .automaticLineBreak,
         .partialClear,
         .wait,
         .waitUntil,
         .waitForClick,
         .balloonTimeout,
         .balloonWait,
         .balloonOffset,
         .balloonAlignment,
         .balloonMarker,
         .balloonNumber,
         .serikoTalk,
         .autoscroll,
         .marker,
         .font,
         .quickSection,
         .voiceMode,
         .synchronizeScopes,
         .clear,
         .clearAll,
         .end:
        true
    default:
        false
    }
}

private struct PlaybackToken {
    let token: SakuraScriptToken
    var source: String?
    var location: SakuraScriptSourceLocation?
    var pluginOrigin: SakuraScriptPluginOrigin?

    func expandedText(_ text: String) -> PlaybackToken {
        PlaybackToken(token: .text(text), source: source, location: location.map { .init(range: $0.range) }, pluginOrigin: pluginOrigin)
    }
}

@MainActor
public final class SakuraScriptPlayer {
    private static var signaledSyncObjects: Set<String> = []
    private let parser = SakuraScriptParser()
    private let imageLoader = SurfaceImageLoader()
    let surfaceWindowController: SurfaceWindowController
    public func applyLegacyBalloonOffsets(_ offsets: [Int: [Int]]) {
        for (scope, pair) in offsets where pair.count == 2 {
            balloonWindowController.legacyOffsets[scope] = NSPoint(x: pair[0], y: pair[1])
        }
    }

    private let balloonWindowController: BalloonWindowController
    public var keyboardGamepad = KeyboardGamepad()
    let geometryProvider: any PresentationGeometryProviding
    private var characterDelayMilliseconds = 50
    private var postDialogueDismissalMilliseconds: Int
    private var playbackGeneration: UInt64 = 0
    private var playbackBlocksPeriodicTalk = true
    private var playbackTask: Task<Void, Never>?
    private struct QueuedPlayback {
        let script: SakuraScript
        let balloon: BalloonDefinition
        let characterDelayMilliseconds: Int?
        let policy: SakuraScriptPlaybackPolicy
        let sstpMessage: String?
        let context: SakuraScriptPlaybackContext
    }

    private var queuedPlaybacks: [QueuedPlayback] = []
    private var pendingInterrupts: [[PlaybackToken]] = []
    private var dismissalTask: Task<Void, Never>?
    private var surfaceRestoreTask: Task<Void, Never>?
    private let surfaceRestoreDelayMilliseconds: Int
    private var fastForwardRequested = false
    private var advanceRequested = false
    private var isWaitingForClick = false
    private var isPlaybackComplete = false
    private var defaultBalloonSurfaceIDs: [Int: Int] = [:]
    private var playbackContinuation: CheckedContinuation<Void, Never>?
    var menuShells: [InstalledShell] = []
    public var currentMenuShell: URL?
    var hiddenShells: Set<URL> = []
    let soundPlayer = SakuraScriptSoundPlayer()
    var isSoundMuted: Bool {
        get { soundPlayer.isMuted }
        set { soundPlayer.isMuted = newValue }
    }

    func soundPropertyValue(for property: String) -> String? {
        soundPlayer.propertyValue(for: property)
    }

    private var environmentVariables: [String: String] = [:]
    private var eventTimers: [String: Task<Void, Never>] = [:]
    private var currentBalloon: BalloonDefinition?
    private var completedDialogueTimeoutMilliseconds: Int?
    private var notifiesChoiceTimeout = false
    private var resourceBaseDirectory: URL?
    private var currentScriptRawValue = ""
    private var activatedLinkKind: BalloonTextLink.Kind?
    private var enteredLinkKind: BalloonTextLink.Kind?
    private var preventsUserBreak = false
    private var interactionMode: SakuraScriptInteractionMode?
    private var speechHistoryStore: SpeechHistoryStore?
    private var speechHistoryContext: SpeechHistoryContext?
    private var speechSynthesizer: (any SpeechSynthesizing)?
    private var speechSynthesisConfiguration: ((Int) -> SpeechSynthesisConfiguration?)?
    private var currentPlaybackScope = 0
    private var currentPlaybackCharacterPosition = 0
    private var currentSSTPMessage: String?
    private var currentPlaybackContext = SakuraScriptPlaybackContext()
    private var consumedPluginInteractions: Set<UUID> = []
    private var activatedPluginOrigin: SakuraScriptPluginOrigin?
    private var pluginInteractionRevision: UInt64 = 0
    private var runtimeBalloonStyles: [Int: Int] = [:]
    public var additionalImageDirectories: [URL] = []
    public private(set) var didCancelVanishPlayback = false

    public private(set) var isTimeCritical = false
    private var statusActivities: [UUID: String] = [:]

    public var executionStatus: String {
        var states: [String] = []
        if playbackTask != nil {
            states.append("talking")
        }
        if let interactionMode {
            states.append(interactionMode == .passive ? "passive" : "induction")
        }
        if isTimeCritical {
            states.append("timecritical")
        }
        if preventsUserBreak {
            states.append("nouserbreak")
        }
        let visible = balloonWindowController.visibleScopes
        if statusActivities.values.contains("online") || visible.contains(where: { balloonWindowController.isOnlineMarkerVisible(scope: $0) }) {
            states.append("online")
        }
        if visible.contains(where: { balloonWindowController.textAndLinks(for: $0)?.1.contains(where: { $0.kind == .choice }) == true }) {
            states.append("choosing")
        }
        if NSApp?.isHidden == true {
            states.append("minimizing")
        }
        let openings = Set(statusActivities.values.filter { $0 != "online" }).sorted()
        if !openings.isEmpty {
            states.append("opening(" + openings.joined(separator: "/") + ")")
        }
        if !visible.isEmpty {
            states.append("balloon(" + visible.map { "\($0)=\(balloonWindowController.displayedSurfaceID(for: $0) ?? 0)" }.joined(separator: "/") + ")")
        }
        return states.joined(separator: ",")
    }

    public func acceptsSSTP(owned: Bool, queues: Bool) -> Bool {
        owned || queues || !isTimeCritical
    }

    public var onError: (@MainActor (Error) -> Void)?
    public var onChoice: (@MainActor (String, [String]) -> Void)?
    public var onChoiceSelectEx: (@MainActor (String, String, [String]) -> Void)?
    public var onChoiceSelection: (@MainActor (String, String, [String]) -> Void)?
    public var onAnchorSelect: (@MainActor (String) -> Void)?
    public var onAnchorSelectEx: (@MainActor (String, String, [String]) -> Void)?
    public var onChoiceEnter: (@MainActor (String?, String?, [String]) -> Void)?
    public var onChoiceHover: (@MainActor (String, String, [String]) -> Void)?
    public var onAnchorEnter: (@MainActor (String?, String?, [String]) -> Void)?
    public var onAnchorHover: (@MainActor (String, String, [String]) -> Void)?
    public var onSoundSpectrum: (@MainActor ([Int: String]) async -> Void)?
    public var onSoundStop: (@MainActor (String, String) -> Void)?
    public var onSoundLoop: (@MainActor (String) -> Void)?
    public var onSoundError: (@MainActor (String, Error) -> Void)?
    public var onChoiceTimeout: (@MainActor (String) -> Void)?
    public var onBalloonClose: (@MainActor (String) -> Void)?
    public var onBalloonTimeout: (@MainActor (String) -> Void)?
    public var onBalloonBreak: (@MainActor (String, Int, Int) -> Void)?
    public var onVanishButtonHold: (@MainActor (String, Int, Int) -> Void)?
    public var onTrayBalloon: (@MainActor (SakuraScriptTrayBalloon) -> Void)?
    public var onTranslate: (@MainActor (SakuraScript, SakuraScriptPlaybackContext) async -> SakuraScript?)?
    public var onTalkPlayback: (@MainActor (SakuraScriptTalkPhase, SakuraScript, SakuraScriptPlaybackContext) -> Void)?
    public var onEmbeddedNotification: (@MainActor (String, [String]) async -> Void)?
    public var onEmbeddedEvent: (@MainActor (String, [String]) async -> SakuraScript?)?
    public var onAsynchronousMoveComplete: (@MainActor (String, [String]) -> Void)?
    public var onTextAreaBox: (@MainActor (SakuraScriptInputCommand, Int) async -> SakuraScript?)?
    public var onCloseTextAreaBox: (@MainActor (String) -> Void)?
    public var onInputBox: (@MainActor (SakuraScriptInputCommand) async -> SakuraScript?)?
    public var onPluginInputBox: (@MainActor (SakuraScriptPluginOrigin, SakuraScriptInputCommand, Int) async -> SakuraScriptPluginPlayback?)?
    public var onSystemDialog: (@MainActor (SakuraScriptSystemDialogCommand) async -> SakuraScript?)?
    public var onCloseSystemDialog: (@MainActor (String) -> Void)?
    public var onHTTP: (@MainActor (SakuraScriptHTTPRequest) async -> SakuraScript?)?
    public var onSchedule: (@MainActor (SakuraScriptScheduleCommand) async -> SakuraScript?)?
    public var onFileWatch: (@MainActor (SakuraScriptFileWatchCommand) async -> SakuraScript?)?
    public var onCancelHTTP: (@MainActor (String?) -> Void)?
    public var onNetworkDiagnostic: (@MainActor (SakuraScriptNetworkDiagnostic) async -> SakuraScript?)?
    public var onEmptyRecycleBin: (@MainActor () async -> SakuraScript?)?
    public var onCheckMail: (@MainActor (String?) async -> SakuraScript?)?
    public var onSelectRectangle: (@MainActor (Int, Bool) async -> SakuraScript?)?
    public var onWebSocket: (@MainActor (SakuraScriptWebSocketCommand) async -> Void)?
    public var onWeatherGet: (@MainActor (String) async -> SakuraScript?)?
    public var onSNTPStart: (@MainActor () async -> SakuraScript?)?
    public var onSNTPCorrect: (@MainActor () async -> SakuraScript?)?
    public var onArchive: (@MainActor (SakuraScriptArchiveCommand) async -> SakuraScript?)?
    public var onPropertyValue: (@MainActor (String) async -> String?)?
    public var onGetProperties: (@MainActor (String, [String]) async -> SakuraScript?)?
    public var onSetProperty: (@MainActor (String, String) async -> Void)?
    public var onCloseInputBox: (@MainActor (String) -> Void)?
    public var onCommunicateBox: (@MainActor (String) async -> SakuraScript?)?
    public var onTeachBox: (@MainActor (String) async -> SakuraScript?)?
    public var onOtherGhostTalk: (@MainActor (String, String) -> Void)?
    public var onOtherSurfaceChange: (@MainActor (String, Int, Int) -> Void)?
    public var onOtherGhostTalkModeChange: (@MainActor (SakuraScriptOtherGhostTalkMode) -> Void)?
    public var onOtherSurfaceChangeNotificationsChange: (@MainActor (Bool) -> Void)?
    public var onOpen: (@MainActor (String) -> Void)?
    public var onContentAction: (@MainActor (SakuraScriptContentAction) -> Void)?
    public var onComponentLifecycle: (@MainActor (SakuraScriptComponent, Bool) async -> Void)?
    public var onShioriDebugMode: (@MainActor (Bool) -> Void)?
    public var onOtherEvent: (@MainActor (String, String, [String], Bool) async -> Void)?
    public var onPluginSelection: (@MainActor (SakuraScriptPluginOrigin, BalloonTextLink, String) async -> SakuraScriptPluginPlayback?)?
    public var onPluginEvent: (@MainActor (String, String, [String], Bool) async -> SakuraScriptPluginPlayback?)?
    public var onDialogueContent: (@MainActor () -> Void)?
    public var onSpeechSynthesisActivity: (@MainActor (Bool) -> Void)?
    public var onSurfaceRestore: (@MainActor () -> Void)?
    public var onPlaybackFinished: (@MainActor () -> Void)?

    /// A snapshot of the script actually being played, after translation.
    public var playbackPosition: SakuraScriptPlaybackPosition? {
        guard playbackTask != nil || isPlaybackComplete else { return nil }
        return .init(script: currentScriptRawValue, scope: currentPlaybackScope,
                     characterOffset: currentPlaybackCharacterPosition)
    }

    public var sstpBreakEvent: GhostEvent? {
        guard playbackTask != nil, currentSSTPMessage != nil, let playbackPosition else { return nil }
        return .shiori(id: "OnSSTPBreak", references: playbackPosition.references)
    }

    private func playbackTokens(_ script: SakuraScript, policy: SakuraScriptPlaybackPolicy = .trusted, pluginOrigin: SakuraScriptPluginOrigin? = nil) -> [PlaybackToken] {
        if currentPlaybackContext.flags.contains("strict") {
            for diagnostic in parser.diagnostics(script.rawValue) {
                AppLogStore.shared.warning(diagnostic.message, category: "SakuraScript", details: "位置: \(diagnostic.range.lowerBound)..<\(diagnostic.range.upperBound)")
            }
        }
        return parser.parseLocated(script.rawValue).filter { allowsSakuraScriptToken($0.token, policy: policy) }.map {
            PlaybackToken(token: $0.token, source: script.rawValue, location: $0.location, pluginOrigin: pluginOrigin)
        }
    }

    public var isDialogueActive: Bool {
        playbackTask != nil || (isPlaybackComplete && !balloonWindowController.visibleScopes.isEmpty)
    }

    public var canTalk: Bool {
        interactionMode == nil && (!isDialogueActive || (!playbackBlocksPeriodicTalk && !isTimeCritical
                && balloonWindowController.visibleScopes.isEmpty))
    }

    public var isSpeechSynthesisEnabled: Bool {
        speechSynthesizer != nil && speechSynthesisConfiguration != nil
    }

    public func configureSpeechHistory(
        store: SpeechHistoryStore?,
        context: SpeechHistoryContext?
    ) {
        speechHistoryStore = store
        speechHistoryContext = context
    }

    public func configureSpeechSynthesis(
        synthesizer: (any SpeechSynthesizing)?,
        configuration: ((Int) -> SpeechSynthesisConfiguration?)?
    ) {
        speechSynthesizer?.stop()
        speechSynthesizer = synthesizer
        speechSynthesisConfiguration = configuration
    }

    public init(
        surfaceWindowController: SurfaceWindowController,
        balloonWindowController: BalloonWindowController,
        geometryProvider: any PresentationGeometryProviding = SystemPresentationGeometryProvider(),
        postDialogueDismissalMilliseconds: Int = 10000,
        surfaceRestoreDelayMilliseconds: Int = 15000
    ) {
        self.surfaceWindowController = surfaceWindowController
        self.balloonWindowController = balloonWindowController
        self.geometryProvider = geometryProvider
        surfaceWindowController.onPresentationMove = { [weak balloonWindowController] scope, delta, reason in
            balloonWindowController?.moveWithSurface(by: delta, scope: scope, reason: reason)
        }
        self.postDialogueDismissalMilliseconds = postDialogueDismissalMilliseconds
        self.surfaceRestoreDelayMilliseconds = max(0, surfaceRestoreDelayMilliseconds)
        soundPlayer.isScriptBusy = { [weak self] in
            guard let self else { return false }
            return playbackTask != nil || !queuedPlaybacks.isEmpty
        }
        soundPlayer.onSpectrumEnd = { [weak self] in self?.finishPeriodicDisplay(eventID: "OnSoundSpectrum") }
        soundPlayer.onSpectrum = { [weak self] references in await self?.onSoundSpectrum?(references) }
        soundPlayer.onStop = { [weak self] file, reason in self?.onSoundStop?(file, reason) }
        soundPlayer.onLoop = { [weak self] file in self?.onSoundLoop?(file) }
        soundPlayer.onError = { [weak self] file, error in self?.onSoundError?(file, error) }
        balloonWindowController.onClick = { [weak self] _ in
            self?.advance()
        }
        balloonWindowController.onDoubleClick = { [weak self] scope in
            guard let self else { return }
            if currentPlaybackContext.eventID == "OnVanishSelected" {
                didCancelVanishPlayback = true
                onVanishButtonHold?(
                    currentScriptRawValue,
                    scope,
                    currentPlaybackCharacterPosition
                )
                cancel()
            } else {
                advance()
            }
        }
        balloonWindowController.onLinkActivate = { [weak self] link, label in
            guard let self else { return }
            activatedLinkKind = link.kind
            activatedPluginOrigin = link.pluginOrigin
            if let origin = link.pluginOrigin, let onPluginSelection, !link.id.lowercased().hasPrefix("script:"),
               consumedPluginInteractions.insert(origin.interactionID).inserted
            {
                let revision = link.kind == .choice ? pluginInteractionRevision &+ 1 : pluginInteractionRevision
                Task { [weak self] in
                    guard let self, revision == pluginInteractionRevision else { return }
                    let reply = await onPluginSelection(origin, link, label)
                    guard revision == pluginInteractionRevision, let reply, let balloon = currentBalloon else { return }
                    play(reply, balloon: balloon)
                }
                return
            }
            switch link.kind {
            case .choice:
                if let onChoiceSelection {
                    onChoiceSelection(label, link.id, link.arguments)
                } else if !link.arguments.isEmpty {
                    onChoiceSelectEx?(label, link.id, link.arguments)
                }
            case .anchor:
                onAnchorSelectEx?(label, link.id, link.arguments)
                onAnchorSelect?(link.id)
            }
        }
        balloonWindowController.onLinkClick = { [weak self] id, arguments in
            guard let self else { return }
            let linkKind = activatedLinkKind
            let pluginOrigin = activatedPluginOrigin
            activatedLinkKind = nil
            activatedPluginOrigin = nil
            if id.lowercased().hasPrefix("script:") {
                let script = String(id.dropFirst("script:".count))
                let balloon = currentBalloon
                cancel(hidesBalloon: false)
                if let balloon {
                    play(SakuraScript(rawValue: script), balloon: balloon, context: .init(pluginOrigin: pluginOrigin))
                }
            } else {
                if linkKind != .anchor {
                    // A choice may intentionally return an empty SHIORI response
                    // (for example a menu item named "閉じる"). Hide the old
                    // dialogue before dispatching so an empty response still
                    // completes the choice. A non-empty response opens normally.
                    cancel(hidesBalloon: true)
                }
                if linkKind != .anchor, linkKind != .choice || onChoiceSelection == nil {
                    onChoice?(id, arguments)
                }
            }
        }
        balloonWindowController.onLinkEnter = { [weak self] link, label in
            guard let self else { return }
            switch link?.kind {
            case .choice:
                enteredLinkKind = .choice
                onChoiceEnter?(label, link?.id, link?.arguments ?? [])
            case .anchor:
                enteredLinkKind = .anchor
                onAnchorEnter?(label, link?.id, link?.arguments ?? [])
            case nil:
                switch enteredLinkKind {
                case .choice: onChoiceEnter?(nil, nil, [])
                case .anchor: onAnchorEnter?(nil, nil, [])
                case nil: break
                }
                enteredLinkKind = nil
            }
        }
        balloonWindowController.onLinkHover = { [weak self] link, label in
            guard let self else { return }
            switch link.kind {
            case .choice: onChoiceHover?(label, link.id, link.arguments)
            case .anchor: onAnchorHover?(label, link.id, link.arguments)
            }
        }
    }

    private let suspensionClock = SuspensionClock()

    /// Cancels current speech as before, but holds newly arriving scripts until restore.
    public func setSuspended(_ suspended: Bool) {
        if suspended {
            cancel()
        }
        suspensionClock.setSuspended(suspended)
        soundPlayer.setSuspended(suspended)
    }

    public func discardSoundPlayback() {
        soundPlayer.discard()
    }

    /// Refresh generated surface definitions without ending the invoking script
    /// or removing its scheduled events and retained dialogue.
    public func reloadShell(_ shell: ShellDefinition, defaultSurfaceIDs: [Int: Int]) throws {
        let presentation = surfaceWindowController.captureReloadPresentation()
        balloonWindowController.configure(shell: shell)
        try surfaceWindowController.show(shell: shell, defaultSurfaceIDs: defaultSurfaceIDs, restoring: presentation)
    }

    public func executeAsynchronousMove(options: [String]) async {
        guard case let .moveSurface(x, y, time, isAsync, options) = SakuraScriptParser.moveToken(
            options: options,
            isAsync: true
        ) else { return }
        await moveSurface(scope: 0, x: x, y: y, time: time, isAsync: isAsync, options: options)
    }

    private func moveSurface(scope: Int, x: Int?, y: Int?, time: Int, isAsync: Bool, options: [String]) async {
        await surfaceWindowController.moveSurface(
            scope: scope, x: x, y: y, time: time, isAsync: isAsync, options: options
        ) { [onAsynchronousMoveComplete, onEmbeddedNotification] id, arguments in
            if isAsync {
                onAsynchronousMoveComplete?(id, arguments)
            } else {
                await onEmbeddedNotification?(id, arguments)
            }
        }
    }

    public func play(
        _ script: SakuraScript,
        balloon: BalloonDefinition,
        characterDelayMilliseconds: Int? = nil,
        policy: SakuraScriptPlaybackPolicy = .trusted,
        sstpMessage: String? = nil,
        context: SakuraScriptPlaybackContext = .init(),
        onPresentationReady: (@MainActor () -> Void)? = nil
    ) {
        if preventsUserBreak, playbackTask != nil {
            // A trusted reply can leave the protected loop to handle its own pause menu.
            guard policy == .trusted, parser.parse(script).first == .noUserBreakMode(false) else { return }
            preventsUserBreak = false
        }
        queuedPlaybacks.removeAll()
        startPlayback(script, balloon: balloon, characterDelayMilliseconds: characterDelayMilliseconds,
                      policy: policy, sstpMessage: sstpMessage, context: context,
                      onPresentationReady: onPresentationReady)
    }

    private func startPlayback(
        _ script: SakuraScript,
        balloon: BalloonDefinition,
        characterDelayMilliseconds: Int? = nil,
        policy: SakuraScriptPlaybackPolicy = .trusted,
        sstpMessage: String? = nil,
        context: SakuraScriptPlaybackContext = .init(),
        onPresentationReady: (@MainActor () -> Void)? = nil
    ) {
        guard !(preventsUserBreak && playbackTask != nil) else { return }
        pluginInteractionRevision &+= 1
        if playbackTask != nil, currentSSTPMessage == nil, context.eventID != "OnBalloonBreak" {
            onBalloonBreak?(
                currentScriptRawValue,
                currentPlaybackScope,
                currentPlaybackCharacterPosition
            )
        }
        finishPlaybackWait()
        playbackTask?.cancel()
        pendingInterrupts.removeAll()
        dismissalTask?.cancel()
        surfaceRestoreTask?.cancel()
        fastForwardRequested = false
        advanceRequested = false
        isWaitingForClick = false
        isPlaybackComplete = false
        isTimeCritical = false
        statusActivities.removeAll()
        currentBalloon = balloon
        currentScriptRawValue = script.rawValue
        playbackBlocksPeriodicTalk = true
        currentPlaybackScope = 0
        currentPlaybackCharacterPosition = 0
        currentSSTPMessage = sstpMessage
        currentPlaybackContext = context
        if context.eventID == "OnVanishSelected" {
            didCancelVanishPlayback = false
        }
        balloonWindowController.setWaitingForClick(false)
        balloonWindowController.setSSTPMessage(sstpMessage)
        let effectiveCharacterDelay = characterDelayMilliseconds ?? self.characterDelayMilliseconds
        playbackTask = Task { [weak self] in
            var presentationReady = onPresentationReady
            @MainActor func revealPresentation() {
                let ready = presentationReady
                presentationReady = nil
                ready?()
            }
            // A shell change or a replacement script can stop startup before its first visible frame.
            defer { revealPresentation() }
            guard let self, await suspensionClock.waitUntilActive() else { return }
            let expanded = SakuraScript(rawValue: expandEnvironmentVariables(in: script.rawValue))
            let translation = context.flags.contains("notranslate") ? nil : await onTranslate?(expanded, context)
            let effectiveScript = translation?.rawValue == #"\e"# ? expanded : translation ?? expanded
            guard await suspensionClock.waitUntilActive(), !Task.isCancelled else { return }
            currentScriptRawValue = effectiveScript.rawValue
            let parseStartedAt = ProcessInfo.processInfo.systemUptime
            var tokens = playbackTokens(effectiveScript, policy: policy, pluginOrigin: context.pluginOrigin)
            playbackBlocksPeriodicTalk = tokens.contains { !Self.isDisplayUpdate($0.token) }
            if context.eventID == "OnMouseDoubleClick" {
                let elapsed = Int((ProcessInfo.processInfo.systemUptime - parseStartedAt) * 1000)
                AppLogStore.shared.debug("ダブルクリックの台詞解析 \(elapsed) ms", category: "SHIORI")
            }
            let continuesPreviousDialogue = tokens.first?.token == .clearAll
            if continuesPreviousDialogue {
                tokens.removeFirst()
            } else {
                consumedPluginInteractions.removeAll()
                balloonWindowController.hideAll()
                balloonWindowController.clearPositionedImages()
                balloonWindowController.clearBlockFrame()
            }
            configureCompletionTimeout(for: tokens.map(\.token))
            onTalkPlayback?(.before, effectiveScript, context)
            await run(
                tokens,
                balloon: balloon,
                characterDelayMilliseconds: effectiveCharacterDelay,
                continuesPreviousDialogue: continuesPreviousDialogue,
                revealPresentation: revealPresentation
            )
            guard !Task.isCancelled else { return }
            onTalkPlayback?(.after, effectiveScript, context)
            playbackDidFinish()
        }
    }

    public func playAndWait(
        _ script: SakuraScript,
        balloon: BalloonDefinition,
        characterDelayMilliseconds: Int? = nil,
        policy: SakuraScriptPlaybackPolicy = .trusted,
        sstpMessage: String? = nil,
        context: SakuraScriptPlaybackContext = .init(),
        onPresentationReady: (@MainActor () -> Void)? = nil
    ) async {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                play(
                    script,
                    balloon: balloon,
                    characterDelayMilliseconds: characterDelayMilliseconds,
                    policy: policy,
                    sstpMessage: sstpMessage,
                    context: context,
                    onPresentationReady: onPresentationReady
                )
                playbackContinuation = continuation
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancel()
            }
        }
    }

    public func play(_ reply: SakuraScriptPluginPlayback, balloon: BalloonDefinition) {
        if reply.flags.contains("nobreak") {
            enqueue(reply.script, balloon: balloon, context: reply.context)
        } else {
            play(reply.script, balloon: balloon, context: reply.context)
        }
    }

    public func enqueue(
        _ script: SakuraScript,
        balloon: BalloonDefinition,
        characterDelayMilliseconds: Int? = nil,
        policy: SakuraScriptPlaybackPolicy = .trusted,
        sstpMessage: String? = nil,
        context: SakuraScriptPlaybackContext = .init()
    ) {
        let request = QueuedPlayback(script: script, balloon: balloon,
                                     characterDelayMilliseconds: characterDelayMilliseconds,
                                     policy: policy, sstpMessage: sstpMessage, context: context)
        if playbackTask == nil {
            playQueued(request)
        } else {
            queuedPlaybacks.append(request)
        }
    }

    private func playQueued(_ request: QueuedPlayback) {
        startPlayback(request.script, balloon: request.balloon,
                      characterDelayMilliseconds: request.characterDelayMilliseconds,
                      policy: request.policy, sstpMessage: request.sstpMessage, context: request.context)
    }

    /// Keep only the newest pending periodic update while a display script finishes.
    public func enqueuePeriodic(_ script: SakuraScript, balloon: BalloonDefinition, eventID: String) {
        guard canTalk else { return }
        queuedPlaybacks.removeAll { $0.context.eventID == eventID }
        enqueue(script, balloon: balloon, context: .init(eventID: eventID))
    }

    private func finishPeriodicDisplay(eventID: String) {
        queuedPlaybacks.removeAll { $0.context.eventID == eventID }
        if currentPlaybackContext.eventID == eventID, playbackTask != nil {
            playbackGeneration &+= 1
            playbackTask?.cancel()
            playbackTask = nil
            isPlaybackComplete = false
            isTimeCritical = false
            statusActivities.removeAll()
            isWaitingForClick = false
            preventsUserBreak = false
            balloonWindowController.setWaitingForClick(false)
            finishPlaybackWait()
        }
        surfaceWindowController.stopTransientAnimations(owner: eventID)
        if playbackTask == nil, !queuedPlaybacks.isEmpty {
            playQueued(queuedPlaybacks.removeFirst())
        }
    }

    private static func isDisplayUpdate(_ token: SakuraScriptToken) -> Bool {
        switch token {
        case .scope, .surface, .namedSurface, .animation, .stopAnimation,
             .pauseAnimation, .resumeAnimation, .offsetAnimation, .getProperties,
             .embeddedEvent, .restartingEmbeddedEvent, .raisedEvent, .notifyEvent, .timerEvent, .quickSection,
             .repaintLock, .setZOrder, .resetZOrder, .end:
            true
        case let .text(text): text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        default: false
        }
    }

    public func interrupt(
        with script: SakuraScript,
        balloon: BalloonDefinition,
        characterDelayMilliseconds: Int? = nil,
        policy: SakuraScriptPlaybackPolicy = .trusted
    ) {
        guard playbackTask != nil else {
            play(
                script,
                balloon: balloon,
                characterDelayMilliseconds: characterDelayMilliseconds,
                policy: policy
            )
            return
        }
        var tokens = playbackTokens(script, policy: policy)
        if tokens.first?.token == .clearAll {
            tokens.removeFirst()
        }
        while tokens.last?.token == .end {
            tokens.removeLast()
        }
        guard !tokens.isEmpty else { return }
        pendingInterrupts.append(tokens)
    }

    public func configure(defaultBalloonSurfaceIDs: [Int: Int]) {
        self.defaultBalloonSurfaceIDs = defaultBalloonSurfaceIDs
    }

    public func configure(resourceBaseDirectory: URL) {
        self.resourceBaseDirectory = resourceBaseDirectory
        soundPlayer.resourceBaseDirectory = resourceBaseDirectory
    }

    public func configure(environmentVariables: [String: String]) {
        eventTimers.values.forEach { $0.cancel() }
        eventTimers.removeAll()
        self.environmentVariables = Dictionary(uniqueKeysWithValues: environmentVariables.map {
            ($0.key.lowercased(), $0.value)
        })
    }

    public func updateEnvironmentVariables(_ variables: [String: String]) {
        for (key, value) in variables {
            environmentVariables[key.lowercased()] = value
        }
    }

    public func configurePlayback(
        characterDelayMilliseconds: Int,
        postDialogueDismissalMilliseconds: Int
    ) {
        self.characterDelayMilliseconds = max(0, characterDelayMilliseconds)
        self.postDialogueDismissalMilliseconds = max(0, postDialogueDismissalMilliseconds)
    }

    public func cancel() {
        cancel(hidesBalloon: true)
    }

    private func cancel(hidesBalloon: Bool) {
        pluginInteractionRevision &+= 1
        playbackGeneration &+= 1
        queuedPlaybacks.removeAll()
        pendingInterrupts.removeAll()
        playbackTask?.cancel()
        dismissalTask?.cancel()
        surfaceRestoreTask?.cancel()
        speechSynthesizer?.stop()
        playbackTask = nil
        dismissalTask = nil
        surfaceRestoreTask = nil
        fastForwardRequested = false
        advanceRequested = false
        isWaitingForClick = false
        isPlaybackComplete = false
        isTimeCritical = false
        statusActivities.removeAll()
        preventsUserBreak = false
        balloonWindowController.setWaitingForClick(false)
        if hidesBalloon {
            balloonWindowController.hideAll()
        }
        finishPlaybackWait()
    }

    public func advance() {
        if isPlaybackComplete {
            onBalloonClose?(currentScriptRawValue)
            dismissCompletedDialogue()
            return
        }
        if isWaitingForClick {
            advanceRequested = true
        } else {
            fastForwardRequested = true
        }
    }

    public func useBalloonDuringPlayback(_ balloon: BalloonDefinition) {
        currentBalloon = balloon
    }

    private func run(
        _ tokens: [PlaybackToken],
        balloon initialBalloon: BalloonDefinition,
        characterDelayMilliseconds: Int,
        continuesPreviousDialogue: Bool,
        revealPresentation: @MainActor () -> Void
    ) async {
        var balloon = initialBalloon
        var renderingBatch: UUID?
        func finishRenderingBatch() {
            guard let batch = renderingBatch else { return }
            surfaceWindowController.endRenderingBatch(batch)
            renderingBatch = nil
        }
        defer { finishRenderingBatch() }
        defer {
            if !Task.isCancelled {
                revealPresentation()
            }
        }
        var scope = 0
        var speechHistoryRecorder: SpeechHistoryRecorder? = {
            guard let speechHistoryStore, let speechHistoryContext else { return nil }
            return SpeechHistoryRecorder(
                store: speechHistoryStore,
                context: speechHistoryContext,
                initialScope: scope,
                surfaceID: { [weak surfaceWindowController] scope in
                    surfaceWindowController?.surfaceID(for: scope)
                },
                thumbnailPNGData: { [weak surfaceWindowController] scope in
                    surfaceWindowController?.speechHistoryThumbnailPNGData(for: scope)
                }
            )
        }()
        let previousContent = continuesPreviousDialogue
            ? balloonWindowController.contentSnapshots(scopes: balloonWindowController.visibleScopes)
            : [:]
        var textByScope = previousContent.mapValues(\.text)
        var linksByScope = previousContent.mapValues(\.links)
        var anchorsByScope: [Int: ActiveAnchor] = [:]
        var choicesByScope: [Int: ActiveAnchor] = [:]
        var textStyleByScope: [Int: BalloonTextStyle] = [:]
        var styleRunsByScope = previousContent.mapValues(\.styles)
        var inlineImagesByScope = previousContent.mapValues(\.inlineImages)
        func displayStyle(_ style: Int, scope: Int) -> Int {
            let speaker: BalloonSpeaker = scope == 0 ? .sakura : (scope == 1 ? .kero : .character(scope: scope))
            return BalloonLoader().displayStyle(style, speaker: speaker, in: balloon)
        }
        var balloonStyleByScope = defaultBalloonSurfaceIDs
        for (scope, style) in defaultBalloonSurfaceIDs {
            balloonStyleByScope[scope] = displayStyle(style, scope: scope)
        }
        runtimeBalloonStyles = balloonStyleByScope
        var activatedScopes = continuesPreviousDialogue
            ? Set(balloonWindowController.visibleScopes)
            : Set<Int>()
        var talkingScopes = Set<Int>()
        var isQuickSection = false
        var synchronizedScopes: Set<Int>?
        var repaintLockedScopes: Set<Int> = []
        var manualRepaintScopes: Set<Int> = []
        var balloonRepaintLockedScopes: Set<Int> = []
        var manualBalloonRepaintScopes: Set<Int> = []
        var autoscrollByScope: [Int: Bool] = [:]
        var automaticLineWrappingByScope: [Int: Bool] = [:]
        var verticalAlignmentByScope: [Int: BalloonVerticalAlignment] = [:]
        var balloonMarkerScopes: Set<Int> = []
        var balloonNumberScopes: Set<Int> = []
        var currentCharacterDelayMilliseconds = characterDelayMilliseconds
        var preciseWaitStartedAt = ContinuousClock.now
        var isSerikoTalkEnabled = true
        var pendingSameLineRightTabByScope: [Int: Int] = [:]
        var voiceMode = SakuraScriptVoiceMode.defaultValue

        func appendStyleRun(scope: Int, location: Int, length: Int) {
            guard length > 0 else { return }
            let style = textStyleByScope[scope] ?? BalloonTextStyle()
            guard style != BalloonTextStyle() else { return }
            if let last = styleRunsByScope[scope]?.last,
               last.style == style,
               NSMaxRange(last.range) == location
            {
                var runs = styleRunsByScope[scope] ?? []
                runs[runs.count - 1] = BalloonTextStyleRun(
                    range: NSRange(location: last.range.location, length: last.range.length + length),
                    style: style
                )
                styleRunsByScope[scope] = runs
                return
            }
            let run = BalloonTextStyleRun(
                range: NSRange(location: location, length: length),
                style: style
            )
            styleRunsByScope[scope, default: []].append(run)
        }

        func deleteText(scope: Int, range: NSRange) {
            let source = textByScope[scope, default: ""] as NSString
            let deletion = NSIntersectionRange(range, NSRange(location: 0, length: source.length))
            guard deletion.length > 0 else { return }
            textByScope[scope] = source.replacingCharacters(in: deletion, with: "")
            linksByScope[scope] = linksByScope[scope, default: []].compactMap { link in
                guard NSIntersectionRange(link.range, deletion).length == 0 else { return nil }
                let location = link.range.location >= NSMaxRange(deletion)
                    ? link.range.location - deletion.length
                    : link.range.location
                return BalloonTextLink(
                    range: NSRange(location: location, length: link.range.length),
                    id: link.id,
                    arguments: link.arguments,
                    kind: link.kind,
                    fontColor: link.fontColor,
                    normalAppearance: link.normalAppearance,
                    hoveredAppearance: link.hoveredAppearance,
                    visitedAppearance: link.visitedAppearance,
                    pluginOrigin: link.pluginOrigin
                )
            }
            styleRunsByScope[scope] = styleRunsByScope[scope, default: []].flatMap { run in
                var pieces: [BalloonTextStyleRun] = []
                if run.range.location < deletion.location {
                    let length = min(NSMaxRange(run.range), deletion.location) - run.range.location
                    if length > 0 {
                        pieces.append(BalloonTextStyleRun(
                            range: NSRange(location: run.range.location, length: length),
                            style: run.style
                        ))
                    }
                }
                if NSMaxRange(run.range) > NSMaxRange(deletion) {
                    let start = max(run.range.location, NSMaxRange(deletion))
                    pieces.append(BalloonTextStyleRun(
                        range: NSRange(
                            location: start - deletion.length,
                            length: NSMaxRange(run.range) - start
                        ),
                        style: run.style
                    ))
                }
                return pieces
            }
            anchorsByScope[scope] = nil
            choicesByScope[scope] = nil
        }

        func deletionRange(scope: Int, unit: SakuraScriptClearUnit, count: Int, start: Int?) -> NSRange {
            let source = textByScope[scope, default: ""] as NSString
            let sourceLength = source.length
            guard count > 0, sourceLength > 0 else { return NSRange(location: 0, length: 0) }
            switch unit {
            case .character:
                let location = start.map { min(max(0, $0), sourceLength) }
                    ?? max(0, sourceLength - count)
                return NSRange(location: location, length: min(count, sourceLength - location))
            case .line:
                var starts = [0]
                for index in 0 ..< sourceLength where source.character(at: index) == 10 {
                    starts.append(index + 1)
                }
                let firstLine = min(max(0, start ?? max(0, starts.count - count)), starts.count - 1)
                let endLine = min(starts.count, firstLine + count)
                let location = starts[firstLine]
                let end = endLine < starts.count ? starts[endLine] : sourceLength
                return NSRange(location: location, length: end - location)
            }
        }

        func updateContent(
            scope: Int,
            autoscroll: Bool = true
        ) {
            balloonWindowController.updateContent(
                text: textByScope[scope, default: ""],
                links: linksByScope[scope, default: []],
                styles: styleRunsByScope[scope, default: []],
                inlineImages: inlineImagesByScope[scope, default: [:]],
                autoscroll: autoscroll,
                scope: scope
            )
        }

        func surfaceFrameForBalloon(scope: Int) -> NSRect? {
            surfaceWindowController.windowFrame(for: scope) ?? surfaceWindowController.windowFrame
        }

        func activate(scope: Int, style: Int) throws {
            guard let surfaceFrame = surfaceFrameForBalloon(scope: scope) else { return }
            let speaker: BalloonSpeaker = switch scope {
            case 0: .sakura
            case 1: .kero
            default: .character(scope: scope)
            }
            try balloonWindowController.show(
                balloon: balloon,
                text: textByScope[scope, default: ""],
                scope: scope,
                speaker: speaker,
                style: style,
                near: surfaceFrame,
                surfaceOffset: surfaceWindowController.balloonOffset(for: scope)
            )
            updateContent(scope: scope)
        }

        func activateIfNeeded(scope: Int) throws {
            let text = textByScope[scope, default: ""]
            guard text.contains(where: { !$0.isWhitespace }) else { return }
            guard (balloonStyleByScope[scope] ?? 0) >= 0 else { return }
            guard activatedScopes.insert(scope).inserted else { return }
            onDialogueContent?()
            try activate(scope: scope, style: balloonStyleByScope[scope] ?? 0)
            balloonWindowController.setVerticalAlignment(
                verticalAlignmentByScope[scope] ?? .top,
                scope: scope
            )
        }

        defer {
            speechHistoryRecorder?.finish()
            isWaitingForClick = false
            balloonWindowController.setWaitingForClick(false)
            for lockedScope in repaintLockedScopes.subtracting(manualRepaintScopes) {
                surfaceWindowController.setRepaintLocked(false, scope: lockedScope)
            }
            for lockedScope in balloonRepaintLockedScopes.subtracting(manualBalloonRepaintScopes) {
                balloonWindowController.setRepaintLocked(false, scope: lockedScope)
            }
            for wrappedScope in automaticLineWrappingByScope.keys {
                balloonWindowController.setAutomaticLineWrapping(true, scope: wrappedScope)
            }
            for markerScope in balloonMarkerScopes {
                balloonWindowController.setMarkerText("", scope: markerScope)
            }
            for numberScope in balloonNumberScopes {
                balloonWindowController.setNumber(file: "", current: "", maximum: "", scope: numberScope)
            }
        }

        do {
            var pendingTokens = tokens[...]
            while !pendingTokens.isEmpty || !pendingInterrupts.isEmpty {
                guard !Task.isCancelled else { return }
                if !pendingInterrupts.isEmpty {
                    var interrupt = pendingInterrupts.removeFirst()
                    interrupt.append(PlaybackToken(token: .scope(scope)))
                    pendingTokens.insert(contentsOf: interrupt, at: pendingTokens.startIndex)
                }
                let located = pendingTokens.removeFirst()
                if !Self.isDisplayUpdate(located.token) {
                    playbackBlocksPeriodicTalk = true
                }
                // Keep fast surface updates atomic across SHIORI callbacks, but
                // publish the frame before text, waits, dialogs or other work.
                switch located.token {
                case .scope, .surface, .namedSurface, .quickSection,
                     .embeddedEvent, .restartingEmbeddedEvent, .raisedEvent, .notifyEvent, .getProperties,
                     .animation, .stopAnimation, .pauseAnimation, .resumeAnimation,
                     .offsetAnimation, .repaintLock, .timerEvent, .setZOrder, .resetZOrder:
                    if renderingBatch == nil {
                        renderingBatch = surfaceWindowController.beginRenderingBatch()
                    }
                default:
                    finishRenderingBatch()
                }
                if let source = located.source, let location = located.location {
                    currentScriptRawValue = source
                    currentPlaybackCharacterPosition = location.range.lowerBound
                }
                var consumedPosition = located.location?.range.upperBound
                defer {
                    if !Task.isCancelled, let consumedPosition {
                        currentPlaybackCharacterPosition = consumedPosition
                    }
                }
                // Commands are consumed atomically; text advances one source character at a time.
                if case .text = located.token {} else if let location = located.location {
                    currentPlaybackCharacterPosition = location.range.upperBound
                }
                if currentPlaybackContext.flags.contains("strict") {
                    var missing: String?
                    switch located.token {
                    case let .animation(identifier, _): if !surfaceWindowController.hasAnimation(identifier, scope: scope) {
                            missing = "アニメーション: " + identifier
                        }
                    case let .surface(id) where id >= 0: if !surfaceWindowController.hasSurface(String(id), scope: scope) {
                            missing = "サーフェス: " + String(id)
                        }
                    case let .namedSurface(identifier): if !surfaceWindowController.hasSurface(identifier, scope: scope) {
                            missing = "サーフェス: " + identifier
                        }
                    default: break
                    }
                    if let missing {
                        AppLogStore.shared.warning("指定対象が存在しない " + missing, category: "SakuraScript", details: "位置: \(located.location?.range.lowerBound ?? 0)")
                    }
                }
                switch located.token {
                case let .text(text):
                    finishRenderingBatch()
                    if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        revealPresentation()
                    }
                    var characterTimeline = PlaybackTimeline(startedAt: suspensionClock.elapsed)
                    let targetScopes = synchronizedScopes?.sorted() ?? [scope]
                    for (characterIndex, character) in text.enumerated() {
                        guard !Task.isCancelled else { return }
                        for targetScope in targetScopes {
                            if !character.isWhitespace, talkingScopes.insert(targetScope).inserted {
                                surfaceWindowController.playIntervalAnimation("starttalk", scope: targetScope)
                            }
                            let start = textByScope[targetScope, default: ""].utf16.count
                            textByScope[targetScope, default: ""].append(character)
                            appendStyleRun(
                                scope: targetScope,
                                location: start,
                                length: character.utf16.count
                            )
                            try activateIfNeeded(scope: targetScope)
                            if !isQuickSection {
                                balloonWindowController.setAutomaticLineWrapping(
                                    automaticLineWrappingByScope[targetScope] ?? true,
                                    scope: targetScope
                                )
                                updateContent(scope: targetScope, autoscroll: autoscrollByScope[targetScope] ?? true)
                            }
                            if isSerikoTalkEnabled, !character.isWhitespace {
                                surfaceWindowController.playTalkAnimation(scope: targetScope)
                            }
                        }
                        speechHistoryRecorder?.append(character)
                        if let location = located.location {
                            currentPlaybackCharacterPosition = location.textCharacterEnds?[characterIndex]
                                ?? location.range.upperBound
                        }
                        if !fastForwardRequested, !isQuickSection {
                            if currentCharacterDelayMilliseconds > 0 {
                                let deadline = characterTimeline.advance(by: .milliseconds(currentCharacterDelayMilliseconds), now: suspensionClock.elapsed)
                                guard await suspensionClock.sleep(until: deadline) else { return }
                            }
                        }
                    }
                    if isQuickSection {
                        for targetScope in targetScopes {
                            balloonWindowController.setAutomaticLineWrapping(
                                automaticLineWrappingByScope[targetScope] ?? true,
                                scope: targetScope
                            )
                            updateContent(scope: targetScope, autoscroll: autoscrollByScope[targetScope] ?? true)
                        }
                    }
                    fastForwardRequested = false
                    if let speechSynthesizer,
                       let configuration = speechSynthesisConfiguration?(scope)
                    {
                        let spokenText: String? = switch voiceMode {
                        case .defaultValue: text
                        case .disabled: nil
                        case let .alternate(alternate): alternate
                        }
                        if let spokenText,
                           !spokenText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        {
                            onSpeechSynthesisActivity?(true)
                            defer { onSpeechSynthesisActivity?(false) }
                            do {
                                try await speechSynthesizer.speak(SpeechSynthesisRequest(
                                    text: spokenText,
                                    scope: scope,
                                    configuration: configuration
                                ))
                            } catch SpeechServiceError.synthesisCancelled {
                                guard !Task.isCancelled else { return }
                            } catch is CancellationError {
                                return
                            } catch {
                                onError?(error)
                            }
                        }
                    }
                case let .scope(newScope):
                    if newScope != scope, talkingScopes.remove(scope) != nil {
                        finishRenderingBatch()
                        await surfaceWindowController.playIntervalAnimationAndWait("endtalk", scope: scope)
                    }
                    speechHistoryRecorder?.setScope(newScope)
                    scope = newScope
                    currentPlaybackScope = newScope
                case let .surface(surfaceID):
                    let surfaceStartedAt = ProcessInfo.processInfo.systemUptime
                    try surfaceWindowController.changeSurface(scope: scope, to: surfaceID)
                    if currentPlaybackContext.eventID == "OnMouseDoubleClick" {
                        let elapsed = Int((ProcessInfo.processInfo.systemUptime - surfaceStartedAt) * 1000)
                        AppLogStore.shared.debug("ダブルクリックのサーフェス切替 \(elapsed) ms", category: "SHIORI")
                    }
                case let .namedSurface(identifier):
                    try surfaceWindowController.changeSurface(scope: scope, named: identifier)
                case let .animation(identifier, waitsForCompletion):
                    if waitsForCompletion {
                        finishRenderingBatch()
                        await surfaceWindowController.playAnimationAndWait(
                            identifier: identifier,
                            scope: scope
                        )
                    } else {
                        surfaceWindowController.playAnimation(identifier: identifier, scope: scope, owner: currentPlaybackContext.eventID)
                    }
                case let .stopAnimation(identifier):
                    surfaceWindowController.stopAnimation(identifier: identifier, scope: scope)
                case let .pauseAnimation(identifier):
                    surfaceWindowController.pauseAnimation(identifier: identifier, scope: scope)
                case let .resumeAnimation(identifier):
                    surfaceWindowController.resumeAnimation(identifier: identifier, scope: scope)
                case let .waitForAnimation(identifier):
                    finishRenderingBatch()
                    await surfaceWindowController.waitForAnimation(identifier: identifier, scope: scope)
                case let .offsetAnimation(identifier, x, y):
                    surfaceWindowController.setAnimationOffset(
                        identifier: identifier,
                        x: x,
                        y: y,
                        scope: scope
                    )
                case let .addAnimation(addition):
                    surfaceWindowController.addAnimation(addition, scope: scope)
                case let .repaintLock(locked, manual):
                    if !locked {
                        finishRenderingBatch()
                    }
                    surfaceWindowController.setRepaintLocked(locked, scope: scope)
                    if locked {
                        repaintLockedScopes.insert(scope)
                        if manual {
                            manualRepaintScopes.insert(scope)
                        }
                    } else {
                        repaintLockedScopes.remove(scope)
                        manualRepaintScopes.remove(scope)
                    }
                case let .balloonRepaintLock(locked, manual):
                    balloonWindowController.setRepaintLocked(locked, scope: scope)
                    if locked {
                        balloonRepaintLockedScopes.insert(scope)
                        if manual {
                            manualBalloonRepaintScopes.insert(scope)
                        }
                    } else {
                        balloonRepaintLockedScopes.remove(scope)
                        manualBalloonRepaintScopes.remove(scope)
                    }
                case let .balloonMoveLock(locked):
                    balloonWindowController.setMovementLocked(locked, scope: scope)
                case let .surfaceAlpha(percent, durationMilliseconds, waitsForCompletion):
                    finishRenderingBatch()
                    let alpha = percent.map { Double($0) / 100 }
                    if waitsForCompletion {
                        await surfaceWindowController.setAlpha(
                            alpha,
                            scope: scope,
                            durationMilliseconds: durationMilliseconds
                        )
                    } else {
                        Task { @MainActor [surfaceWindowController] in
                            await surfaceWindowController.setAlpha(
                                alpha,
                                scope: scope,
                                durationMilliseconds: durationMilliseconds
                            )
                        }
                    }
                case let .surfaceScaling(
                    horizontalPercent,
                    verticalPercent,
                    durationMilliseconds,
                    waitsForCompletion
                ):
                    let horizontal = Double(horizontalPercent) / 100
                    finishRenderingBatch()
                    let vertical = Double(verticalPercent) / 100
                    if waitsForCompletion {
                        await surfaceWindowController.setRuntimeScale(
                            horizontal: horizontal,
                            vertical: vertical,
                            scope: scope,
                            durationMilliseconds: durationMilliseconds
                        )
                    } else {
                        Task { @MainActor [surfaceWindowController] in
                            await surfaceWindowController.setRuntimeScale(
                                horizontal: horizontal,
                                vertical: vertical,
                                scope: scope,
                                durationMilliseconds: durationMilliseconds
                            )
                        }
                    }
                case let .osuwari(options):
                    surfaceWindowController.startOsuwari(options: options, scope: scope)
                case let .desktopAlignment(alignment):
                    let surfaceAlignment: SurfaceDesktopAlignment = switch alignment {
                    case .top: .top
                    case .bottom: .bottom
                    case .left: .left
                    case .right: .right
                    case .free: .free
                    case .defaultValue: .defaultValue
                    }
                    surfaceWindowController.setDesktopAlignment(surfaceAlignment, scope: scope)
                case let .balloonWait(wait):
                    switch wait {
                    case .defaultValue:
                        currentCharacterDelayMilliseconds = characterDelayMilliseconds
                    case let .multiplier(multiplier):
                        currentCharacterDelayMilliseconds = max(
                            0,
                            Int((Double(characterDelayMilliseconds) * multiplier).rounded())
                        )
                    case let .milliseconds(milliseconds):
                        currentCharacterDelayMilliseconds = milliseconds
                    }
                case let .balloonMarker(text):
                    balloonMarkerScopes.insert(scope)
                    balloonWindowController.setMarkerText(text, scope: scope)
                case let .balloonNumber(file, current, maximum):
                    balloonNumberScopes.insert(scope)
                    balloonWindowController.setNumber(
                        file: file,
                        current: current,
                        maximum: maximum,
                        scope: scope
                    )
                case let .trayBalloon(command):
                    onTrayBalloon?(command)
                case let .balloonOffset(x, y):
                    balloonWindowController.setOffset(
                        x: Int(x.value.rounded()),
                        y: Int(y.value.rounded()),
                        isRelativeX: x.isRelative,
                        isRelativeY: y.isRelative,
                        near: surfaceFrameForBalloon(scope: scope),
                        surfaceOffset: surfaceWindowController.balloonOffset(for: scope),
                        scope: scope
                    )
                case let .balloonAlignment(alignment):
                    let windowAlignment: BalloonWindowAlignment = switch alignment {
                    case .left: .left
                    case .center, .top: .center
                    case .right: .right
                    case .bottom: .bottom
                    case .none: .automatic
                    }
                    balloonWindowController.setAlignment(windowAlignment, scope: scope)
                case let .serikoTalk(enabled):
                    isSerikoTalkEnabled = enabled
                case let .autoscroll(enabled):
                    autoscrollByScope[scope] = enabled
                case .balloonTimeout:
                    break
                case let .bind(category, part, enabled, notifiesEvents):
                    let changes = surfaceWindowController.changeBind(
                        scope: scope,
                        category: category,
                        part: part,
                        enabled: enabled
                    )
                    if notifiesEvents {
                        if let response = await notifyDressupChanges(changes) {
                            pendingTokens.insert(contentsOf: playbackTokens(response), at: pendingTokens.startIndex)
                        }
                    }
                case let .balloonSurface(requestedStyle):
                    let style = displayStyle(requestedStyle, scope: scope)
                    balloonStyleByScope[scope] = style
                    runtimeBalloonStyles[scope] = style
                    if style < 0 {
                        balloonWindowController.hide(scope: scope)
                    } else if activatedScopes.contains(scope), !balloonWindowController.hasBlockFrame(style: style, scope: scope) {
                        try balloonWindowController.changeStyle(style, scope: scope)
                    }
                case let .lineBreak(scale):
                    for targetScope in synchronizedScopes?.sorted() ?? [scope] {
                        let start = textByScope[targetScope, default: ""].utf16.count
                        let source = textByScope[targetScope, default: ""] as NSString
                        let previousNewline = source.range(of: "\n", options: .backwards)
                        let lineStart = previousNewline.location == NSNotFound ? 0 : NSMaxRange(previousNewline)
                        textByScope[targetScope, default: ""].append("\n")
                        if let scale {
                            var breakStyle = BalloonTextStyle()
                            breakStyle.alignment = textStyleByScope[targetScope]?.alignment
                            // A reduced minimum/maximum line height clips the glyphs
                            // on the preceding line. Keep a normal line box for
                            // \n[half]; compact spacing can be approximated later
                            // without shrinking the text line itself.
                            if scale >= 1 {
                                breakStyle.lineHeight = Double(balloon.fontHeight) * scale
                            }
                            styleRunsByScope[targetScope, default: []].append(BalloonTextStyleRun(
                                range: NSRange(location: lineStart, length: start - lineStart + 1),
                                style: breakStyle
                            ))
                        }
                        try activateIfNeeded(scope: targetScope)
                        balloonWindowController.setAutomaticLineWrapping(
                            automaticLineWrappingByScope[targetScope] ?? true,
                            scope: targetScope
                        )
                        updateContent(scope: targetScope)
                        textStyleByScope[targetScope, default: BalloonTextStyle()].alignment = nil
                        textStyleByScope[targetScope, default: BalloonTextStyle()].paragraphIndent = nil
                        textStyleByScope[targetScope, default: BalloonTextStyle()].paragraphSpacingBefore = nil
                    }
                    speechHistoryRecorder?.appendLineBreak()
                case let .cursorMove(x, y):
                    let targets = synchronizedScopes?.sorted() ?? [scope]
                    for targetScope in targets {
                        let currentPosition = balloonWindowController.textCursorPosition(scope: targetScope)
                        let style = textStyleByScope[targetScope, default: BalloonTextStyle()]
                        let font = balloonWindowController.cursorFont(
                            for: style, balloon: balloon, style: balloonStyleByScope[targetScope] ?? 0, scope: targetScope
                        )
                        let em = Double(font.pointSize)
                        let lineHeight = Double(font.ascender - font.descender + font.leading)
                        func coordinateValue(
                            _ coordinate: SakuraScriptBalloonCoordinate,
                            percentExtent: Double
                        ) -> Double {
                            switch coordinate.unit {
                            case .pixel: coordinate.value
                            case .em: coordinate.value * em
                            case .lineHeight: coordinate.value * lineHeight
                            case .percent: coordinate.value * percentExtent / 100
                            }
                        }
                        let contentSize = balloonWindowController.textContentSize(scope: targetScope)
                        let targetX = x.map {
                            coordinateValue($0, percentExtent: contentSize.width)
                                + ($0.isRelative ? currentPosition.x : 0)
                        } ?? currentPosition.x
                        let targetY = y.map {
                            coordinateValue($0, percentExtent: contentSize.height)
                                + ($0.isRelative ? currentPosition.y : 0)
                        } ?? currentPosition.y
                        let text = textByScope[targetScope, default: ""]
                        if x != nil, y == nil, targetX > currentPosition.x, !text.isEmpty, !text.hasSuffix("\n") {
                            textByScope[targetScope, default: ""].append("\t")
                            var tabStyle = style
                            tabStyle.leftTabStop = targetX
                            styleRunsByScope[targetScope, default: []].append(BalloonTextStyleRun(
                                range: NSRange(location: text.utf16.count, length: 1),
                                style: tabStyle
                            ))
                            try activateIfNeeded(scope: targetScope)
                            updateContent(scope: targetScope)
                            continue
                        }
                        let movesBackwardOnSameLine = x?.isRelative == false
                            && y?.isRelative == false
                            && abs(targetY - currentPosition.y) < 1
                            && targetX < currentPosition.x
                            && !text.hasSuffix("\n")
                        if movesBackwardOnSameLine {
                            let paragraphStart: Int = {
                                let source = text as NSString
                                let newline = source.range(of: "\n", options: .backwards)
                                return newline.location == NSNotFound ? 0 : NSMaxRange(newline)
                            }()
                            let start = text.utf16.count
                            textByScope[targetScope, default: ""].append("\t")
                            pendingSameLineRightTabByScope[targetScope] = paragraphStart
                            appendStyleRun(scope: targetScope, location: start, length: 1)
                            try activateIfNeeded(scope: targetScope)
                            updateContent(scope: targetScope)
                            continue
                        }
                        if !text.isEmpty, !text.hasSuffix("\n") {
                            let start = text.utf16.count
                            textByScope[targetScope, default: ""].append("\n")
                            var breakStyle = BalloonTextStyle()
                            breakStyle.alignment = textStyleByScope[targetScope]?.alignment
                            styleRunsByScope[targetScope, default: []].append(BalloonTextStyleRun(
                                range: NSRange(location: start, length: 1),
                                style: breakStyle
                            ))
                            try activateIfNeeded(scope: targetScope)
                            updateContent(scope: targetScope)
                        }
                        let nextLinePosition = balloonWindowController.textCursorPosition(scope: targetScope)
                        textStyleByScope[targetScope, default: BalloonTextStyle()].alignment = nil
                        textStyleByScope[targetScope, default: BalloonTextStyle()].paragraphIndent = targetX
                        textStyleByScope[targetScope, default: BalloonTextStyle()].paragraphSpacingBefore =
                            targetY - nextLinePosition.y
                    }
                case let .onlineMode(enabled):
                    balloonWindowController.setOnlineMode(enabled, scope: scope)
                    if enabled, !activatedScopes.contains(scope) {
                        try activate(scope: scope, style: balloonStyleByScope[scope] ?? 0)
                        activatedScopes.insert(scope)
                    }
                case let .noUserBreakMode(enabled):
                    preventsUserBreak = enabled
                case let .interactionMode(mode, enabled):
                    if enabled {
                        interactionMode = mode
                    } else if interactionMode == mode {
                        interactionMode = nil
                    }
                case let .collisionMode(enabled, showsNames):
                    surfaceWindowController.setCollisionMode(enabled, showsNames: showsNames)
                case let .syncObjectSet(name):
                    Self.signaledSyncObjects.insert(name)
                case let .syncObjectReset(name):
                    Self.signaledSyncObjects.remove(name)
                case let .syncObjectWait(name, timeoutMilliseconds):
                    finishRenderingBatch()
                    let startedAt = ContinuousClock.now
                    while !Self.signaledSyncObjects.contains(name) {
                        if let timeoutMilliseconds,
                           startedAt.duration(to: .now) >= .milliseconds(timeoutMilliseconds)
                        {
                            break
                        }
                        try await sleep(milliseconds: 10)
                    }
                case .automaticLineBreak:
                    let enabled = !(automaticLineWrappingByScope[scope] ?? true)
                    automaticLineWrappingByScope[scope] = enabled
                    balloonWindowController.setAutomaticLineWrapping(enabled, scope: scope)
                case let .partialClear(unit, count, start):
                    deleteText(
                        scope: scope,
                        range: deletionRange(scope: scope, unit: unit, count: count, start: start)
                    )
                    updateContent(
                        scope: scope,
                        autoscroll: autoscrollByScope[scope] ?? true
                    )
                case let .wait(milliseconds):
                    finishRenderingBatch()
                    revealPresentation()
                    if fastForwardRequested {
                        fastForwardRequested = false
                    } else {
                        try await sleep(milliseconds: milliseconds)
                    }
                case let .waitUntil(milliseconds):
                    finishRenderingBatch()
                    revealPresentation()
                    if let milliseconds {
                        let deadline = preciseWaitStartedAt + .milliseconds(milliseconds)
                        if deadline > .now {
                            try await Task.sleep(until: deadline, clock: .continuous)
                        } else if milliseconds > 0 {
                            // Let AppKit publish the frame and deliver pending input when playback is behind.
                            try await Task.sleep(for: .milliseconds(1))
                        }
                    } else {
                        preciseWaitStartedAt = ContinuousClock.now
                    }
                case let .waitForClick(clearOnResume):
                    finishRenderingBatch()
                    revealPresentation()
                    fastForwardRequested = false
                    advanceRequested = false
                    isWaitingForClick = true
                    balloonWindowController.setWaitingForClick(true, scope: scope)
                    while !advanceRequested {
                        try await sleep(milliseconds: 50)
                    }
                    advanceRequested = false
                    isWaitingForClick = false
                    balloonWindowController.setWaitingForClick(false, scope: scope)
                    scope = 0
                    preciseWaitStartedAt = ContinuousClock.now
                    if clearOnResume {
                        balloonWindowController.hideAll()
                        activatedScopes.removeAll()
                        textByScope.removeAll()
                        linksByScope.removeAll()
                        anchorsByScope.removeAll()
                        choicesByScope.removeAll()
                        textStyleByScope.removeAll()
                        styleRunsByScope.removeAll()
                    }
                case .timeCritical:
                    isTimeCritical = true
                case let .choice(label, id, arguments):
                    let style = textStyleByScope[scope, default: BalloonTextStyle()]
                    let start = textByScope[scope, default: ""].utf16.count
                    textByScope[scope, default: ""].append(label)
                    appendStyleRun(scope: scope, location: start, length: label.utf16.count)
                    linksByScope[scope, default: []].append(
                        BalloonTextLink(
                            range: NSRange(location: start, length: label.utf16.count),
                            id: id,
                            arguments: arguments,
                            fontColor: nil,
                            normalAppearance: style.cursorNotSelectedAppearance,
                            hoveredAppearance: style.cursorAppearance,
                            pluginOrigin: located.pluginOrigin
                        )
                    )
                    try activateIfNeeded(scope: scope)
                    updateContent(scope: scope, autoscroll: false)
                    speechHistoryRecorder?.append(label)
                case let .choiceStart(id, arguments):
                    let style = textStyleByScope[scope, default: BalloonTextStyle()]
                    choicesByScope[scope] = ActiveAnchor(
                        id: id,
                        arguments: arguments,
                        start: textByScope[scope, default: ""].utf16.count,
                        fontColor: nil,
                        normalAppearance: style.cursorNotSelectedAppearance,
                        hoveredAppearance: style.cursorAppearance,
                        visitedAppearance: nil,
                        pluginOrigin: located.pluginOrigin
                    )
                case .choiceEnd:
                    guard let choice = choicesByScope.removeValue(forKey: scope) else { continue }
                    let end = textByScope[scope, default: ""].utf16.count
                    guard end > choice.start else { continue }
                    linksByScope[scope, default: []].append(
                        BalloonTextLink(
                            range: NSRange(location: choice.start, length: end - choice.start),
                            id: choice.id,
                            arguments: choice.arguments,
                            fontColor: choice.fontColor,
                            normalAppearance: choice.normalAppearance,
                            hoveredAppearance: choice.hoveredAppearance,
                            visitedAppearance: choice.visitedAppearance,
                            pluginOrigin: choice.pluginOrigin
                        )
                    )
                    updateContent(scope: scope, autoscroll: false)
                case .choiceTimeout:
                    continue
                case let .anchorStart(id, arguments):
                    let style = textStyleByScope[scope, default: BalloonTextStyle()]
                    anchorsByScope[scope] = ActiveAnchor(
                        id: id,
                        arguments: arguments,
                        start: textByScope[scope, default: ""].utf16.count,
                        fontColor: style.anchorFontColor,
                        normalAppearance: style.anchorNotSelectedAppearance,
                        hoveredAppearance: style.anchorAppearance,
                        visitedAppearance: style.anchorVisitedAppearance,
                        pluginOrigin: located.pluginOrigin
                    )
                case .anchorEnd:
                    guard let anchor = anchorsByScope.removeValue(forKey: scope) else { continue }
                    let end = textByScope[scope, default: ""].utf16.count
                    guard end > anchor.start else { continue }
                    linksByScope[scope, default: []].append(
                        BalloonTextLink(
                            range: NSRange(location: anchor.start, length: end - anchor.start),
                            id: anchor.id,
                            arguments: anchor.arguments,
                            kind: .anchor,
                            fontColor: anchor.fontColor,
                            normalAppearance: anchor.normalAppearance,
                            hoveredAppearance: anchor.hoveredAppearance,
                            visitedAppearance: anchor.visitedAppearance,
                            pluginOrigin: anchor.pluginOrigin
                        )
                    )
                    updateContent(scope: scope)
                case .marker:
                    textByScope[scope, default: ""].append("\u{FFFC}")
                    try activateIfNeeded(scope: scope)
                    updateContent(scope: scope)
                case let .environmentVariable(name):
                    pendingTokens.insert(located.expandedText(environmentValue(for: name)), at: pendingTokens.startIndex)
                case let .property(property):
                    var value = runtimePropertyValue(for: property)
                    if value == nil {
                        value = await onPropertyValue?(property)
                    }
                    pendingTokens.insert(located.expandedText(value ?? ""), at: pendingTokens.startIndex)
                case let .getProperties(eventID, properties):
                    if let origin = located.pluginOrigin {
                        var values: [String] = []
                        for property in properties {
                            if let value = runtimePropertyValue(for: property) {
                                values.append(value)
                            } else {
                                await values.append(onPropertyValue?(property) ?? "")
                            }
                        }
                        if let reply = await onPluginEvent?(origin.id, eventID, values, true) {
                            if reply.flags.contains("nobreak") {
                                enqueue(reply.script, balloon: balloon, context: reply.context)
                            } else {
                                pendingTokens.insert(contentsOf: playbackTokens(reply.script, pluginOrigin: reply.origin), at: pendingTokens.startIndex)
                            }
                        }
                    } else if let response = await onGetProperties?(eventID, properties) {
                        pendingTokens.insert(contentsOf: playbackTokens(response), at: pendingTokens.startIndex)
                    }
                case let .setProperty(property, value):
                    if (try? setRuntimeProperty(value, for: property)) != true {
                        await onSetProperty?(property, value)
                    }
                case let .font(name, arguments):
                    if name == "valign" {
                        let alignment: BalloonVerticalAlignment = switch arguments.first?.lowercased() {
                        case "center": .center
                        case "bottom": .bottom
                        default: .top
                        }
                        verticalAlignmentByScope[scope] = alignment
                        balloonWindowController.setVerticalAlignment(alignment, scope: scope)
                    }
                    applyFontCommand(
                        name: name,
                        arguments: arguments,
                        style: &textStyleByScope[scope, default: BalloonTextStyle()],
                        defaultHeight: Double(balloon.fontHeight),
                        fontDirectories: [resourceBaseDirectory, balloon.directory].compactMap(\.self),
                        balloon: balloon
                    )
                    if name == "align",
                       let alignment = textStyleByScope[scope]?.alignment
                    {
                        let text = textByScope[scope, default: ""] as NSString
                        let newline = text.range(of: "\n", options: .backwards)
                        let lineStart = newline.location == NSNotFound ? 0 : NSMaxRange(newline)
                        let length = text.length - lineStart
                        if length > 0 {
                            var alignmentStyle = BalloonTextStyle()
                            if alignment == .right,
                               let tabLineStart = pendingSameLineRightTabByScope.removeValue(forKey: scope),
                               tabLineStart == lineStart
                            {
                                alignmentStyle.rightTabStop = Double(
                                    balloonWindowController.textContentSize(scope: scope).width
                                )
                                textStyleByScope[scope, default: BalloonTextStyle()].alignment = nil
                            } else {
                                alignmentStyle.alignment = alignment
                            }
                            styleRunsByScope[scope, default: []].append(BalloonTextStyleRun(
                                range: NSRange(location: lineStart, length: length),
                                style: alignmentStyle
                            ))
                            updateContent(scope: scope)
                        }
                    }
                case let .quickSection(enabled):
                    isQuickSection = enabled ?? !isQuickSection
                case let .voiceMode(mode):
                    speechHistoryRecorder?.setMode(mode)
                    voiceMode = mode
                case let .synchronizeScopes(scopes):
                    if let scopes {
                        synchronizedScopes = Set(scopes)
                    } else {
                        synchronizedScopes = synchronizedScopes == nil ? [0, 1] : nil
                    }
                case let .open(target):
                    onOpen?(target)
                case let .sound(command):
                    if command == .wait {
                        finishRenderingBatch()
                    }
                    try await soundPlayer.execute(command, resourceDirectory: located.pluginOrigin?.resourceDirectory)
                case let .embeddedEvent(id, arguments):
                    if let embeddedScript = await onEmbeddedEvent?(id, arguments) {
                        pendingTokens.insert(contentsOf: playbackTokens(embeddedScript), at: pendingTokens.startIndex)
                    }
                case let .restartingEmbeddedEvent(id, arguments):
                    if let reply = await onEmbeddedEvent?(id, arguments), !reply.rawValue.isEmpty {
                        guard !Task.isCancelled else { return }
                        pendingTokens = playbackTokens(reply)[...]
                    }
                case let .raisedEvent(id, arguments):
                    if let raisedScript = await onEmbeddedEvent?(id, arguments) {
                        pendingTokens = playbackTokens(raisedScript)[...]
                    } else {
                        return
                    }
                case let .notifyEvent(id, arguments):
                    await onEmbeddedNotification?(id, arguments)
                case let .gamepad(command):
                    keyboardGamepad.execute(command)
                case let .otherEvent(target, id, arguments, reflectsResponse):
                    await onOtherEvent?(target, id, arguments, reflectsResponse)
                case let .pluginEvent(target, id, arguments, reflectsResponse):
                    if let response = await onPluginEvent?(target, id, arguments, reflectsResponse),
                       reflectsResponse
                    {
                        if response.flags.contains("nobreak") {
                            enqueue(response.script, balloon: balloon, context: response.context)
                        } else {
                            pendingTokens = playbackTokens(response.script, pluginOrigin: response.origin)[...]
                        }
                    }
                case let .timerEvent(milliseconds, repeats, reflectsResponse, id, arguments):
                    scheduleEventTimer(
                        milliseconds: milliseconds,
                        repeats: repeats,
                        reflectsResponse: reflectsResponse,
                        id: id,
                        arguments: arguments,
                        balloon: balloon
                    )
                case let .pluginTimerEvent(target, milliseconds, repeats, reflectsResponse, id, arguments):
                    schedulePluginEventTimer(
                        target: target,
                        milliseconds: milliseconds,
                        repeats: repeats,
                        reflectsResponse: reflectsResponse,
                        id: id,
                        arguments: arguments,
                        balloon: balloon
                    )
                case let .stayOnTop(stayOnTop):
                    surfaceWindowController.setStayOnTop(stayOnTop)
                    balloonWindowController.setStayOnTop(stayOnTop)
                case let .moveSurface(x, y, time, isAsync, options):
                    if time > 0 {
                        finishRenderingBatch()
                    }
                    await moveSurface(scope: scope, x: x, y: y, time: time, isAsync: isAsync, options: options)
                case let .setPosition(x, y, targetScope):
                    await surfaceWindowController.setFixedPosition(
                        x: x,
                        y: y,
                        scope: targetScope
                    )
                case .resetPosition:
                    surfaceWindowController.resetFixedPositions()
                case .separateCharacters:
                    finishRenderingBatch()
                    await surfaceWindowController.separateCharacters(scope: scope)
                case .approachCharacters:
                    finishRenderingBatch()
                    await surfaceWindowController.approachCharacters(scope: scope)
                case let .setZOrder(order):
                    surfaceWindowController.setZOrder(order)
                case .resetZOrder:
                    surfaceWindowController.resetZOrder()
                case let .setStickyWindows(scopes):
                    surfaceWindowController.setStickyWindows(scopes: scopes)
                case .resetStickyWindows:
                    surfaceWindowController.resetStickyWindows()
                case let .inlineImage(path, isOpaque, options):
                    if let image = resolveInlineImage(path: path, isOpaque: isOpaque, options: options, pluginDirectory: located.pluginOrigin?.resourceDirectory) {
                        let targetScope = scope
                        let currentLength = (textByScope[targetScope, default: ""] as NSString).length
                        textByScope[targetScope, default: ""].append("\u{FFFC}")
                        var currentImages = inlineImagesByScope[targetScope, default: [:]]
                        currentImages[NSRange(location: currentLength, length: 1)] = image
                        inlineImagesByScope[targetScope] = currentImages

                        try activateIfNeeded(scope: targetScope)
                        updateContent(
                            scope: targetScope,
                            autoscroll: autoscrollByScope[targetScope] ?? true
                        )
                    }
                case let .positionedImage(path, x, y, isOpaque, options):
                    if let image = resolveInlineImage(path: path, isOpaque: isOpaque, options: options, pluginDirectory: located.pluginOrigin?.resourceDirectory) {
                        try activateIfNeeded(scope: scope)
                        let foreground = options.contains {
                            $0.caseInsensitiveCompare("--option=foreground") == .orderedSame
                        }
                        balloonWindowController.addPositionedImage(
                            image,
                            x: x,
                            y: y,
                            foreground: foreground,
                            scope: scope
                        )
                    }
                case let .otherGhostTalk(target, script):
                    onOtherGhostTalk?(target, script)
                case let .otherSurfaceChange(target, scope, surfaceID):
                    onOtherSurfaceChange?(target, scope, surfaceID)
                case let .otherGhostTalkMode(mode):
                    onOtherGhostTalkModeChange?(mode)
                case let .otherSurfaceChangeNotifications(enabled):
                    onOtherSurfaceChangeNotificationsChange?(enabled)
                case let .selectRectangle(enabled):
                    if let response = await onSelectRectangle?(scope, enabled) {
                        pendingTokens.insert(contentsOf: playbackTokens(response), at: pendingTokens.startIndex)
                    }
                case let .otherTimerEvent(target, milliseconds, repeats, reflectsResponse, id, arguments):
                    scheduleOtherEventTimer(
                        target: target,
                        milliseconds: milliseconds,
                        repeats: repeats,
                        reflectsResponse: reflectsResponse,
                        id: id,
                        arguments: arguments
                    )
                case let .cancelHTTP(url):
                    onCancelHTTP?(url)
                case let .closeTextAreaBox(id):
                    onCloseTextAreaBox?(id)
                case let .closeInputBox(id):
                    onCloseInputBox?(id)
                case let .closeSystemDialog(id):
                    onCloseSystemDialog?(id)
                case let .communicateBox(initialValue):
                    finishRenderingBatch()
                    let activity = UUID()
                    statusActivities[activity] = "communicate"
                    defer { statusActivities[activity] = nil }
                    if let response = await onCommunicateBox?(initialValue) {
                        pendingTokens.insert(contentsOf: playbackTokens(response), at: pendingTokens.startIndex)
                    }
                case let .teachBox(initialValue):
                    finishRenderingBatch()
                    let activity = UUID()
                    statusActivities[activity] = "teach"
                    defer { statusActivities[activity] = nil }
                    if let response = await onTeachBox?(initialValue) {
                        pendingTokens.insert(contentsOf: playbackTokens(response), at: pendingTokens.startIndex)
                    }
                case let .archive(command):
                    if let response = await onArchive?(command) {
                        pendingTokens.insert(contentsOf: playbackTokens(response), at: pendingTokens.startIndex)
                    }
                case let .contentAction(action):
                    onContentAction?(action)
                    if case .changeBalloon = action, let currentBalloon, balloon.directory != currentBalloon.directory {
                        balloon = currentBalloon
                        for activeScope in activatedScopes {
                            try activate(scope: activeScope, style: balloonStyleByScope[activeScope] ?? 0)
                        }
                    }
                case let .componentLifecycle(component, loads):
                    await onComponentLifecycle?(component, loads)
                case let .shioriDebugMode(enabled):
                    onShioriDebugMode?(enabled)
                case .resetWindowPositions:
                    surfaceWindowController.resetWindowPositions()
                    balloonWindowController.resetWindowPositions()
                case .resetBalloonPositions:
                    balloonWindowController.resetWindowPositions()
                case let .inputBox(command):
                    finishRenderingBatch()
                    let activity = UUID()
                    statusActivities[activity] = "input"
                    defer { statusActivities[activity] = nil }
                    if let origin = located.pluginOrigin {
                        if let reply = await onPluginInputBox?(origin, command, scope) {
                            if reply.flags.contains("nobreak") {
                                enqueue(reply.script, balloon: balloon, context: reply.context)
                            } else {
                                pendingTokens.insert(contentsOf: playbackTokens(reply.script, pluginOrigin: reply.origin), at: pendingTokens.startIndex)
                            }
                        }
                    } else {
                        let response = if command.kind == .textArea {
                            await onTextAreaBox?(command, scope)
                        } else {
                            await onInputBox?(command)
                        }
                        if let response {
                            pendingTokens.insert(contentsOf: playbackTokens(response), at: pendingTokens.startIndex)
                        }
                    }
                case let .systemDialog(command):
                    finishRenderingBatch()
                    let activity = UUID()
                    statusActivities[activity] = "dialog"
                    defer { statusActivities[activity] = nil }
                    if let response = await onSystemDialog?(command) {
                        pendingTokens.insert(contentsOf: playbackTokens(response), at: pendingTokens.startIndex)
                    }
                case let .http(request):
                    let activity = UUID()
                    statusActivities[activity] = "online"
                    defer { statusActivities[activity] = nil }
                    if let response = await onHTTP?(request) {
                        pendingTokens.insert(contentsOf: playbackTokens(response), at: pendingTokens.startIndex)
                    }
                case let .schedule(command):
                    if let response = await onSchedule?(command) {
                        pendingTokens.insert(contentsOf: playbackTokens(response), at: pendingTokens.startIndex)
                    }
                case let .fileWatch(command):
                    if let response = await onFileWatch?(command) {
                        pendingTokens.insert(contentsOf: playbackTokens(response), at: pendingTokens.startIndex)
                    }
                case let .networkDiagnostic(command):
                    if let response = await onNetworkDiagnostic?(command) {
                        pendingTokens.insert(contentsOf: playbackTokens(response), at: pendingTokens.startIndex)
                    }
                case .emptyRecycleBin:
                    if let response = await onEmptyRecycleBin?() {
                        pendingTokens.insert(contentsOf: playbackTokens(response), at: pendingTokens.startIndex)
                    }
                case let .checkMail(account):
                    if let response = await onCheckMail?(account) {
                        pendingTokens.insert(contentsOf: playbackTokens(response), at: pendingTokens.startIndex)
                    }
                case let .webSocket(command):
                    await onWebSocket?(command)
                case let .weatherGet(eventID):
                    let activity = UUID()
                    statusActivities[activity] = "online"
                    defer { statusActivities[activity] = nil }
                    if let response = await onWeatherGet?(eventID) {
                        pendingTokens.insert(contentsOf: playbackTokens(response), at: pendingTokens.startIndex)
                    }
                case .sntpStart:
                    let activity = UUID()
                    statusActivities[activity] = "online"
                    defer { statusActivities[activity] = nil }
                    if let response = await onSNTPStart?() {
                        pendingTokens.insert(contentsOf: playbackTokens(response), at: pendingTokens.startIndex)
                    }
                case .sntpCorrect:
                    let activity = UUID()
                    statusActivities[activity] = "online"
                    defer { statusActivities[activity] = nil }
                    if let response = await onSNTPCorrect?() {
                        pendingTokens.insert(contentsOf: playbackTokens(response), at: pendingTokens.startIndex)
                    }
                case .clear:
                    textByScope[scope] = ""
                    linksByScope[scope] = []
                    anchorsByScope[scope] = nil
                    choicesByScope[scope] = nil
                    styleRunsByScope[scope] = []
                    inlineImagesByScope[scope] = [:]
                    let style = balloonStyleByScope[scope] ?? 0
                    if isQuickSection, synchronizedScopes == nil, style >= 0,
                       !balloonWindowController.isRepaintLocked(scope: scope),
                       let frame = BalloonBlockFrame.read(pendingTokens.lazy.map(\.token))
                    {
                        if !activatedScopes.contains(scope) || !balloonWindowController.visibleScopes.contains(scope) {
                            try activate(scope: scope, style: style)
                            activatedScopes.insert(scope)
                            onDialogueContent?()
                        }
                        if let canvas = balloonWindowController.blockFrameCanvas(scope: scope),
                           let image = frame.makeImage(fitting: canvas)
                        {
                            let end = pendingTokens.index(pendingTokens.startIndex, offsetBy: frame.tokenCount - 1)
                            consumedPosition = pendingTokens[end].location?.range.upperBound ?? consumedPosition
                            pendingTokens = pendingTokens.dropFirst(frame.tokenCount)
                            isQuickSection = false
                            textStyleByScope[scope, default: BalloonTextStyle()].color = frame.lastColor
                            balloonWindowController.showBlockFrame(image, scope: scope)
                            revealPresentation()
                            continue
                        }
                    }
                    balloonWindowController.clearBlockFrame(scope: scope)
                    balloonWindowController.clearPositionedImages(scope: scope)
                    updateContent(scope: scope)
                case .clearAll:
                    balloonWindowController.clearBlockFrame()
                    balloonWindowController.clearPositionedImages()
                    for activeScope in activatedScopes {
                        textByScope[activeScope] = ""
                        linksByScope[activeScope] = []
                        styleRunsByScope[activeScope] = []
                        inlineImagesByScope[activeScope] = [:]
                        updateContent(scope: activeScope)
                    }
                    textByScope.removeAll()
                    linksByScope.removeAll()
                    anchorsByScope.removeAll()
                    choicesByScope.removeAll()
                    styleRunsByScope.removeAll()
                    inlineImagesByScope.removeAll()
                case .end:
                    finishRenderingBatch()
                    for talkingScope in talkingScopes.sorted() {
                        await surfaceWindowController.playIntervalAnimationAndWait("endtalk", scope: talkingScope)
                    }
                    for visibleScope in surfaceWindowController.visibleScopes {
                        await surfaceWindowController.playIntervalAnimationAndWait("yen-e", scope: visibleScope)
                    }
                    return
                case .unknown:
                    continue
                }
            }
            finishRenderingBatch()
            for talkingScope in talkingScopes.sorted() {
                await surfaceWindowController.playIntervalAnimationAndWait("endtalk", scope: talkingScope)
            }
        } catch is CancellationError {
            return
        } catch {
            if currentPlaybackContext.flags.contains("strict") {
                AppLogStore.shared.warning(error.localizedDescription, category: "SakuraScript", details: "位置: \(currentPlaybackCharacterPosition)")
            }
            onError?(error)
        }
    }

    public func notifyDressupChanges(_ changes: [DressupChange], source: String = "script") async -> SakuraScript? {
        guard !changes.isEmpty else { return nil }
        let generation = playbackGeneration
        var response: SakuraScript?
        // Large batches are represented by the complete state below.
        if changes.count < 100 {
            for (index, change) in changes.enumerated() {
                guard generation == playbackGeneration, !Task.isCancelled else { return nil }
                let arguments = [String(change.scope), change.group.part,
                                 change.enabled ? "1" : "0", change.group.category, source]
                if index == changes.count - 1 {
                    response = await onEmbeddedEvent?("OnDressupChanged", arguments)
                } else {
                    await onEmbeddedNotification?("OnDressupChanged", arguments)
                }
            }
        }
        guard generation == playbackGeneration, !Task.isCancelled else { return nil }
        let infoResponse = await onEmbeddedEvent?("OnNotifyDressupInfo", dressupInformationReferences)
        guard generation == playbackGeneration, !Task.isCancelled else { return nil }
        // As with a batch of ordinary events, the last nonempty reply takes precedence.
        if let infoResponse, !infoResponse.rawValue.isEmpty {
            return infoResponse
        }
        return response.flatMap { $0.rawValue.isEmpty ? nil : $0 }
    }

    public func notifyInitialDressupInfo() async {
        await onEmbeddedNotification?("OnNotifyDressupInfo", dressupInformationReferences)
    }

    public func resetWindowPositionsFromMenu(balloon: BalloonDefinition) async {
        let generation = playbackGeneration
        let response = await onEmbeddedEvent?("OnResetWindowPos", [])
        guard generation == playbackGeneration, !Task.isCancelled else { return }
        if let response, !response.rawValue.isEmpty {
            play(response, balloon: balloon, context: .init(eventID: "OnResetWindowPos"))
        } else {
            surfaceWindowController.resetWindowPositions()
            balloonWindowController.resetWindowPositions()
        }
    }

    private var dressupInformationReferences: [String] {
        surfaceWindowController.dressupInfo().map { info in
            let options = [
                info.options.mustSelect ? "mustselect" : nil,
                info.options.multiple ? "multiple" : nil
            ].compactMap(\.self).joined(separator: ",")
            return [
                String(info.scope),
                info.group.category,
                info.group.part,
                options,
                info.enabled ? "1" : "0",
                info.group.thumbnail
            ].joined(separator: "\u{1}")
        }
    }

    private func scheduleEventTimer(
        milliseconds: Int,
        repeats: Bool,
        reflectsResponse: Bool,
        id: String,
        arguments: [String],
        balloon: BalloonDefinition
    ) {
        eventTimers[id]?.cancel()
        eventTimers[id] = nil
        guard milliseconds > 0 else { return }
        eventTimers[id] = Task { [weak self] in
            let interval = Duration.milliseconds(milliseconds)
            var deadline = ContinuousClock.now + interval
            repeat {
                do {
                    try await Task.sleep(until: deadline, clock: .continuous)
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                if reflectsResponse {
                    if let response = await onEmbeddedEvent?(id, arguments), !Task.isCancelled {
                        play(response, balloon: balloon)
                    }
                } else {
                    await onEmbeddedNotification?(id, arguments)
                }
                deadline += interval
                if deadline < .now {
                    deadline = .now + interval
                }
            } while repeats && !Task.isCancelled
            guard !Task.isCancelled else {
                return
            }
            self?.eventTimers[id] = nil
        }
    }

    private func scheduleOtherEventTimer(
        target: String,
        milliseconds: Int,
        repeats: Bool,
        reflectsResponse: Bool,
        id: String,
        arguments: [String]
    ) {
        let timerKey = "other:\(target):\(id)"
        eventTimers[timerKey]?.cancel()
        eventTimers[timerKey] = nil
        guard milliseconds > 0 else { return }
        eventTimers[timerKey] = Task { [weak self] in
            let interval = Duration.milliseconds(milliseconds)
            var deadline = ContinuousClock.now + interval
            repeat {
                do {
                    try await Task.sleep(until: deadline, clock: .continuous)
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                await onOtherEvent?(target, id, arguments, reflectsResponse)
                deadline += interval
                if deadline < .now {
                    deadline = .now + interval
                }
            } while repeats && !Task.isCancelled
            guard !Task.isCancelled else {
                return
            }
            self?.eventTimers[timerKey] = nil
        }
    }

    private func schedulePluginEventTimer(
        target: String,
        milliseconds: Int,
        repeats: Bool,
        reflectsResponse: Bool,
        id: String,
        arguments: [String],
        balloon: BalloonDefinition
    ) {
        let timerKey = "plugin:\(target):\(id)"
        eventTimers[timerKey]?.cancel()
        eventTimers[timerKey] = nil
        guard milliseconds > 0 else { return }
        eventTimers[timerKey] = Task { [weak self] in
            let interval = Duration.milliseconds(milliseconds)
            var deadline = ContinuousClock.now + interval
            repeat {
                do {
                    try await Task.sleep(until: deadline, clock: .continuous)
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                if let response = await onPluginEvent?(target, id, arguments, reflectsResponse),
                   reflectsResponse, !Task.isCancelled
                {
                    play(response, balloon: balloon)
                }
                deadline += interval
                if deadline < .now {
                    deadline = .now + interval
                }
            } while repeats && !Task.isCancelled
            guard !Task.isCancelled else {
                return
            }
            self?.eventTimers[timerKey] = nil
        }
    }

    private func environmentValue(for name: String) -> String {
        if let configured = environmentVariables[name] {
            return configured
        }
        let now = Date()
        let calendar = Calendar.current
        switch name {
        case "month": return String(calendar.component(.month, from: now))
        case "day": return String(calendar.component(.day, from: now))
        case "hour": return String(calendar.component(.hour, from: now))
        case "minute": return String(calendar.component(.minute, from: now))
        case "second": return String(calendar.component(.second, from: now))
        case "username": return NSFullUserName().isEmpty ? NSUserName() : NSFullUserName()
        case "screenwidth": return String(Int(geometryProvider.mainScreen?.frame.width ?? 0))
        case "screenheight": return String(Int(geometryProvider.mainScreen?.frame.height ?? 0))
        case "exh": return String(Int(ProcessInfo.processInfo.systemUptime))
        case "et":
            return ["42年", "150分", "3世紀", "999日", "3000万秒", "一昨日からずっと"].randomElement()!
        case "wronghour":
            let currentHour = calendar.component(.hour, from: now)
            let wrong = (currentHour + Int.random(in: 1 ... 11)) % 24
            return String(wrong)
        case "ms": return ["学生", "会社員", "旅人", "猫好き"].randomElement()!
        case "mz": return ["時計", "傘", "冷蔵庫", "パソコン"].randomElement()!
        case "ml": return ["人々", "鳥の群れ", "本の山", "星々"].randomElement()!
        case "mc": return ["架空電機", "月見商事", "北風出版", "うたたね工房"].randomElement()!
        case "mh": return ["喫茶店", "本屋", "食堂", "雑貨店"].randomElement()!
        case "mt": return ["必殺技", "早起き", "高速タイピング", "居眠り"].randomElement()!
        case "me": return ["カレー", "おにぎり", "プリン", "焼き芋"].randomElement()!
        case "mp": return ["東京", "月面", "商店街", "海辺"].randomElement()!
        case "m?": return ["何か", "不思議なもの", "例のあれ", "秘密"].randomElement()!
        case "dms": return ["猫に相談する話", "月へ運ぶ計画", "静かに片付ける方法", "明日試す約束"].randomElement()!
        default: return "%\(name)"
        }
    }

    private func expandEnvironmentVariables(in source: String) -> String {
        let names = [
            "screenheight", "screenwidth", "lastobjectname", "lastghostname",
            "selfname2", "wronghour", "username", "selfname", "keroname",
            "minute", "second", "month", "hour", "day", "exh", "et", "dms",
            "ms", "mz", "ml", "mc", "mh", "mt", "me", "mp", "m?"
        ]
        var result = ""
        var index = source.startIndex
        var values: [String: String] = [:]
        while index < source.endIndex {
            let character = source[index]
            let next = source.index(after: index)
            // Preserve escape pairs for the parser, including \\% and \\\\.
            if character == "\\", next < source.endIndex {
                result.append(character)
                result.append(source[next])
                index = source.index(after: next)
            } else if character == "%", let name = names.first(where: {
                source[next...].prefix($0.count).lowercased() == $0
            }) {
                let value = values[name] ?? environmentValue(for: name)
                values[name] = value
                result += value
                index = source.index(next, offsetBy: name.count)
            } else {
                result.append(character)
                index = next
            }
        }
        return result
    }

    func balloonValidSize(scope: Int) -> NSSize? {
        guard let balloon = currentBalloon else { return nil }
        let style = max(0, runtimeBalloonStyles[scope] ?? 0)
        let speaker: BalloonSpeaker = scope == 0 ? .sakura : (scope == 1 ? .kero : .character(scope: scope))
        let loader = BalloonLoader()
        let definition = loader.effectiveDefinition(for: balloon, speaker: speaker, style: style)
        guard let url = try? loader.imageURL(speaker: speaker, style: style, in: balloon),
              let image = NSImage(contentsOf: url) else { return nil }
        return NSSize(
            width: max(0, (definition.validRectRight ?? Int(image.size.width) - 14) - definition.validRectLeft),
            height: max(0, (definition.validRectBottom ?? Int(image.size.height) - 14) - definition.validRectTop)
        )
    }

    private func resolveInlineImage(path: String, isOpaque: Bool, options: [String], pluginDirectory: URL?) -> NSImage? {
        let usesSelfAlpha = options.contains {
            $0.caseInsensitiveCompare("--option=use_self_alpha") == .orderedSame
        }
        let image: NSImage?
        if path.hasPrefix("data:image/") {
            if let commaIndex = path.firstIndex(of: ",") {
                let base64String = String(path[path.index(after: commaIndex)...])
                if let data = Data(base64Encoded: base64String, options: .ignoreUnknownCharacters) {
                    image = NSImage(data: data)
                    return image.flatMap { transformBalloonImage($0, options: options) }
                }
            }
        }
        guard let baseDirectory = pluginDirectory ?? resourceBaseDirectory else { return nil }
        let normalizedPath = path.replacingOccurrences(of: "\\", with: "/")
        let url: URL
        if normalizedPath.hasPrefix("/") {
            let candidate = URL(fileURLWithPath: normalizedPath).standardizedFileURL.resolvingSymlinksInPath()
            guard ([baseDirectory] + [resourceBaseDirectory].compactMap(\.self) + additionalImageDirectories).contains(where: { root in
                let path = root.standardizedFileURL.resolvingSymlinksInPath().path
                return candidate.path.hasPrefix(path + "/")
            }) else { return nil }
            url = candidate
        } else {
            let root = baseDirectory.standardizedFileURL.resolvingSymlinksInPath()
            url = root.appending(path: normalizedPath).standardizedFileURL.resolvingSymlinksInPath()
            guard url.path.hasPrefix(root.path + "/") else { return nil }
        }
        if FileManager.default.fileExists(atPath: url.path) {
            image = if isOpaque || usesSelfAlpha {
                NSImage(contentsOf: url)
            } else {
                try? imageLoader.loadUsingTopLeftTransparency(url)
            }
            return image.flatMap { transformBalloonImage($0, options: options) }
        }
        return nil
    }

    private func transformBalloonImage(_ sourceImage: NSImage, options: [String]) -> NSImage? {
        var image = sourceImage
        if let source = options.compactMap({ option -> Int? in
            guard option.lowercased().hasPrefix("--source=") else { return nil }
            return Int(option.dropFirst("--source=".count))
        }).first,
            source >= 0,
            source < image.representations.count
        {
            let selected = NSImage(size: image.size)
            selected.addRepresentation(image.representations[source])
            image = selected
        }

        var sourceRect = NSRect(origin: .zero, size: image.size)
        if let clipping = options.first(where: { $0.lowercased().hasPrefix("--clipping=") }) {
            let values = clipping.dropFirst("--clipping=".count).split(separator: " ").compactMap { Double($0) }
            if values.count == 4 {
                let left = min(max(values[0], 0), image.size.width)
                let top = min(max(values[1], 0), image.size.height)
                let right = min(max(values[2], left), image.size.width)
                let bottom = min(max(values[3], top), image.size.height)
                sourceRect = NSRect(
                    x: left,
                    y: image.size.height - bottom,
                    width: right - left,
                    height: bottom - top
                )
            }
        }

        var targetWidth = sourceRect.width
        var targetHeight = sourceRect.height
        var flipsX = false
        var flipsY = false
        if let scaling = options.first(where: { $0.lowercased().hasPrefix("--scaling=") }) {
            let values = scaling.dropFirst("--scaling=".count).split(separator: " ").map(String.init)
            func dimension(_ value: String, original: CGFloat) -> CGFloat? {
                if value.hasSuffix("%"), let percent = Double(value.dropLast()) {
                    return original * CGFloat(percent) / 100
                }
                let trimmed = value.lowercased().hasSuffix("px") ? String(value.dropLast(2)) : value
                return Double(trimmed).map { CGFloat($0) }
            }
            if values.count >= 2,
               let width = dimension(values[0], original: sourceRect.width),
               let height = dimension(values[1], original: sourceRect.height)
            {
                flipsX = width < 0
                flipsY = height < 0
                targetWidth = abs(width)
                targetHeight = abs(height)
                if targetWidth == 0, sourceRect.height > 0 {
                    targetWidth = targetHeight * sourceRect.width / sourceRect.height
                }
                if targetHeight == 0, sourceRect.width > 0 {
                    targetHeight = targetWidth * sourceRect.height / sourceRect.width
                }
            } else if let value = values.first,
                      let size = Double(value), sourceRect.width > 0, sourceRect.height > 0
            {
                let basis = values.dropFirst().first?.lowercased() ?? "long"
                let side = basis.hasPrefix("short")
                    ? min(sourceRect.width, sourceRect.height)
                    : max(sourceRect.width, sourceRect.height)
                let modifier = basis.hasSuffix("max") || basis == "max"
                    ? "max" : (basis.hasSuffix("min") || basis == "min" ? "min" : "")
                var scale = CGFloat(abs(size)) / side
                if modifier == "max", scale > 1 {
                    scale = 1
                }
                if modifier == "min", scale < 1 {
                    scale = 1
                }
                targetWidth = sourceRect.width * scale
                targetHeight = sourceRect.height * scale
                flipsX = size < 0
                flipsY = size < 0
            }
        }
        targetWidth = min(max(targetWidth, 1), 4096)
        targetHeight = min(max(targetHeight, 1), 4096)
        guard sourceRect != NSRect(origin: .zero, size: image.size)
            || targetWidth != image.size.width || targetHeight != image.size.height || flipsX || flipsY
        else { return image }

        let result = NSImage(size: NSSize(width: targetWidth, height: targetHeight))
        result.lockFocus()
        let context = NSGraphicsContext.current?.cgContext
        context?.saveGState()
        if flipsX || flipsY {
            context?.translateBy(x: flipsX ? targetWidth : 0, y: flipsY ? targetHeight : 0)
            context?.scaleBy(x: flipsX ? -1 : 1, y: flipsY ? -1 : 1)
        }
        image.draw(
            in: NSRect(x: 0, y: 0, width: targetWidth, height: targetHeight),
            from: sourceRect,
            operation: .copy,
            fraction: 1
        )
        context?.restoreGState()
        result.unlockFocus()
        return result
    }

    private func applyFontCommand(
        name: String,
        arguments: [String],
        style: inout BalloonTextStyle,
        defaultHeight: Double,
        fontDirectories: [URL],
        balloon: BalloonDefinition
    ) {
        let value = arguments.first?.lowercased() ?? ""
        switch name {
        case "default":
            style = BalloonTextStyle()
        case "disable":
            style = disabledTextStyle(for: balloon)
        case "name":
            if value == "default" {
                style.fontName = nil
            } else {
                style.fontName = resolveFontName(
                    candidates: arguments,
                    size: defaultHeight,
                    directories: fontDirectories
                )
            }
        case "height":
            if value == "default" {
                style.fontHeight = nil
            } else if let scale = [
                "xx-small": 0.6,
                "x-small": 0.75,
                "small": 0.89,
                "medium": 1.0,
                "large": 1.2,
                "x-large": 1.5,
                "xx-large": 2.0
            ][value] {
                style.fontHeight = defaultHeight * scale
            } else if value == "smaller" {
                style.fontHeight = max(1, (style.fontHeight ?? defaultHeight) / 1.2)
            } else if value == "larger" {
                style.fontHeight = (style.fontHeight ?? defaultHeight) * 1.2
            } else if value.hasSuffix("%"), let percent = Double(value.dropLast()) {
                style.fontHeight = max(1, defaultHeight * percent / 100)
            } else if let height = Double(value) {
                if value.hasPrefix("+") || value.hasPrefix("-") {
                    style.fontHeight = max(1, (style.fontHeight ?? defaultHeight) + height)
                } else {
                    style.fontHeight = max(1, height)
                }
            }
        case "color":
            style.color = parseColor(arguments)
        case "align":
            style.alignment = switch value {
            case "center": .center
            case "right": .right
            case "left": .left
            default: nil
            }
        case "anchor.font.color":
            style.anchorFontColor = parseColor(arguments)
        case "shadowcolor":
            style.shadowColor = value == "none" ? nil : parseColor(arguments)
        case "shadowstyle":
            style.shadowStyle = ["offset", "outline"].contains(value) ? value : nil
        case "outline":
            style.outline = fontFlag(value)
        case "bold":
            style.bold = fontFlag(value)
        case "italic":
            style.italic = fontFlag(value)
        case "strike":
            style.strike = fontFlag(value)
        case "underline":
            style.underline = fontFlag(value)
        case "sub":
            style.baseline = fontFlag(value) ? -1 : 0
        case "sup":
            style.baseline = fontFlag(value) ? 1 : 0
        default:
            applyLinkAppearanceCommand(name: name, arguments: arguments, style: &style)
        }
    }

    private func disabledTextStyle(for balloon: BalloonDefinition) -> BalloonTextStyle {
        let disabled = balloon.disabledFontStyle
        var style = BalloonTextStyle()
        style.fontName = disabled.name ?? balloon.fontName
        style.fontHeight = Double(disabled.height ?? balloon.fontHeight)
        style.color = disabled.color ?? systemDisabledBalloonColor()
        style.shadowColor = disabled.shadowColor ?? balloon.fontShadowColor
        style.shadowStyle = disabled.shadowStyle ?? balloon.fontShadowStyle
        style.bold = disabled.bold ?? balloon.fontBold
        style.italic = disabled.italic ?? balloon.fontItalic
        style.underline = disabled.underline ?? balloon.fontUnderline
        style.strike = disabled.strike ?? balloon.fontStrike
        style.outline = disabled.outline ?? balloon.fontOutline
        style.resetsFontDecorations = true
        return style
    }

    private func systemDisabledBalloonColor() -> BalloonColor {
        let color = NSColor.disabledControlTextColor.usingColorSpace(.deviceRGB)
            ?? NSColor.disabledControlTextColor
        return BalloonColor(
            red: Int((color.redComponent * 255).rounded()),
            green: Int((color.greenComponent * 255).rounded()),
            blue: Int((color.blueComponent * 255).rounded())
        )
    }

    private func applyLinkAppearanceCommand(
        name: String,
        arguments: [String],
        style: inout BalloonTextStyle
    ) {
        let prefixes = ["cursornotselect", "anchorvisited", "anchornotselect", "cursor", "anchor"]
        guard let prefix = prefixes.first(where: { name.hasPrefix($0) }) else { return }
        let property = String(name.dropFirst(prefix.count))
        var appearance = switch prefix {
        case "cursor": style.cursorAppearance
        case "cursornotselect": style.cursorNotSelectedAppearance
        case "anchor": style.anchorAppearance
        case "anchornotselect": style.anchorNotSelectedAppearance
        default: style.anchorVisitedAppearance
        }
        let value = arguments.first?.lowercased() ?? ""
        switch property {
        case "style":
            appearance.shape = value == "default" ? nil : BalloonLinkShape(rawValue: value)
        case "color", "brushcolor":
            appearance.brushColor = parseColor(arguments)
        case "pencolor":
            appearance.penColor = parseColor(arguments)
        case "fontcolor":
            appearance.fontColor = parseColor(arguments)
        default:
            return
        }
        switch prefix {
        case "cursor": style.cursorAppearance = appearance
        case "cursornotselect": style.cursorNotSelectedAppearance = appearance
        case "anchor": style.anchorAppearance = appearance
        case "anchornotselect": style.anchorNotSelectedAppearance = appearance
        default: style.anchorVisitedAppearance = appearance
        }
    }

    private func resolveFontName(candidates: [String], size: Double, directories: [URL]) -> String? {
        for candidate in candidates {
            if NSFont(name: candidate, size: size) != nil {
                return candidate
            }
            for directory in directories {
                let root = directory.standardizedFileURL
                let file = root.appending(path: candidate).standardizedFileURL
                guard file.path.hasPrefix(root.path + "/"),
                      FileManager.default.fileExists(atPath: file.path),
                      CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
                else { continue }
                let descriptors = CTFontManagerCreateFontDescriptorsFromURL(file as CFURL) as? [CTFontDescriptor]
                if let name = descriptors?.compactMap({ descriptor in
                    CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String
                }).first(where: { NSFont(name: $0, size: size) != nil }) {
                    return name
                }
            }
        }
        return nil
    }

    private func fontFlag(_ value: String) -> Bool {
        ["1", "true", "on"].contains(value)
    }

    private func parseColor(_ arguments: [String]) -> BalloonColor? {
        guard let first = arguments.first?.lowercased(), first != "default" else { return nil }
        if first == "disable" {
            return currentBalloon?.disabledFontStyle.color ?? systemDisabledBalloonColor()
        }
        if first.hasPrefix("default."), let balloon = currentBalloon {
            let plain = balloon.fontColor
            return switch first {
            case "default.plain": plain
            case "default.cursor": balloon.cursorStyle.fontColor ?? plain
            case "default.cursornotselect": balloon.cursorNotSelectedStyle.fontColor ?? plain
            case "default.anchor": balloon.anchorStyle.fontColor ?? plain
            case "default.anchornotselect": balloon.anchorNotSelectedStyle.fontColor ?? plain
            case "default.anchorvisited": balloon.anchorVisitedStyle.fontColor ?? plain
            default: nil
            }
        }
        if let color = cssNamedBalloonColors[first] {
            return color
        }
        if first.hasPrefix("#"), first.count == 7, let value = Int(first.dropFirst(), radix: 16) {
            return BalloonColor(red: value >> 16, green: (value >> 8) & 0xFF, blue: value & 0xFF)
        }
        if first.hasPrefix("#"), first.count == 4, let value = Int(first.dropFirst(), radix: 16) {
            let red = (value >> 8) & 0xF
            let green = (value >> 4) & 0xF
            let blue = value & 0xF
            return BalloonColor(red: red * 17, green: green * 17, blue: blue * 17)
        }
        guard arguments.count >= 3 else { return nil }
        let components = arguments.prefix(3).compactMap { component -> Int? in
            if component.hasSuffix("%"), let percent = Double(component.dropLast()) {
                return Int((percent * 255 / 100).rounded())
            }
            return Int(component)
        }
        guard components.count == 3 else { return nil }
        return BalloonColor(
            red: min(max(components[0], 0), 255),
            green: min(max(components[1], 0), 255),
            blue: min(max(components[2], 0), 255)
        )
    }

    private func playbackDidFinish() {
        playbackTask = nil
        isTimeCritical = false
        statusActivities.removeAll()
        // Keep the source position after completion, including scripts without
        // a visible balloon. Only retained balloons block OnSecondChange talks.
        isPlaybackComplete = true
        isWaitingForClick = false
        preventsUserBreak = false
        balloonWindowController.setWaitingForClick(false)
        finishPlaybackWait()
        onPlaybackFinished?()
        guard playbackTask == nil else { return }
        if !queuedPlaybacks.isEmpty {
            playQueued(queuedPlaybacks.removeFirst())
            return
        }
        dismissalTask?.cancel()
        guard isDialogueActive, interactionMode != .passive else { return }
        guard let timeout = completedDialogueTimeoutMilliseconds else { return }
        dismissalTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await sleep(milliseconds: timeout)
            } catch {
                return
            }
            let shouldNotifyChoiceTimeout = notifiesChoiceTimeout
            if !shouldNotifyChoiceTimeout {
                onBalloonTimeout?(currentScriptRawValue)
            }
            dismissCompletedDialogue()
            if shouldNotifyChoiceTimeout {
                onChoiceTimeout?(currentScriptRawValue)
            }
        }
    }

    private func configureCompletionTimeout(for tokens: [SakuraScriptToken]) {
        let hasChoices = tokens.contains { token in
            switch token {
            case .choice, .choiceStart: true
            default: false
            }
        }
        let choicePolicy = tokens.compactMap { token -> SakuraScriptChoiceTimeout? in
            if case let .choiceTimeout(policy) = token {
                return policy
            }
            return nil
        }.last ?? .defaultValue
        let balloonPolicy = tokens.compactMap { token -> SakuraScriptChoiceTimeout? in
            if case let .balloonTimeout(policy) = token {
                return policy
            }
            return nil
        }.last ?? .defaultValue
        let balloonTimeout = resolveTimeout(balloonPolicy)
        guard hasChoices else {
            completedDialogueTimeoutMilliseconds = balloonTimeout
            notifiesChoiceTimeout = false
            return
        }
        let choiceTimeout = resolveTimeout(choicePolicy)
        switch (choiceTimeout, balloonTimeout) {
        case let (choice?, balloon?) where choice <= balloon:
            completedDialogueTimeoutMilliseconds = choice
            notifiesChoiceTimeout = true
        case let (_, balloon?):
            completedDialogueTimeoutMilliseconds = balloon
            notifiesChoiceTimeout = false
        case (let choice?, nil):
            completedDialogueTimeoutMilliseconds = choice
            notifiesChoiceTimeout = true
        case (nil, nil):
            completedDialogueTimeoutMilliseconds = nil
            notifiesChoiceTimeout = false
        }
    }

    private func resolveTimeout(_ policy: SakuraScriptChoiceTimeout) -> Int? {
        switch policy {
        case .defaultValue: postDialogueDismissalMilliseconds
        case .disabled: nil
        case let .milliseconds(milliseconds): milliseconds
        }
    }

    private func finishPlaybackWait() {
        playbackContinuation?.resume()
        playbackContinuation = nil
    }

    private func dismissCompletedDialogue() {
        dismissalTask?.cancel()
        dismissalTask = nil
        let hadVisibleDialogue = !balloonWindowController.visibleScopes.isEmpty
        balloonWindowController.hideAll()
        isPlaybackComplete = false
        if hadVisibleDialogue {
            surfaceRestoreTask?.cancel()
            surfaceRestoreTask = Task { [weak self] in
                guard let self else { return }
                do {
                    try await sleep(milliseconds: surfaceRestoreDelayMilliseconds)
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
                onSurfaceRestore?()
                surfaceRestoreTask = nil
            }
        }
    }

    private func sleep(milliseconds: Int) async throws {
        guard milliseconds > 0 else { return }
        try await Task.sleep(for: .milliseconds(milliseconds))
    }
}

private struct ActiveAnchor {
    let id: String
    let arguments: [String]
    let start: Int
    let fontColor: BalloonColor?
    let normalAppearance: BalloonLinkAppearanceOverride?
    let hoveredAppearance: BalloonLinkAppearanceOverride?
    let visitedAppearance: BalloonLinkAppearanceOverride?
    let pluginOrigin: SakuraScriptPluginOrigin?
}
