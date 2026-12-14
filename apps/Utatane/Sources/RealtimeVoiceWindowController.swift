import AppKit
import SwiftUI
import UtataneCore
import UtataneRealtime
import WebKit

@MainActor
final class RealtimeVoiceWindowController: NSWindowController, NSWindowDelegate, WKNavigationDelegate, WKScriptMessageHandler, WKUIDelegate {
    var onAssistantTranscript: ((String) -> Void)?
    var onExpressionChange: ((RealtimeExpression) -> Void)?
    var onError: ((String) -> Void)?
    var onClose: (() -> Void)?

    private let client: RealtimeAPIClient
    private let controls = RealtimeVoiceControls()
    private var nextAttemptID = 0
    private let scriptMessageHandler = WeakScriptMessageHandler()
    private var webView: WKWebView!
    private var pageURL: URL?
    private struct Attempt {
        let id: Int
        var sentOffer = false
        var callID: String?
    }

    private var attempt: Attempt?
    private var eventInterpreter = RealtimeEventInterpreter()
    private var displayedCaption = ""
    private var captionFinalized = false
    private var isSpeaking = false
    private var thinkingTimeout: Task<Void, Never>?

    init(configuration: RealtimeAPIConfiguration, ghostProfileName: String?) {
        client = RealtimeAPIClient(configuration: configuration)
        super.init(window: nil)

        let webConfiguration = WKWebViewConfiguration()
        webConfiguration.mediaTypesRequiringUserActionForPlayback = []
        webConfiguration.userContentController.add(scriptMessageHandler, name: "realtime")
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1, height: 1), configuration: webConfiguration)
        webView.setAccessibilityHidden(true)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        self.webView = webView

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 140),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = String(localized: "リアルタイム音声会話")
        let contentView = NSView()
        let nativeView = NSHostingView(rootView: RealtimeVoiceView(
            controls: controls,
            ghostProfileName: ghostProfileName,
            toggleCall: { [weak self] in self?.toggleCall() },
            toggleMute: { [weak self] in self?.toggleMute() },
            setVolume: { [weak self] volume in self?.setVolume(volume) }
        ))
        nativeView.translatesAutoresizingMaskIntoConstraints = false
        // Keep the WebRTC process attached to this window while SwiftUI presents the controls.
        contentView.addSubview(webView)
        contentView.addSubview(nativeView)
        NSLayoutConstraint.activate([
            nativeView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            nativeView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            nativeView.topAnchor.constraint(equalTo: contentView.topAnchor),
            nativeView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
        ])
        window.contentView = contentView
        window.center()
        window.delegate = self
        self.window = window
        scriptMessageHandler.delegate = self
        loadPage()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "realtime")
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "realtime", message.frameInfo.isMainFrame,
              let payload = message.body as? [String: Any], let type = payload["type"] as? String
        else { return }
        if type == "ready" {
            controls.isReady = true
            controls.status = .idle
            return
        }
        guard let id = payload["attemptID"] as? Int, attempt?.id == id else { return }
        switch type {
        case "offer":
            guard attempt?.sentOffer == false, let sdp = payload["sdp"] as? String else { return }
            attempt?.sentOffer = true
            createCall(offerSDP: sdp, attemptID: id)
        case "status":
            guard let status = (payload["status"] as? String).flatMap(RealtimeVoiceStatus.init(rawValue:)) else { return }
            controls.status = status
            if status == .connected {
                controls.canMute = true
            }
        case "stop":
            if let diagnostic = payload["diagnostic"] as? String {
                onError?(diagnostic)
            }
            let status = (payload["status"] as? String).flatMap(RealtimeVoiceStatus.init(rawValue:))
            finishCall(status: status ?? .disconnected)
        case "speaking":
            guard let speaking = payload["active"] as? Bool else { return }
            updateSpeaking(speaking)
        case "event":
            handle(event: payload["event"] as? [String: Any])
        case "diagnostic":
            if let message = payload["message"] as? String {
                AppLogStore.shared.debug(message, category: "Realtime")
            }
        default:
            break
        }
    }

    private func toggleCall() {
        if let id = attempt?.id {
            finishCall(status: .disconnected)
            sendToPage(function: "stop", payload: ["attemptID": id])
        } else if controls.isReady {
            nextAttemptID += 1
            attempt = Attempt(id: nextAttemptID)
            controls.isActive = true
            controls.status = .microphoneStarting
            sendToPage(function: "start", payload: ["attemptID": nextAttemptID, "volume": controls.volume])
        }
    }

    private func toggleMute() {
        guard controls.canMute, let id = attempt?.id else { return }
        controls.isMuted.toggle()
        sendToPage(function: "setMuted", payload: ["attemptID": id, "muted": controls.isMuted])
    }

    private func setVolume(_ volume: Double) {
        controls.volume = volume
        guard let id = attempt?.id else { return }
        sendToPage(function: "setVolume", payload: ["attemptID": id, "volume": volume])
    }

    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        decisionHandler(type == .microphone && frame.isMainFrame && attempt != nil ? .grant : .deny)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        decisionHandler(url.isFileURL && url.standardizedFileURL == pageURL?.standardizedFileURL ? .allow : .cancel)
    }

    func windowWillClose(_ notification: Notification) {
        if let id = attempt?.id {
            finishCall(status: .disconnected)
            sendToPage(function: "stop", payload: ["attemptID": id])
        }
        onClose?()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        close()
    }

    private func loadPage() {
        guard let pageURL = Bundle.main.url(forResource: "RealtimeVoice", withExtension: "html") else {
            controls.status = .failed
            return
        }
        self.pageURL = pageURL
        webView.loadFileURL(pageURL, allowingReadAccessTo: pageURL.deletingLastPathComponent())
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        controls.status = .failed
        onError?(error.localizedDescription)
    }

    private func createCall(offerSDP: String, attemptID: Int) {
        Task {
            do {
                let call = try await client.createCall(offerSDP: offerSDP)
                guard attempt?.id == attemptID else {
                    hangup(call.id)
                    return
                }
                attempt?.callID = call.id
                AppLogStore.shared.debug("Received SDP answer", category: "Realtime")
                sendToPage(function: "receiveAnswer", payload: ["sdp": call.answerSDP, "attemptID": attemptID])
            } catch {
                if case let RealtimeAPIError.invalidAnswer(callID) = error {
                    hangup(callID)
                }
                guard attempt?.id == attemptID else { return }
                onError?(error.localizedDescription)
                let status: RealtimeVoiceStatus = if case RealtimeAPIError.httpStatus(402, _) = error {
                    .insufficientCredit
                } else {
                    .failed
                }
                finishCall(status: status)
                sendToPage(function: "stop", payload: ["attemptID": attemptID])
            }
        }
    }

    private func finishCall(status: RealtimeVoiceStatus) {
        guard let ending = attempt else { return }
        attempt = nil
        controls.status = status
        controls.isActive = false
        controls.canMute = false
        controls.isMuted = false
        eventInterpreter.reset()
        displayedCaption = ""
        captionFinalized = false
        updateSpeaking(false)
        hangup(ending.callID)
    }

    private func hangup(_ callID: String?) {
        guard let callID, !callID.isEmpty else { return }
        Task { [client, onError] in
            do {
                try await client.hangup(callID: callID)
            } catch {
                onError?(error.localizedDescription)
            }
        }
    }

    private func updateSpeaking(_ speaking: Bool) {
        thinkingTimeout?.cancel()
        thinkingTimeout = nil
        isSpeaking = speaking
        onExpressionChange?(speaking ? .speaking : .restore)
    }

    private func handle(event: [String: Any]?) {
        guard let event, let type = event["type"] as? String else { return }
        if attempt?.callID == nil, type == "session.created",
           let session = event["session"] as? [String: Any], let id = session["id"] as? String
        {
            attempt?.callID = id
        }
        guard let data = try? JSONSerialization.data(withJSONObject: event),
              let effects = try? eventInterpreter.handle(data: data)
        else { return }
        if let transcript = effects.transcript, transcript.role == .assistant {
            let caption = transcript.caption
            let startsNewCaption = captionFinalized && transcript.phase == .partial
            captionFinalized = transcript.phase == .final
            if !caption.isEmpty, caption != displayedCaption || startsNewCaption {
                displayedCaption = caption
                onAssistantTranscript?(caption)
            }
        }
        if effects.expression == .thinking, !isSpeaking {
            onExpressionChange?(.thinking)
            thinkingTimeout?.cancel()
            thinkingTimeout = Task { [weak self] in
                do {
                    try await Task.sleep(for: .seconds(2))
                    self?.updateSpeaking(false)
                } catch {}
            }
        }
    }

    private func sendToPage(function: String, payload: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8)
        else { return }
        let attemptID = payload["attemptID"] as? Int
        webView.evaluateJavaScript("window.utataneRealtime.\(function)(\(json)); void 0") { [weak self] _, error in
            guard let self, let error else { return }
            onError?(error.localizedDescription)
            if let attemptID, attempt?.id == attemptID {
                finishCall(status: .failed)
                sendToPage(function: "stop", payload: ["attemptID": attemptID])
            }
        }
    }
}

private enum RealtimeVoiceStatus: String {
    case loading, idle, microphoneStarting, connecting, connected, reconnecting
    case disconnected, closed, failed, timeLimitWarning, timeLimit, insufficientCredit, microphonePermission

    var title: String {
        switch self {
        case .loading: String(localized: "準備中")
        case .idle: String(localized: "未接続")
        case .microphoneStarting: String(localized: "マイクを準備中")
        case .connecting: String(localized: "接続中")
        case .connected: String(localized: "接続済み")
        case .reconnecting: String(localized: "再接続を待機中")
        case .disconnected: String(localized: "切断済み")
        case .closed: String(localized: "接続終了")
        case .failed: String(localized: "接続失敗")
        case .timeLimitWarning: String(localized: "通話の制限時間が近づいています")
        case .timeLimit: String(localized: "通話の制限時間に達しました")
        case .insufficientCredit: String(localized: "通話に使えるクレジットが不足しています")
        case .microphonePermission: String(localized: "マイクへのアクセスを許可してください")
        }
    }
}

@MainActor
private final class RealtimeVoiceControls: ObservableObject {
    @Published var status: RealtimeVoiceStatus = .loading
    @Published var isReady = false
    @Published var isActive = false
    @Published var canMute = false
    @Published var isMuted = false
    @Published var volume = 250.0
}

private struct RealtimeVoiceView: View {
    @ObservedObject var controls: RealtimeVoiceControls
    let ghostProfileName: String?
    let toggleCall: () -> Void
    let toggleMute: () -> Void
    let setVolume: (Double) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(controls.isMuted && controls.status == .connected
                        ? String(localized: "マイクをミュート中")
                        : controls.status.title)
                        .font(.headline)
                        .layoutPriority(1)
                    if let ghostProfileName, controls.status == .connected {
                        Spacer()
                        let label = String(localized: "\(ghostProfileName)の話し方を送信済み")
                        Text(label)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .help(label)
                    }
                }
                Text("マイク音声は設定中の接続先へ送信されます。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            HStack {
                if controls.isActive {
                    Button("終了", action: toggleCall)
                } else {
                    Button("会話を開始", action: toggleCall)
                        .keyboardShortcut(.defaultAction)
                        .disabled(!controls.isReady)
                }
                Button(action: toggleMute) {
                    Label(
                        controls.isMuted ? String(localized: "ミュート解除") : String(localized: "ミュート"),
                        systemImage: controls.isMuted ? "mic.slash" : "mic"
                    )
                }
                .disabled(!controls.canMute)
            }
            HStack {
                Image(systemName: "speaker.wave.2")
                    .accessibilityHidden(true)
                Slider(value: Binding(get: { controls.volume }, set: setVolume), in: 50 ... 500) {
                    Text("出力音量")
                }
                .labelsHidden()
                .accessibilityLabel(Text("出力音量"))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}
