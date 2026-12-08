import AppKit
import Testing
@testable import UtatanePlatformMacOS
import UtataneSakuraScript
import UtataneShell

struct BalloonBlockFrameTests {
    @Test
    func `a frame resolves odd runs from the next cursor and clips the final block`() throws {
        let script = #"\_l[0,0]\f[color,255,0,0]█\_l[3,0]\f[color,0,255,0]█\_l[0,3]\f[color,0,0,255]██\_q"#
        let tokens = SakuraScriptParser().parse(script)
        let frame = try #require(BalloonBlockFrame.read(tokens))
        let image = try #require(frame.makeImage(fitting: CGSize(width: 9, height: 6)))
        #expect(frame.tokenCount == tokens.count)
        #expect(image.pixels.width == 3)
        #expect(image.pixels.height == 2)
        #expect(image.size == CGSize(width: 9, height: 6))
    }

    @Test
    func `ordinary or incomplete content remains available to the normal player`() throws {
        let parser = SakuraScriptParser()
        #expect(BalloonBlockFrame.read(parser.parse(#"\_l[0,0]\f[color,0,0,0]文字\_q"#)) == nil)
        #expect(BalloonBlockFrame.read(parser.parse(#"\_l[0,0]\f[color,0,0,0]█"#)) == nil)
        let tokens = parser.parse(#"\_l[0,0]\f[color,0,0,0]█\_l[0,3]████\_q"#)
        let frame = try #require(BalloonBlockFrame.read(tokens))
        #expect(frame.makeImage(fitting: CGSize(width: 24, height: 6)) == nil)
    }

    @Test @MainActor
    func `the balloon displays the latest frame and clears it before dialogue`() async throws {
        let (defaults, positionStore) = makePositionStore()
        defer { defaults.removePersistentDomain(forName: defaultsSuiteName(defaults)) }
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try makePNG(width: 32, height: 24).write(to: directory.appending(path: "balloons0.png"))
        try makePNG(width: 20, height: 20).write(to: directory.appending(path: "surface0.png"))
        let surfaces = SurfaceWindowController(positionStore: positionStore)
        try surfaces.show(shell: ShellDefinition(directory: directory, surfaces: [:]), scope: 0, surfaceID: 0)
        let balloons = BalloonWindowController(positionStore: positionStore)
        let player = SakuraScriptPlayer(surfaceWindowController: surfaces, balloonWindowController: balloons)
        defer { player.cancel(); balloons.hideAll(); surfaces.hideAll() }
        let balloon = makeBalloon(directory: directory)
        let first = #"\![enter,nouserbreakmode]\0\b[0]\_q\c\_l[0,0]\f[color,255,255,0]██\_l[0,3]██\_q"#
        let second = #"\0\b[0]\_q\c\_l[0,0]\f[color,255,0,0]█\_l[3,0]\f[color,0,255,0]█\_l[0,3]\f[color,0,0,255]██\_q\x\e"#
        player.play(.init(rawValue: first + second), balloon: balloon, characterDelayMilliseconds: 0)
        try await requireEventually {
            player.executionStatus.contains("nouserbreak") && balloons.hasBlockFrame(style: 0, scope: 0)
        }
        let imagePath = directory.appending(path: "balloon0.png")
        #expect(try balloons.dumpBalloonImage(to: directory, scope: 0) == 1)
        let image = try #require(NSBitmapImageRep(data: Data(contentsOf: imagePath)))
        #expect(try color(in: image, x: 5, y: 5).redComponent > 0.85)
        #expect(try color(in: image, x: 8, y: 5).greenComponent > 0.85)
        #expect(try color(in: image, x: 5, y: 8).blueComponent > 0.85)

        let pause = SakuraScript(rawValue: #"\![leave,nouserbreakmode]\0\c説明\e"#)
        player.play(pause, balloon: balloon, characterDelayMilliseconds: 0, policy: .externalMessage)
        #expect(balloons.hasBlockFrame(style: 0, scope: 0))
        #expect(player.executionStatus.contains("nouserbreak"))
        await player.playAndWait(pause, balloon: balloon, characterDelayMilliseconds: 0)
        #expect(balloons.displayedText(for: 0) == "説明")
        #expect(!balloons.hasBlockFrame(style: 0, scope: 0))
    }

    private func color(in image: NSBitmapImageRep, x: Int, y: Int) throws -> NSColor {
        try #require(image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
    }
}
