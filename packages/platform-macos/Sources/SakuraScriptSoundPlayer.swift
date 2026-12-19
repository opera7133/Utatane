import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers
import UtataneCore
import UtataneSakuraScript

@MainActor
final class SakuraScriptSoundPlayer {
    enum CompletionAction: Equatable {
        case loop
        case stop
        case error
    }

    var isScriptBusy: (() -> Bool)?
    var onSpectrumEnd: (() -> Void)?
    var onSpectrum: (([Int: String]) async -> Void)?
    var onStop: ((String, String) -> Void)?
    var onLoop: ((String) -> Void)?
    var onError: ((String, Error) -> Void)?
    var resourceBaseDirectory: URL?
    var isMuted = false {
        didSet { tracks.forEach { $0.isMuted = isMuted } }
    }

    var outputVolume: Float? {
        tracks.first(where: \.isLoaded)?.outputVolume
    }

    // Keep the most recently selected sound at index zero.
    private var tracks: [SakuraScriptSoundTrack] = []
    private var isSuspended = false
    private let makeSpectrumWorker: (@Sendable () -> any SoundSpectrumAnalyzing)?

    init(makeSpectrumWorker: (@Sendable () -> any SoundSpectrumAnalyzing)? = nil) {
        self.makeSpectrumWorker = makeSpectrumWorker
    }

    func setSuspended(_ suspended: Bool) {
        isSuspended = suspended
        tracks.forEach { $0.setSuspended(suspended) }
    }

    func discard() {
        tracks.forEach { $0.discard() }
        tracks.removeAll()
    }

    func execute(_ command: SakuraScriptSoundCommand, resourceDirectory: URL? = nil) async throws {
        switch command {
        case let .play(file, loop, options):
            if let track = trackForPlayback(file, resourceDirectory: resourceDirectory) {
                try await track.play(file, loop: loop, options: options)
            }
        case let .load(file, options):
            if let track = trackForPlayback(file, resourceDirectory: resourceDirectory) {
                try await track.load(file, options: options)
            }
        case let .option(file, options):
            let track = if let file {
                matchingTracks(file, resourceDirectory: resourceDirectory).first
            } else {
                tracks.first(where: \.isLoaded)
            }
            await track?.setOptions(options)
        case .wait:
            while tracks.contains(where: \.shouldWaitForCompletion) {
                try await Task.sleep(for: .milliseconds(50))
            }
        case let .pause(file):
            matchingTracks(file, resourceDirectory: resourceDirectory).forEach { $0.pause() }
        case let .resume(file):
            matchingTracks(file, resourceDirectory: resourceDirectory).forEach { $0.resume() }
        case let .stop(file):
            let stopped = matchingTracks(file, resourceDirectory: resourceDirectory)
            // Stop every selected sound before a final spectrum notification can suspend the script.
            let finalFrames = stopped.compactMap { $0.stop() }
            tracks.removeAll { track in stopped.contains { $0 === track } }
            for frame in finalFrames {
                await onSpectrum?(frame)
            }
        }
    }

    private func matchingTracks(_ file: String?, resourceDirectory: URL?) -> [SakuraScriptSoundTrack] {
        guard let file else { return tracks }
        guard let url = resolvedURL(for: file, resourceDirectory: resourceDirectory) else { return [] }
        return tracks.filter { $0.url == url }
    }

    private func trackForPlayback(_ file: String, resourceDirectory: URL?) -> SakuraScriptSoundTrack? {
        guard let url = resolvedURL(for: file, resourceDirectory: resourceDirectory),
              FileManager.default.fileExists(atPath: url.path)
        else {
            onError?(file, CocoaError(.fileNoSuchFile))
            return nil
        }
        let track: SakuraScriptSoundTrack
        if let index = tracks.firstIndex(where: { $0.url == url }) {
            track = tracks.remove(at: index)
        } else {
            track = SakuraScriptSoundTrack(url: url, makeSpectrumWorker: makeSpectrumWorker)
            track.isMuted = isMuted
            track.setSuspended(isSuspended)
            track.isScriptBusy = { [weak self] in self?.isScriptBusy?() ?? false }
            track.onSpectrumEnd = { [weak self] in
                guard let self, !tracks.contains(where: \.isAnalyzing) else { return }
                onSpectrumEnd?()
            }
            track.onSpectrum = { [weak self] references in await self?.onSpectrum?(references) }
            track.onLoop = { [weak self] file in self?.onLoop?(file) }
            track.onStop = { [weak self, weak track] file, reason in
                self?.tracks.removeAll { $0 === track }
                self?.onStop?(file, reason)
            }
            track.onError = { [weak self, weak track] file, error in
                if let track, !track.isLoaded {
                    self?.tracks.removeAll { $0 === track }
                }
                self?.onError?(file, error)
            }
        }
        tracks.insert(track, at: 0)
        return track
    }

    func setProperty(_ value: String, for property: String) throws -> Bool {
        guard property.lowercased().hasPrefix("currentghost.sound"), let split = property.range(of: ").", options: .backwards) else { return false }
        let prefix = String(property[..<split.upperBound])
        guard let name = propertyValue(for: prefix + "name"), let track = tracks.first(where: { $0.loadedFile == name && $0.isLoaded }) else { return false }
        let command: SakuraScriptSoundCommand
        switch property[split.upperBound...].lowercased() {
        case "pause" where value == "1" || value == "0": command = value == "1" ? .pause(file: name) : .resume(file: name)
        case "playing" where value == "1" || value == "0": command = value == "1" ? .play(file: name, loop: track.propertyValue(for: "loop") == "1", options: []) : .stop(file: name)
        case "position" where SakuraScriptSoundTrack.seekTime(value, duration: 0, currentTime: 0) != nil: command = .option(file: name, options: ["--seektime=" + value])
        default: throw PropertySystemError.readOnlyProperty(property)
        }
        Task { [weak self, weak track] in
            guard let self, let track, tracks.contains(where: { $0 === track }) else { return }
            try? await execute(command)
        }
        return true
    }

    func propertyValue(for property: String) -> String? {
        let key = property.lowercased()
        let active = tracks.filter(\.isLoaded)
        if key == "currentghost.sound.count" {
            return String(active.count)
        }
        if key.hasPrefix("currentghost.sound.index("),
           let end = key.firstIndex(of: ")"),
           let index = Int(key.dropFirst("currentghost.sound.index(".count).prefix(while: { $0 != ")" })),
           active.indices.contains(index), key[end...].hasPrefix(").")
        {
            return active[index].propertyValue(for: String(key[end...].dropFirst(2)))
        }
        let prefix = "currentghost.sound("
        guard key.hasPrefix(prefix),
              let end = property.range(of: ").", options: .backwards),
              end.lowerBound >= property.index(property.startIndex, offsetBy: prefix.count)
        else { return nil }
        let file = String(property.dropFirst(prefix.count).prefix(upTo: end.lowerBound))
        let track = matchingTracks(file, resourceDirectory: nil).first(where: \.isLoaded)
            ?? active.first { $0.loadedFile == file }
        return track?.propertyValue(for: String(property[end.upperBound...]).lowercased())
    }

    func handlePlaybackFinished(successfully: Bool) {
        tracks.first(where: \.isLoaded)?.handlePlaybackFinished(successfully: successfully)
    }

    static func completionAction(isLooping: Bool, successfully: Bool) -> CompletionAction {
        guard successfully else { return .error }
        return isLooping ? .loop : .stop
    }

    private func resolvedURL(for path: String, resourceDirectory: URL?) -> URL? {
        let normalized = path.replacingOccurrences(of: "\\", with: "/")
        if normalized.hasPrefix("/") {
            // Music-player ghosts retain absolute paths from selection/drop events.
            return URL(filePath: normalized).standardizedFileURL.resolvingSymlinksInPath()
        }
        guard let base = (resourceDirectory ?? resourceBaseDirectory)?.standardizedFileURL.resolvingSymlinksInPath() else { return nil }
        let candidate = base.appending(path: normalized, directoryHint: .notDirectory).standardizedFileURL.resolvingSymlinksInPath()
        let basePath = base.path.hasSuffix("/") ? base.path : base.path + "/"
        return candidate.path.hasPrefix(basePath) ? candidate : nil
    }
}

@MainActor
private final class SakuraScriptSoundTrack {
    let url: URL
    var isScriptBusy: (() -> Bool)?
    var onSpectrumEnd: (() -> Void)?
    var onSpectrum: (([Int: String]) async -> Void)?
    var onStop: ((String, String) -> Void)?
    var onLoop: ((String) -> Void)?
    var onError: ((String, Error) -> Void)?
    var isMuted = false {
        didSet { audioPlayer?.isMuted = isMuted }
    }

    var outputVolume: Float? {
        audioPlayer.map { isMuted ? 0 : $0.volume }
    }

    var isLoaded: Bool {
        audioPlayer != nil
    }

    var isAnalyzing: Bool {
        spectrumInterval > 0 || spectrumTask != nil
    }

    var shouldWaitForCompletion: Bool {
        !isLooping && audioPlayer?.isPlaying == true
    }

    private var audioPlayer: SoundAudioSource?
    private(set) var loadedFile: String?
    private var metadata: EmbeddedAudioMetadata?
    private var artworkDirectory: URL?
    private var artworkURL: URL?
    private var requestedVolume: Float = 1
    private var hasStartedPlayback = false
    private var isPaused = false
    private var identifier = 0
    private static var nextIdentifier = 0
    private var isLooping = false
    private var isSuspended = false
    private var resumesAfterSuspension = false
    private var pendingCompletion: Bool?

    private var spectrumInterval = 0
    private var spectrumBands = 10
    private var spectrumHold = 500
    private var spectrumSkipBusy = false
    private var spectrumTask: Task<Void, Never>?
    private var spectrumCompletionTask: Task<Void, Never>?
    private var spectrumGeneration = UUID()
    private let makeSpectrumWorker: (@Sendable () -> any SoundSpectrumAnalyzing)?
    private var spectrumWorker: (any SoundSpectrumAnalyzing)?

    init(url: URL, makeSpectrumWorker: (@Sendable () -> any SoundSpectrumAnalyzing)?) {
        self.url = url
        self.makeSpectrumWorker = makeSpectrumWorker
    }

    deinit {
        if let artworkDirectory {
            try? FileManager.default.removeItem(at: artworkDirectory)
        }
    }

    private var spectrumEnvelope = SoundSpectrumEnvelope()
    private var lastSpectrumPosition = 0

    func setSuspended(_ suspended: Bool) {
        guard suspended != isSuspended else { return }
        isSuspended = suspended
        if suspended {
            resumesAfterSuspension = audioPlayer?.isPlaying == true
            audioPlayer?.pause()
            spectrumTask?.cancel()
            spectrumTask = nil
            spectrumGeneration = UUID()
        } else if let completion = pendingCompletion {
            pendingCompletion = nil
            resumesAfterSuspension = false
            handlePlaybackFinished(successfully: completion)
        } else {
            if resumesAfterSuspension, !isPaused {
                audioPlayer?.play()
            }
            resumesAfterSuspension = false
            updateSpectrumTimer()
        }
    }

    func discard() {
        let wasAnalyzing = isAnalyzing
        spectrumTask?.cancel()
        spectrumTask = nil
        spectrumCompletionTask?.cancel()
        spectrumCompletionTask = nil
        spectrumGeneration = UUID()
        spectrumWorker = nil
        spectrumEnvelope = .init()
        spectrumInterval = 0
        spectrumBands = 10
        spectrumHold = 500
        spectrumSkipBusy = false
        lastSpectrumPosition = 0
        audioPlayer?.stop()
        audioPlayer = nil
        loadedFile = nil
        metadata = nil
        artworkURL = nil
        if let artworkDirectory {
            try? FileManager.default.removeItem(at: artworkDirectory)
        }
        artworkDirectory = nil
        hasStartedPlayback = false
        isPaused = false
        isLooping = false
        resumesAfterSuspension = false
        pendingCompletion = nil
        if wasAnalyzing {
            onSpectrumEnd?()
        }
    }

    func play(_ file: String, loop: Bool, options: [String]) async throws {
        let player = try audioPlayer ?? makeAudioPlayer(file: file)
        loadedFile = file
        apply(options: options, to: player)
        player.prepareToPlay()
        if isSuspended {
            resumesAfterSuspension = true
        } else if !player.play() {
            return
        }
        hasStartedPlayback = true
        isPaused = false
        isLooping = loop
        updateSpectrumTimer()
        await loadMetadata()
    }

    func load(_ file: String, options: [String]) async throws {
        let player = try makeAudioPlayer(file: file)
        apply(options: options, to: player)
        player.prepareToPlay()
        await loadMetadata()
    }

    func setOptions(_ options: [String]) async {
        guard let audioPlayer else { return }
        let wasEnabled = spectrumInterval > 0
        let zero = spectrumZeroReferences()
        apply(options: options, to: audioPlayer)
        updateSpectrumTimer()
        if wasEnabled, spectrumInterval == 0 {
            spectrumEnvelope = .init()
            onSpectrumEnd?()
            if let zero {
                await onSpectrum?(zero)
            }
        }
    }

    func pause() {
        guard hasStartedPlayback, !isPaused else { return }
        audioPlayer?.pause()
        spectrumTask?.cancel()
        spectrumTask = nil
        spectrumGeneration = UUID()
        isPaused = true
    }

    func resume() {
        guard isPaused else { return }
        if isSuspended {
            resumesAfterSuspension = true
        } else if audioPlayer?.play() != true {
            return
        }
        isPaused = false
        updateSpectrumTimer()
    }

    func stop() -> [Int: String]? {
        let zero = spectrumZeroReferences()
        discard()
        return zero
    }

    private func makeAudioPlayer(file: String) throws -> SoundAudioSource {
        let player: SoundAudioSource
        do {
            player = try SoundAudioSource(contentsOf: url)
        } catch {
            onError?(file, error)
            throw error
        }
        discard()
        configureCallbacks(player)
        audioPlayer = player
        loadedFile = file
        Self.nextIdentifier += 1
        identifier = Self.nextIdentifier
        requestedVolume = 1
        return player
    }

    private func configureCallbacks(_ player: SoundAudioSource) {
        player.isMuted = isMuted
        player.onFinished = { [weak self, weak player] in
            guard let self, let player, audioPlayer === player else { return }
            handlePlaybackFinished(successfully: true)
        }
        player.onFailure = { [weak self, weak player] error in
            guard let self, let player, audioPlayer === player, let loadedFile else { return }
            discard()
            onError?(loadedFile, error)
        }
    }

    func handlePlaybackFinished(successfully flag: Bool) {
        guard let loadedFile else { return }
        if isSuspended {
            pendingCompletion = flag
            return
        }
        switch SakuraScriptSoundPlayer.completionAction(isLooping: isLooping, successfully: flag) {
        case .loop:
            guard let audioPlayer else { return }
            onLoop?(loadedFile)
            audioPlayer.currentTime = 0
            audioPlayer.prepareToPlay()
            audioPlayer.play()
            updateSpectrumTimer()
            return
        case .stop, .error:
            let zero = spectrumZeroReferences()
            let successfully = flag
            discard()
            let generation = spectrumGeneration
            if let zero {
                spectrumCompletionTask = Task { [weak self] in
                    guard let self else { return }
                    await onSpectrum?(zero)
                    guard generation == spectrumGeneration else { return }
                    if successfully {
                        onStop?(loadedFile, "end")
                    } else {
                        onError?(loadedFile, CocoaError(.fileReadCorruptFile))
                    }
                }
            } else if successfully {
                onStop?(loadedFile, "end")
            } else {
                onError?(loadedFile, CocoaError(.fileReadCorruptFile))
            }
        }
    }

    private func apply(options: [String], to player: SoundAudioSource) {
        var equalizer = player.settings
        for option in options {
            equalizer.apply(option)
            let parts = option.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            switch parts[0].lowercased() {
            case "--spectrum":
                if let value = Int(parts[1]) {
                    spectrumInterval = value == 0 ? 0 : min(1000, max(20, value))
                }
            case "--spectrum-bands":
                if let value = Int(parts[1]) {
                    spectrumBands = [0, 5, 10, 15, 31].min(by: { abs(Double($0) - Double(value)) < abs(Double($1) - Double(value)) }) ?? 10
                }
            case "--spectrum-skipbusy":
                switch parts[1].lowercased() {
                case "true", "on", "1": spectrumSkipBusy = true
                case "false", "off", "0": spectrumSkipBusy = false
                default: break
                }
            case "--spectrum-hold":
                if let value = Int(parts[1]) {
                    spectrumHold = min(10000, max(0, value))
                }
            case "--volume":
                if let value = Float(parts[1]) {
                    requestedVolume = min(1, max(0, value / 100))
                }
            case "--balance":
                if let value = Float(parts[1]) {
                    player.pan = min(1, max(-1, value / 100))
                }
            case "--rate":
                if let value = Float(parts[1]) {
                    player.enableRate = true
                    player.rate = min(2, max(0.5, value / 100))
                }
            case "--seektime":
                if let seconds = Self.seekTime(parts[1], duration: player.duration, currentTime: player.currentTime) {
                    player.currentTime = seconds
                }
            default:
                continue
            }
        }
        player.applyProcessing(equalizer, volume: requestedVolume)
        player.isMuted = isMuted
    }

    private func updateSpectrumTimer() {
        spectrumTask?.cancel()
        spectrumTask = nil
        spectrumGeneration = UUID()
        audioPlayer?.capturesSpectrum = spectrumInterval > 0
        guard spectrumInterval > 0, hasStartedPlayback, !isPaused, !isSuspended, isLoaded else { return }
        if spectrumWorker == nil {
            if let makeSpectrumWorker {
                spectrumWorker = makeSpectrumWorker()
            } else if let audioPlayer {
                spectrumWorker = SoundSpectrumWorker(samples: audioPlayer.spectrumSamples)
            }
        }
        let generation = spectrumGeneration
        let interval = Duration.milliseconds(spectrumInterval)
        spectrumTask = Task { [weak self] in
            var deadline = ContinuousClock.now + interval
            while !Task.isCancelled {
                do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
                guard let self, generation == spectrumGeneration else { return }
                if !isSuspended, audioPlayer?.isPlaying == true {
                    await emitSpectrum(generation: generation)
                }
                deadline += interval
                // Do not accumulate requests if a SHIORI is slower than its requested cadence.
                if deadline < .now {
                    deadline = .now + interval
                }
            }
        }
    }

    private func emitSpectrum(generation: UUID) async {
        guard !spectrumSkipBusy || isScriptBusy?() != true else { return }
        guard let audioPlayer, let loadedFile, let spectrumWorker else { return }
        let position = audioPlayer.currentTime
        let bands = spectrumBands
        let frame = try? await spectrumWorker.analyze(url: url, position: position, bands: bands)
        // An actor hop can overlap pause, seek, reload, stop or a new sound.
        guard !Task.isCancelled, generation == spectrumGeneration,
              self.audioPlayer === audioPlayer, !isPaused, !isSuspended, audioPlayer.isPlaying else { return }
        guard !spectrumSkipBusy || isScriptBusy?() != true else { return }
        let channels = frame?.channels ?? max(1, min(8, audioPlayer.numberOfChannels))
        let values = frame?.levels ?? [Double](repeating: 0, count: channels + bands)
        let result = spectrumEnvelope.update(values, at: ProcessInfo.processInfo.systemUptime, hold: Double(spectrumHold) / 1000)
        lastSpectrumPosition = Int(position * 1000)
        await onSpectrum?(spectrumReferences(file: loadedFile, channels: channels, levels: result.levels, peaks: result.peaks))
    }

    private func spectrumZeroReferences() -> [Int: String]? {
        guard spectrumInterval > 0 || spectrumTask != nil, let loadedFile else { return nil }
        let channels = max(1, min(8, audioPlayer?.numberOfChannels ?? 1))
        let zeros = [Int](repeating: 0, count: channels + spectrumBands)
        return spectrumReferences(file: loadedFile, channels: channels, levels: zeros, peaks: zeros)
    }

    private func spectrumReferences(file: String, channels: Int, levels: [Int], peaks: [Int]) -> [Int: String] {
        func joined(_ values: ArraySlice<Int>) -> String {
            values.map(String.init).joined(separator: "\u{1}")
        }
        return [0: file, 1: String(spectrumBands), 2: joined(levels.prefix(channels)), 3: joined(peaks.prefix(channels)),
                4: joined(levels.dropFirst(channels)), 5: joined(peaks.dropFirst(channels)), 6: String(lastSpectrumPosition)]
    }

    func propertyValue(for field: String) -> String? {
        guard let player = audioPlayer else { return nil }
        switch field {
        case "name": return loadedFile
        case "path": return url.path
        case "id": return String(identifier)
        case "position": return String(Int(player.currentTime * 1000))
        case "duration": return String(Int(player.duration * 1000))
        case "playing": return hasStartedPlayback ? "1" : "0"
        case "pause": return isPaused ? "1" : "0"
        case "loop": return isLooping ? "1" : "0"
        case "preload": return hasStartedPlayback ? "0" : "1"
        case "error": return ""
        case "meta.artwork": return artworkPath()
        case _ where field.hasPrefix("meta."): return metadata?.tags[String(field.dropFirst(5))]
        default: return nil
        }
    }

    private func loadMetadata() async {
        guard metadata == nil else { return }
        let loadingID = identifier
        let result = await MacOSMediaInfoReader.soundMetadata(url)
        guard identifier == loadingID, isLoaded else { return }
        metadata = result
    }

    private func artworkPath() -> String? {
        if let artworkURL {
            return artworkURL.path
        }
        guard let bytes = metadata?.artwork,
              let image = CGImageSourceCreateWithData(bytes as CFData, nil),
              let identifier = CGImageSourceGetType(image), let type = UTType(identifier as String),
              let suffix = type.preferredFilenameExtension,
              CGImageSourceCopyPropertiesAtIndex(image, 0, nil) != nil
        else { return nil }
        let directory = FileManager.default.temporaryDirectory.appending(path: "utatane-artwork-\(UUID())", directoryHint: .isDirectory)
        let url = directory.appending(path: "cover").appendingPathExtension(suffix)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            try bytes.write(to: url, options: .atomic)
            artworkDirectory = directory
            artworkURL = url
            return url.path
        } catch {
            try? FileManager.default.removeItem(at: directory)
            return nil
        }
    }

    static func seekTime(_ source: String, duration: TimeInterval, currentTime: TimeInterval) -> TimeInterval? {
        let relative = source.hasPrefix("@")
        var text = source.dropFirst(relative ? 1 : 0)
        let negative = text.first == "-"
        if relative, negative || text.first == "+" {
            text = text.dropFirst()
        }
        func number(_ field: Substring) -> Double? {
            guard !field.isEmpty, field.utf8.allSatisfy({ (48 ... 57).contains($0) }) else { return nil }
            return Double(field)
        }
        let fields = text.split(separator: ":", omittingEmptySubsequences: false)
        guard let last = fields.last, fields.count <= 3 else { return nil }
        var seconds = 0.0
        if fields.count == 1 {
            guard let milliseconds = number(last) else { return nil }
            seconds = milliseconds / 1000
        } else {
            for field in fields.dropLast() {
                guard let component = number(field) else { return nil }
                seconds = seconds * 60 + component
            }
            let parts = last.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count <= 2, let whole = number(parts[0]) else { return nil }
            seconds = seconds * 60 + whole
            if parts.count == 2 {
                guard number(parts[1]) != nil, let fraction = Double("0." + parts[1].prefix(3)) else { return nil }
                seconds += fraction
            }
        }
        guard seconds.isFinite else { return nil }
        return min(duration, max(0, (relative ? currentTime : 0) + (negative ? -seconds : seconds)))
    }
}
