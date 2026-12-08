import CoreGraphics
import Testing
import UtataneCore
@testable import UtatanePlatformMacOS

@Test
func `window layout snapshot formats local and global states`() {
    let screens = [CGRect(x: 0, y: 0, width: 100, height: 100)]
    let snapshot = WindowLayoutSnapshot(entries: [
        .init(
            ownerID: "a", characterName: "Emily", scope: 0,
            frame: CGRect(x: 10, y: 10, width: 30, height: 30), visibleScreenFrames: screens
        ),
        .init(
            ownerID: "a", characterName: "Teddy", scope: 1,
            frame: CGRect(x: 20, y: 20, width: 30, height: 30), visibleScreenFrames: screens
        ),
        .init(
            ownerID: "b", characterName: "Mari", scope: 0,
            frame: CGRect(x: 90, y: 90, width: 20, height: 20), visibleScreenFrames: screens
        )
    ])
    #expect(snapshot.overlapsByOwner["a"] == "0-1")
    #expect(snapshot.offscreenByOwner["a"] == "")
    #expect(snapshot.offscreenByOwner["b"] == "0")
    #expect(snapshot.allOverlaps == "Emily/0-Teddy/1")
    #expect(snapshot.allOffscreen == "Mari/0")
}

@Test
func `layout notifications identify moving scopes and expose only the receiver's event IDs`() {
    let screen = CGRect(x: 0, y: 0, width: 100, height: 100)
    let previous = WindowLayoutSnapshot(entries: [
        .init(ownerID: "a", characterName: "Emily", scope: 0, frame: CGRect(x: 80, y: 0, width: 30, height: 30),
              visibleScreenFrames: [screen]),
        .init(ownerID: "a", characterName: "Emily", scope: 1, frame: CGRect(x: 85, y: 0, width: 15, height: 30),
              visibleScreenFrames: [screen]),
        .init(ownerID: "b", characterName: "Mari", scope: 2, frame: CGRect(x: 95, y: 0, width: 15, height: 30),
              visibleScreenFrames: [screen])
    ])
    let current = WindowLayoutSnapshot(entries: [])
    let moves = ["a": [0: "walk", 1: "walk"], "b": [2: "jump"]]
    #expect(current.references(for: .overlap, previous: previous, receiver: "a", global: false, moving: moves) ==
        [0: "", 1: "0-1", 2: "0\u{1}1", 3: "walk\u{1}walk"])
    let global = current.references(for: .overlap, previous: previous, receiver: "b", global: true, moving: moves)
    #expect(global?[2] == "Emily/0\u{1}Emily/1\u{1}Mari/2")
    #expect(global?[3] == "\u{1}\u{1}jump")
    let offscreen = current.references(for: .offscreen, previous: previous, receiver: "a", global: true, moving: moves)
    #expect(offscreen?[2] == "Emily/0\u{1}Mari/2")
    #expect(offscreen?[3] == "walk\u{1}")
}

@Test
func `shell overlap ratios take precedence and scale the detection frame from its center`() {
    let ghost = SurfaceOverlapRatios(metadata: [
        "seriko.overlap.ratio": "60", "sakura.seriko.overlap.ratio": "40"
    ])
    let shell = SurfaceOverlapRatios(metadata: [
        "seriko.overlap.ratio": "80", "kero.seriko.overlap.ratio": "120", "char2.seriko.overlap.ratio": "201"
    ])
    let effective = shell.applyingDefaults(from: ghost)
    #expect(effective.ratio(for: 0) == 80)
    #expect(effective.ratio(for: 1) == 120)
    #expect(effective.ratio(for: 2) == 80)
    #expect(SurfaceOverlapRatios().applyingDefaults(from: ghost).ratio(for: 0) == 40)

    let screen = CGRect(x: 0, y: 0, width: 100, height: 100)
    let snapshot = WindowLayoutSnapshot(entries: [
        .init(ownerID: "a", characterName: "Emily", scope: 0, frame: CGRect(x: -1, y: 0, width: 20, height: 20),
              visibleScreenFrames: [screen], detectionRatio: effective.ratio(for: 0)),
        .init(ownerID: "a", characterName: "Emily", scope: 1, frame: CGRect(x: 20, y: 0, width: 20, height: 20),
              visibleScreenFrames: [screen], detectionRatio: effective.ratio(for: 1))
    ])
    #expect(snapshot.allOverlaps == "")
    #expect(snapshot.allOffscreen == "Emily/1")
}
