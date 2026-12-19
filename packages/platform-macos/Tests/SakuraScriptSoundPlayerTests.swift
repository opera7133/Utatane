import Foundation
import Testing
import UtataneCore
@testable import UtatanePlatformMacOS

private func silentSoundWave(milliseconds: UInt32) -> Data {
    let byteCount = milliseconds * 16
    var wave = Data()
    func text(_ value: String) {
        wave.append(contentsOf: value.utf8)
    }
    func integer(_ value: UInt32, bytes: Int) {
        for offset in 0 ..< bytes {
            wave.append(UInt8(truncatingIfNeeded: value >> (8 * offset)))
        }
    }
    text("RIFF"); integer(36 + byteCount, bytes: 4); text("WAVEfmt ")
    integer(16, bytes: 4); integer(1, bytes: 2); integer(1, bytes: 2)
    integer(8000, bytes: 4); integer(16000, bytes: 4); integer(2, bytes: 2); integer(16, bytes: 2)
    text("data"); integer(byteCount, bytes: 4)
    wave.append(Data(repeating: 0, count: Int(byteCount)))
    return wave
}

@Test @MainActor func `sound loads selected external audio and Windows separated paths`() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let master = root.appending(path: "ghost/master")
    try FileManager.default.createDirectory(at: master, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let wave = silentSoundWave(milliseconds: 100)
    let external = root.appending(path: "外部 ソング.wav")
    try wave.write(to: external)
    try wave.write(to: master.appending(path: "bundled.wav"))
    let player = SakuraScriptSoundPlayer()
    player.resourceBaseDirectory = master
    defer { player.discard() }
    var stopped: [String] = []
    var errors: [String] = []
    player.onStop = { file, _ in stopped.append(file) }
    player.onError = { file, _ in errors.append(file) }
    let paths = ["bundled.wav", external.path, external.path.replacingOccurrences(of: "/", with: "\\")]
    for path in paths {
        try await player.execute(.load(file: path, options: []))
        #expect(player.propertyValue(for: "currentghost.sound.index(0).name") == path)
        #expect(player.propertyValue(for: "currentghost.sound(\(path)).duration") == "100")
        #expect(player.propertyValue(for: "currentghost.sound.index(1).name") == nil)
        try await player.execute(.stop)
    }
    #expect(errors.isEmpty)
    #expect(stopped.isEmpty)
    try await player.execute(.load(file: "../../外部 ソング.wav", options: []))
    #expect(errors == ["../../外部 ソング.wav"])

    // Force mute independently of ghost options, including subsequent changes.
    player.isMuted = true
    try await player.execute(.play(file: external.path, loop: true, options: ["--volume=100"]))
    #expect(player.outputVolume == 0)
    #expect(player.propertyValue(for: "currentghost.sound.count") == "1")
    #expect(player.propertyValue(for: "currentghost.sound.index(0).playing") == "1")
    try await player.execute(.option(file: nil, options: ["--volume=100", "--seektime=50"]))
    #expect(player.outputVolume == 0)
    try await player.execute(.pause)
    #expect(player.propertyValue(for: "currentghost.sound.index(0).pause") == "1")
    #expect(player.propertyValue(for: "currentghost.sound.index(0).playing") == "1")
    #expect(Int(player.propertyValue(for: "currentghost.sound.index(0).position") ?? "") ?? 0 >= 50)
    try await player.execute(.resume)
    #expect(player.outputVolume == 0)
    try await player.execute(.stop)
    #expect(stopped.isEmpty)
    #expect(player.propertyValue(for: "currentghost.sound.count") == "0")
    try await player.execute(.load(file: external.path, options: []))
    var countOnCompletion: String?
    player.onStop = { file, reason in
        stopped.append(file)
        #expect(reason == "end")
        countOnCompletion = player.propertyValue(for: "currentghost.sound.count")
    }
    player.handlePlaybackFinished(successfully: true)
    #expect(stopped == [external.path])
    #expect(countOnCompletion == "0")
}

@Test @MainActor func `sound effects and looping music play independently`() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "sound-mix-\(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let music = "music.wav"
    let effect = "effect.wav"
    try silentSoundWave(milliseconds: 5000).write(to: root.appending(path: music))
    try silentSoundWave(milliseconds: 5000).write(to: root.appending(path: effect))
    let player = SakuraScriptSoundPlayer()
    player.resourceBaseDirectory = root
    player.isMuted = true
    defer { player.discard() }
    var stopped: [String] = []
    player.onStop = { file, _ in stopped.append(file) }

    try await player.execute(.load(file: music, options: ["--volume=30"]))
    try await player.execute(.play(file: music, loop: true, options: []))
    let musicID = try #require(player.propertyValue(for: "currentghost.sound(music.wav).id"))
    try await player.execute(.load(file: effect, options: []))
    #expect(player.propertyValue(for: "currentghost.sound.index(0).preload") == "1")
    #expect(player.propertyValue(for: "currentghost.sound.index(1).id") == musicID)
    try await player.execute(.play(file: effect, loop: false, options: []))
    #expect(player.propertyValue(for: "currentghost.sound.count") == "2")
    #expect(player.propertyValue(for: "currentghost.sound(effect.wav).playing") == "1")
    #expect(player.propertyValue(for: "currentghost.sound(music.wav).playing") == "1")

    try await player.execute(.pause(file: #".\effect.wav"#))
    #expect(player.propertyValue(for: "currentghost.sound(effect.wav).pause") == "1")
    #expect(player.propertyValue(for: "currentghost.sound(music.wav).pause") == "0")
    try await player.execute(.resume(file: effect))
    #expect(player.propertyValue(for: "currentghost.sound(effect.wav).pause") == "0")
    player.handlePlaybackFinished(successfully: true)
    try await player.execute(.wait)
    #expect(stopped == [effect])
    #expect(player.propertyValue(for: "currentghost.sound.index(0).id") == musicID)
    #expect(player.propertyValue(for: "currentghost.sound(music.wav).loop") == "1")

    try await player.execute(.play(file: effect, loop: false, options: []))
    try await player.execute(.stop(file: music))
    #expect(player.propertyValue(for: "currentghost.sound.count") == "1")
    #expect(player.propertyValue(for: "currentghost.sound(effect.wav).playing") == "1")
    try await player.execute(.stop)
    #expect(player.propertyValue(for: "currentghost.sound.count") == "0")
}

@Test @MainActor func `sound completion distinguishes loop stop and error`() {
    #expect(SakuraScriptSoundPlayer.completionAction(isLooping: true, successfully: true) == .loop)
    #expect(SakuraScriptSoundPlayer.completionAction(isLooping: false, successfully: true) == .stop)
    #expect(SakuraScriptSoundPlayer.completionAction(isLooping: true, successfully: false) == .error)
}

@Test @MainActor func `sound property writes`() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try silentSoundWave(milliseconds: 5000).write(to: root.appending(path: "a.wav"))
    let player = SakuraScriptSoundPlayer()
    player.resourceBaseDirectory = root
    player.isMuted = true
    defer { player.discard() }
    try await player.execute(.load(file: "a.wav", options: []))
    _ = try player.setProperty("1", for: "currentghost.sound.index(0).playing")
    try await requireEventually { player.propertyValue(for: "currentghost.sound(a.wav).playing") == "1" }
    _ = try player.setProperty("1", for: "currentghost.sound(a.wav).pause")
    try await requireEventually { player.propertyValue(for: "currentghost.sound.index(0).pause") == "1" }
    for invalid in ["1::2", "@", ":1", "1:", "1:bad:2", "1.5", "0:01:2.3.4", "-1"] {
        #expect(throws: PropertySystemError.self) {
            try player.setProperty(invalid, for: "currentghost.sound(a.wav).position")
        }
    }
    _ = try player.setProperty("0:02.0009", for: "currentghost.sound(a.wav).position")
    try await requireEventually { player.propertyValue(for: "currentghost.sound.index(0).position") == "2000" }
    _ = try player.setProperty("@-500", for: "currentghost.sound(a.wav).position")
    try await requireEventually { player.propertyValue(for: "currentghost.sound.index(0).position") == "1500" }
    _ = try player.setProperty("0", for: "currentghost.sound(a.wav).playing")
    try await requireEventually { player.propertyValue(for: "currentghost.sound.count") == "0" }
}
