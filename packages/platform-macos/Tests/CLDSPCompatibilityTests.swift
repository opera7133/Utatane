import AppKit
import Testing
import UtataneCore
import UtataneModuleHost
import UtataneNativeSaori
@testable import UtatanePlatformMacOS
import UtataneRuntime
import UtataneSakuraScript
import UtataneShell
import UtataneShiori

@MainActor
private final class CLDSPClockTestState {
    var tick = 0
    var completions = 0
    var internalEvent: ((InternalSaoriEvent) -> Void)?
    var metadataCompletions = 0
    var lastPropertyValues: [String: String] = [:]
}

@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["UTATANE_CLDSP_GHOST_PATH"] != nil
        && ProcessInfo.processInfo.environment["UTATANE_KAWARI_MODULE"] != nil
        && ProcessInfo.processInfo.environment["UTATANE_NATIVE_SHIORI_HOST"] != nil))
func `native CLDSP aligns panels updates clock and renders imported and dropped tracks`() async throws {
    let environment = ProcessInfo.processInfo.environment
    let source = try URL(filePath: #require(environment["UTATANE_CLDSP_GHOST_PATH"]))
    let moduleURL = try URL(filePath: #require(environment["UTATANE_KAWARI_MODULE"]))
    if environment["UTATANE_TEST_SHARED_KAWARI"] == "1" {
        let resolved = try UtataneModuleResolver(environment: [:]).moduleURL(
            for: .kawari, masterDirectoryURL: source.appending(path: "ghost/master")
        )
        #expect(resolved?.standardizedFileURL == moduleURL.standardizedFileURL)
    }
    let root = FileManager.default.temporaryDirectory.appending(path: "CLDSP-test-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.copyItem(at: source, to: root)
    let master = root.appending(path: "ghost/master")
    for name in ["savedata_main.txt", "savedata_stocker.txt"] {
        try? FileManager.default.removeItem(at: master.appending(path: name))
    }
    if environment["UTATANE_TEST_NAOJ_LIVE"] == "1" {
        for name in ["naoj_sun_2026_10.txt", "naoj_moon_2026_10.txt"] {
            try? FileManager.default.removeItem(at: master.appending(path: "var/" + name))
        }
    }
    let dictionary = try String(contentsOf: master.appending(path: "kawari_main.txt"), encoding: .shiftJIS)
    let usesSpectrum = dictionary.contains("OnSoundSpectrum :")
    let usesDirectProperties = dictionary.contains(#"set year $(getproperty "system.year""#)
    let config = try FileHandle(forWritingTo: master.appending(path: "kawarirc.kis"))
    try config.seekToEnd()
    try config.write(contentsOf: #require("""

    OnUtataneTestPlayLast : $(set mode_shuffle 0; set track $[ $(size playlist.p)-1 ]; entry サウンド手動再生;)
    OnUtataneTestPlaybackState : ${playing}|$confirm[2]|${tc.i}|${tc.p}
    OnUtataneTestMetadata : $(set @testid $[ $(size playlist.p)-1 ]; echo $playlist.t[${@testid}] "|" $playlist.l[${@testid}];)
    OnUtataneTestEnableSpectrum : $(set spectrum_mode 1; set fullmode_sw 1;)
    OnUtataneTestTiming : ${tc.i}|${tc.is}|${tc.p}|${rate}
    OnUtataneTestAlmanac : ${sunrise.t}|${sunset.t}|${moonrise.t}|${moonset.t}|${moonphase.a}
    """.data(using: .shiftJIS)))
    try config.close()
    let clock = CLDSPClockTestState()
    let session = try NativeShioriSession(
        directoryURL: master,
        moduleURL: moduleURL,
        saoriRootURL: environment["UTATANE_TEST_SAORI_ROOT"].map { URL(filePath: $0) },
        onInternalSaoriEvent: { event in Task { @MainActor in clock.internalEvent?(event) } },
        internalSaoriMediaReader: MacOSMediaInfoReader()
    )
    var propertyReader: NativeShioriPropertyReader?
    @MainActor func request(_ id: String, _ references: [Int: String] = [:], method: String = "GET") async throws -> SakuraScript? {
        let event: GhostEvent = method == "NOTIFY"
            ? .notification(id: id, references: references)
            : .shiori(id: id, references: references)
        let request = GhostEventShioriAdapter().request(for: event)
        let response = try await ShioriMessageParser.parseResponse(session.requestAsync(request.serialized(), propertyReader: propertyReader))
        guard var value = response.value, !value.isEmpty else { return nil }
        // Newer dictionaries prefix even the plain-text test probes with a balloon continuation command.
        if id.hasPrefix("OnUtataneTest"), value.hasPrefix(#"\C"#) {
            value.removeFirst(2)
        }
        return SakuraScript(rawValue: value)
    }
    let (defaults, positions) = makePositionStore()
    defer { defaults.removePersistentDomain(forName: defaultsSuiteName(defaults)) }
    let surfaces = SurfaceWindowController(positionStore: positions)
    surfaces.setPlacement(locksToDesktopBottom: false, keepsOnScreen: false)
    let shell = try ShellLoader().load(from: root.appending(path: "shell/master"))
    try surfaces.show(shell: shell, defaultSurfaceIDs: [0: 0, 1: 1, 2: 2, 3: 5, 4: 21, 5: 21])
    let balloons = BalloonWindowController(positionStore: positions)
    let player = SakuraScriptPlayer(surfaceWindowController: surfaces, balloonWindowController: balloons)
    player.isSoundMuted = true
    player.configure(resourceBaseDirectory: master)
    defer {
        player.configure(environmentVariables: [:])
        player.cancel(); player.discardSoundPlayback(); surfaces.hideAll()
        player.onGetProperties = nil
        player.onEmbeddedEvent = nil
        player.onEmbeddedNotification = nil
    }
    let balloon = makeBalloon(directory: root)
    var reloads = 0
    player.onContentAction = { action in
        guard action == .reloadShell else { return }
        do {
            try player.reloadShell(ShellLoader().load(from: root.appending(path: "shell/master")),
                                   defaultSurfaceIDs: [0: 0, 1: 1, 2: 2, 3: 5, 4: 21, 5: 21])
            reloads += 1
        } catch { Issue.record(error) }
    }
    var confirmations = 0
    player.onEmbeddedNotification = { id, arguments in
        if id.hasPrefix("OnScriptConfirm") {
            confirmations += 1
        }
        _ = try? await request(id, Dictionary(uniqueKeysWithValues: arguments.enumerated().map { ($0.offset, $0.element) }), method: "NOTIFY")
    }
    player.onEmbeddedEvent = { id, arguments in
        try? await request(id, Dictionary(uniqueKeysWithValues: arguments.enumerated().map { ($0.offset, $0.element) }))
    }
    _ = try await request("hwnd", [0: surfaces.windowNumbers.map(String.init).joined(separator: "\u{1}")], method: "NOTIFY")
    let startup = try #require(try await request("OnBoot"))
    await player.playAndWait(startup, balloon: balloon, characterDelayMilliseconds: 0)
    let main = try #require(surfaces.windowFrame(for: 0))
    for scope in [1, 2, 3] {
        #expect(surfaces.windowFrame(for: scope)?.minX == main.minX)
        #expect(surfaces.windowFrame(for: scope)?.maxY == main.maxY)
    }
    clock.internalEvent = { event in
        Task { @MainActor in
            guard event.isCurrent else { return }
            do {
                if let script = try await request(event.id, event.references) {
                    player.play(script, balloon: balloon, context: .init(eventID: event.id))
                }
                clock.metadataCompletions += 1
            } catch { Issue.record(error) }
        }
    }
    defer { clock.internalEvent = nil }
    let propertySystem = PropertySystem(configuration: .init(basewareName: "Utatane", basewareVersion: "test"))
    @MainActor func storedProperties() async {
        var snapshot = MacOSPropertySnapshot.values()
        for (key, value) in ["system.year": "2026", "system.month": usesDirectProperties ? "11" : "10",
                             "system.day": usesDirectProperties ? "13" : "19", "system.dayofweek": "1",
                             "system.hour": "14", "system.minute": "23", "system.second": String(clock.tick)]
        {
            snapshot[key] = value
        }
        await propertySystem.register(values: snapshot)
    }
    propertyReader = { property in
        await storedProperties()
        let stored = try? await propertySystem.value(for: property)
        let value = player.runtimePropertyValue(for: property) ?? stored
        clock.lastPropertyValues[property] = value
        return value
    }
    player.onGetProperties = { event, properties in
        #expect(event == (usesSpectrum ? "OnMainDispRefresh" : "OnMainSyncMaster"))
        await storedProperties()
        let stored = await propertySystem.values(for: properties)
        let values = properties.enumerated().map { index, property in
            player.runtimePropertyValue(for: property) ?? stored[index]
        }
        clock.lastPropertyValues = Dictionary(uniqueKeysWithValues: properties.enumerated().map { ($0.element, values[$0.offset]) })
        #expect(values.prefix(10).allSatisfy { !$0.isEmpty })
        #expect(values[7 ... 8].allSatisfy { (0 ... 100).contains(Int($0) ?? -1) })
        #expect(UInt64(values[9]) != nil)
        clock.completions += 1
        return try? await request(event, Dictionary(uniqueKeysWithValues: values.enumerated().map { ($0.offset, $0.element) }))
    }
    var httpCompletions: Set<String> = []
    var httpTasks: [Task<Void, Never>] = []
    if environment["UTATANE_TEST_NAOJ_LIVE"] == "1" {
        player.onHTTP = { command in
            let task = Task { @MainActor in
                do {
                    #expect(URL(string: command.url)?.host == "eco.mtk.nao.ac.jp")
                    var prepared = try SakuraScriptHTTPRequestBuilder.prepare(command, masterDirectory: master, allowedRoots: [root]).request
                    prepared.timeoutInterval = 20
                    let destination = try #require(SakuraScriptHTTPRequestBuilder.destination(command, masterDirectory: master, invocationID: UUID()))
                    let transfer = try await HTTPTransferClient.perform(prepared, outputFileURL: destination)
                    let status = try #require((transfer.response as? HTTPURLResponse)?.statusCode)
                    #expect(status == 200)
                    let event = SHIORIEventFactory.executeHTTPComplete(eventID: command.eventID ?? "", method: command.method,
                                                                       url: command.url, result: destination.path, statusCode: String(status), cookie: "", headers: "")
                    if case let .shiori(id, references) = event {
                        _ = try await request(id, references)
                        httpCompletions.insert(id)
                    }
                } catch { Issue.record(error) }
            }
            httpTasks.append(task)
            return nil
        }
    }
    defer { httpTasks.forEach { $0.cancel() }; player.onHTTP = nil }
    var spectrumFrames = 0
    var spectrumTimings: [String] = []
    var nonzeroSpectrum = false
    player.onSoundSpectrum = { references in
        let started = ProcessInfo.processInfo.systemUptime
        spectrumFrames += 1
        nonzeroSpectrum = nonzeroSpectrum || (references[4]?.split(separator: "\u{1}").contains { (Int($0) ?? 0) > 0 } == true)
        if let script = try? await request("OnSoundSpectrum", references) {
            guard !Task.isCancelled else { return }
            player.enqueuePeriodic(script, balloon: balloon, eventID: "OnSoundSpectrum")
        }
        spectrumTimings.append("\(references[6] ?? "?"):\(Int((ProcessInfo.processInfo.systemUptime - started) * 1000))")
    }
    defer {
        if let output = environment["UTATANE_TEST_PLAYBACK_METRICS"] {
            try? Data(spectrumTimings.joined(separator: ",").utf8).write(to: URL(filePath: output + ".spectrum"))
        }
    }
    if usesSpectrum {
        _ = try await request("OnUtataneTestEnableSpectrum")
    }
    var previousImage: Data?
    for second in 0 ..< 3 {
        clock.tick = second
        #expect(player.canTalk)
        let script = try #require(try await request("OnSecondChange", [0: "1", 1: "0", 2: "0", 3: "1", 4: "0"]))
        await player.playAndWait(script, balloon: balloon, characterDelayMilliseconds: 0)
        #expect(player.canTalk)
        let image = try #require(surfaces.renderedImage(for: 0)?.tiffRepresentation)
        if let previousImage {
            #expect(image != previousImage)
        }
        previousImage = image
    }
    if let output = environment["UTATANE_TEST_MAIN_PREVIEW"] {
        let data = try #require(surfaces.renderedImage(for: 0)?.tiffRepresentation)
        let image = try #require(NSBitmapImageRep(data: data))
        try #require(image.representation(using: .png, properties: [:])).write(to: URL(filePath: output))
    }
    // Check the actual glyph pixels, not just the dictionary's state or animation IDs.
    let mainData = try #require(surfaces.renderedImage(for: 0)?.tiffRepresentation)
    let mainBitmap = try #require(NSBitmapImageRep(data: mainData))
    func expectDigit(_ digit: Character, x: Int, y: Int) throws {
        let data = try Data(contentsOf: root.appending(path: "shell/master/add_font/n\(digit).png"))
        let glyph = try #require(NSBitmapImageRep(data: data))
        var lit = 0
        for dy in 0 ..< glyph.pixelsHigh {
            for dx in 0 ..< glyph.pixelsWide where (glyph.colorAt(x: dx, y: dy)?.alphaComponent ?? 0) > 0.9 {
                lit += 1
                #expect(mainBitmap.colorAt(x: x + dx, y: y + dy)?.usingColorSpace(.deviceRGB)?.blueComponent ?? 0 > 0.7)
            }
        }
        #expect(lit > 0)
    }
    try expectDigit("1", x: 376, y: 27)
    try expectDigit("4", x: 384, y: 27)
    try expectDigit("2", x: 376, y: 46)
    for (key, x, y) in [("system.cpu.load", 451, 65), ("system.memory.load", 451, 84), ("system.memory.phya", 451, 103)] {
        let digit = try #require(clock.lastPropertyValues[key]?.last)
        try expectDigit(digit, x: x, y: y)
    }
    #expect(clock.completions == (usesDirectProperties ? 0 : 3))
    if usesDirectProperties {
        #expect(clock.lastPropertyValues["system.second"] == "2")
        if FileManager.default.fileExists(atPath: master.appending(path: "var/naoj_sun_2026_11.txt").path) {
            let almanac = try #require(try await request("OnUtataneTestAlmanac"))
            #expect(almanac.rawValue == "614|1636|952|1914|38", "Tokyo 2026-11-13: \(almanac.rawValue)")
        }
    }
    if environment["UTATANE_TEST_NAOJ_LIVE"] == "1" {
        try await requireEventually { httpCompletions.contains("OnGetTimeSun") && httpCompletions.contains("OnGetTimeMoon") }
        if let script = try await request("OnSecondChange", [3: "1"]) {
            await player.playAndWait(script, balloon: balloon, characterDelayMilliseconds: 0)
        }
        let almanac = try #require(try await request("OnUtataneTestAlmanac"))
        #expect(almanac.rawValue == "550|1701|1316|2322|85", "Tokyo 2026-10-19, read by the original dictionary: \(almanac.rawValue)")
    }

    // Register real MP3 data through the original importer, then decode the
    // original playback command without playing music through the speakers.
    let realAudio = environment["UTATANE_TEST_AUDIO_PATH"].map { URL(filePath: $0) }
    let album = root.appending(path: "[2017] アルバム")
    try FileManager.default.createDirectory(at: album, withIntermediateDirectories: true)
    let selected = realAudio ?? album.appending(path: "11. ダンスフロア.mp3")
    let dropped = realAudio ?? album.appending(path: "12. ドロップ.mp3")
    if realAudio == nil {
        for file in [selected, dropped] {
            try FileManager.default.copyItem(at: master.appending(path: "cldsp2.mp3"), to: file)
        }
    }
    let sound = SakuraScriptSoundPlayer()
    sound.isMuted = true
    sound.resourceBaseDirectory = master
    defer { sound.discard() }
    sound.onError = { _, error in Issue.record(error) }
    @MainActor func loadLastTrack(expected: URL) async throws {
        let playback = try #require(try await request("OnUtataneTestPlayLast"))
        let file = try #require(SakuraScriptParser().parse(playback.rawValue).compactMap { token -> String? in
            if case let .sound(.play(file, _, _)) = token {
                return file
            }
            return nil
        }.first)
        #expect(file.replacingOccurrences(of: "\\", with: "/") == expected.path)
        try await sound.execute(.load(file: file, options: []))
        #expect(sound.propertyValue(for: "currentghost.sound.index(0).name") == file)
        #expect(sound.outputVolume == 0)
        try await sound.execute(.stop)
        await player.playAndWait(playback, balloon: balloon, characterDelayMilliseconds: 0)
        let state = try #require(try await request("OnUtataneTestPlaybackState"))
        #expect(state.rawValue.hasPrefix("1|1|"))
    }
    var previousMetadataCompletions = 0
    @MainActor func finishImport() async throws {
        if usesSpectrum, let script = try await request("click.1tag_ready") {
            await player.playAndWait(script, balloon: balloon, characterDelayMilliseconds: 0)
        }
        for _ in 0 ..< 5 {
            if let script = try await request("OnSecondChange", [3: "1"]) {
                await player.playAndWait(script, balloon: balloon, characterDelayMilliseconds: 0)
            }
        }
        if usesSpectrum {
            try await requireEventually { clock.metadataCompletions > previousMetadataCompletions }
            previousMetadataCompletions = clock.metadataCompletions
        }
    }
    let importScript = try #require(try await request("OnPlaylistImport", [0: "open", 1: "OnPlaylistImport", 2: selected.path]))
    await player.playAndWait(importScript, balloon: balloon, characterDelayMilliseconds: 0)
    try await finishImport()
    #expect(reloads >= 1)
    #expect(confirmations >= 1)
    if !usesSpectrum {
        #expect(surfaces.hasAnimation("1001", scope: 1))
    }
    let playlistImage = try #require(surfaces.renderedImage(for: 1)?.tiffRepresentation)
    let playlistBitmap = try #require(NSBitmapImageRep(data: playlistImage))
    // Generated title elements belong inside the playlist, not at the origin.
    #expect(playlistBitmap.colorAt(x: 0, y: 0)?.alphaComponent == 0)
    if let output = environment["UTATANE_TEST_PLAYLIST_PREVIEW"] {
        let image = try #require(surfaces.renderedImage(for: 1)?.tiffRepresentation)
        let bitmap = try #require(NSBitmapImageRep(data: image))
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: URL(filePath: output))
        try Data(contentsOf: root.appending(path: "shell/master/surfaces_0gen.txt"))
            .write(to: URL(filePath: output + ".txt"))
    }
    if usesSpectrum || environment["UTATANE_TEST_SAORI_ROOT"] != nil {
        let metadata = try #require(try await request("OnUtataneTestMetadata"))
        let fields = metadata.rawValue.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        #expect(fields.count == 2)
        #expect(Int(fields.last ?? "0") ?? 0 > 1000)
        if realAudio != nil {
            #expect(fields.first == "ダンスフロアの果実")
        }
    }
    try await loadLastTrack(expected: selected)
    var dropEvents: [String] = []
    let dropResponses = try await FileDropEventRouter.responses(scope: 1, urls: [dropped]) { event in
        guard case let .shiori(id, references) = event else { return nil }
        dropEvents.append(id)
        return try await PersonalityResponse(script: request(id, references))
    }
    #expect(dropEvents == ["OnFileDrop2", "OnFileDropEx"])
    #expect(dropResponses.count == 1)
    for response in dropResponses {
        if let script = response.script {
            await player.playAndWait(script, balloon: balloon, characterDelayMilliseconds: 0)
        }
    }
    try await finishImport()
    #expect(reloads >= 2)
    if !usesSpectrum {
        #expect(surfaces.hasAnimation("1002", scope: 1))
    }
    try await loadLastTrack(expected: dropped)
    let soundID = player.runtimePropertyValue(for: "currentghost.sound.index(0).id")
    for _ in 0 ..< 3 {
        let script = try await request("OnSecondChange", [3: "1"]) ?? SakuraScript(rawValue: "\\e")
        #expect(!SakuraScriptParser().parse(script.rawValue).contains { token in
            if case .sound(.play) = token {
                return true
            }
            return false
        })
        await player.playAndWait(script, balloon: balloon, characterDelayMilliseconds: 0)
    }
    try await requireEventually {
        (Double(player.runtimePropertyValue(for: "currentghost.sound.index(0).position") ?? "") ?? 0) >= 1500
    }
    #expect(player.runtimePropertyValue(for: "currentghost.sound.index(0).id") == soundID)
    let state = try #require(try await request("OnUtataneTestPlaybackState"))
    let fields = state.rawValue.split(separator: "|")
    #expect(fields.count == 4)
    #expect(Int(fields.dropFirst(2).first ?? "0") ?? 0 > 0)
    #expect(Int(fields.last ?? "0") ?? 0 > 0)
    var redrawMilliseconds: [Int] = []
    for second in 2 ... 5 {
        try await requireEventually {
            (Int(player.runtimePropertyValue(for: "currentghost.sound.index(0).position") ?? "") ?? 0) >= second * 1000
        }
        clock.tick = second
        let started = ContinuousClock.now
        let script = try await request("OnSecondChange", [3: "1"]) ?? SakuraScript(rawValue: "\\e")
        await player.playAndWait(script, balloon: balloon, characterDelayMilliseconds: 0)
        let elapsed = started.duration(to: .now).components
        redrawMilliseconds.append(Int(elapsed.seconds * 1000 + elapsed.attoseconds / 1_000_000_000_000_000))
        let timing = try #require(try await request("OnUtataneTestTiming"))
        let counter = try #require(Int(timing.rawValue.split(separator: "|").first ?? ""))
        let position = try #require(Int(player.runtimePropertyValue(for: "currentghost.sound.index(0).position") ?? ""))
        #expect(abs(position - counter * (usesSpectrum ? 10 : 250)) < 750)
        let secondsDigit = 1150 + counter / (usesSpectrum ? 100 : 4) % 10
        // The dictionary can advance while its latest periodic display is still queued.
        try await requireEventually(timeout: .seconds(2)) {
            surfaces.serikoInspectorSnapshots.first { $0.scope == 2 }?.persistentAnimationIDs.contains(secondsDigit) == true
        }
        let animations = try #require(surfaces.serikoInspectorSnapshots.first { $0.scope == 2 }).persistentAnimationIDs
        if usesSpectrum {
            #expect(animations.contains(2107), "Seek bar background must load after asynchronous metadata")
            #expect(animations.contains { (2120 ... 2185).contains($0) }, "Seek position must be rendered")
            #expect(!animations.contains(2108), "Metadata loading indicator must disappear")
        }
        let numbers = surfaces.windowNumbers
        let ordered = NSApplication.shared.orderedWindows.map(\.windowNumber)
        for (front, back) in [(4, 0), (0, 3), (3, 1), (1, 2)] {
            #expect(try #require(ordered.firstIndex(of: numbers[front])) < #require(ordered.firstIndex(of: numbers[back])), "front=\(front) back=\(back) scopes=\(ordered.compactMap { numbers.firstIndex(of: $0) })")
        }
    }
    if let output = environment["UTATANE_TEST_PLAYBACK_METRICS"] {
        try Data(redrawMilliseconds.map(String.init).joined(separator: ",").utf8).write(to: URL(filePath: output))
    }
    #expect(redrawMilliseconds.allSatisfy { $0 < 1000 }, "Per-second updates must finish before the next tick: \(redrawMilliseconds)")
    if usesSpectrum {
        #expect(spectrumFrames >= 30)
        #expect(nonzeroSpectrum)
    }
    if usesSpectrum {
        let stop = try #require(try await request("click.3sound_stop"))
        await player.playAndWait(stop, balloon: balloon, characterDelayMilliseconds: 0)
        #expect(player.runtimePropertyValue(for: "currentghost.sound.count") == "0")
        let panel = try #require(surfaces.serikoInspectorSnapshots.first { $0.scope == 1 })
        #expect(panel.currentAnimationID.map { !(50 ... 180).contains($0) } ?? true,
                "Spectrum decay animations must stop with playback instead of lingering")
    }
    try await session.closeAsync()
}
