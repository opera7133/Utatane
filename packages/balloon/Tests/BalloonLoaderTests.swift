import Foundation
import Testing
@testable import UtataneBalloon

@Test
func `parses balloon layout and colors`() {
    let source = """
    charset,UTF-8
    type,balloon
    name,Test Balloon
    origin.x,14
    origin.y,18
    wordwrappoint.x,-30
    wordwrappoint.y,2
    font.height,12
    font.color.r,84
    font.color.g,32
    font.color.b,27
    """

    let values = BalloonDescriptParser().parse(source)

    #expect(values["name"] == "Test Balloon")
    #expect(values["origin.x"] == "14")
    #expect(values["wordwrappoint.x"] == "-30")
    #expect(values["font.color.b"] == "27")
}

@Test
func `uses valid rect as the text inset when available`() throws {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try Data("""
    charset,UTF-8
    type,balloon
    name,Inset Balloon
    origin.x,0
    origin.y,0
    validrect.left,28
    validrect.top,14
    wordwrappoint.x,-48
    """.utf8).write(to: directory.appending(path: "descript.txt"))

    let balloon = try BalloonLoader().load(from: directory)

    #expect(balloon.originX == 28)
    #expect(balloon.originY == 14)
    #expect(balloon.wordWrapPointX == -48)
}

@Test
func `explicit text origin takes precedence over valid rect`() throws {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try Data("""
    charset,UTF-8
    type,balloon
    name,SSP Compatible Balloon
    origin.x,20
    origin.y,40
    validrect.left,0
    validrect.top,30
    wordwrappoint.x,-34
    """.utf8).write(to: directory.appending(path: "descript.txt"))

    let balloon = try BalloonLoader().load(from: directory)

    #expect(balloon.originX == 20)
    #expect(balloon.originY == 40)
}

@Test
func `reads and evaluates recommended ghost`() throws {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try Data("""
    charset,UTF-8
    type,balloon
    name,Dedicated Balloon
    recommended.ghost,Test Ghost
    recommended.ghost.path,ghost\\test-ghost
    """.utf8).write(to: directory.appending(path: "descript.txt"))

    let balloon = try BalloonLoader().load(from: directory)

    #expect(balloon.recommendedGhostName == "Test Ghost")
    #expect(balloon.recommendedGhostPath == "ghost\\test-ghost")
    #expect(balloon.recommendedGhostDescription == "Test Ghost（ghost\\test-ghost）")
    #expect(balloon.isRecommended(
        forGhostNamed: "test ghost",
        directory: URL(fileURLWithPath: "/Library/Utatane/Ghost/test-ghost")
    ))
    #expect(!balloon.isRecommended(
        forGhostNamed: "Another Ghost",
        directory: URL(fileURLWithPath: "/Library/Utatane/Ghost/test-ghost")
    ))
    #expect(!balloon.isRecommended(
        forGhostNamed: "Test Ghost",
        directory: URL(fileURLWithPath: "/Library/Utatane/Ghost/another-ghost")
    ))
}

@Test
func `loads vertical writing layout using right and bottom valid rect defaults`() throws {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try Data("""
    type,balloon
    name,Vertical Balloon
    vertical,1
    origin.x,0
    origin.y,0
    validrect.left,18
    validrect.top,22
    validrect.right,280
    validrect.bottom,180
    """.utf8).write(to: directory.appending(path: "descript.txt"))

    let balloon = try BalloonLoader().load(from: directory)

    #expect(balloon.isVertical)
    #expect(balloon.originX == 280)
    #expect(balloon.originY == 22)
    #expect(balloon.wordWrapPointY == 180)
    #expect(balloon.validRectLeft == 18)
    #expect(balloon.validRectBottom == 180)
}

@Test
func `loads SSP choice and anchor appearances`() throws {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try Data("""
    charset,UTF-8
    type,balloon
    name,Styled Balloon
    cursor.style,square
    cursor.font.color.r,10
    cursor.font.color.g,20
    cursor.font.color.b,30
    cursor.brush.color.r,40
    cursor.brush.color.g,50
    cursor.brush.color.b,60
    cursor.notselect.style,none
    anchor.style,underline
    anchor.pen.color.r,70
    anchor.pen.color.g,80
    anchor.pen.color.b,90
    anchor.visited.style,square
    anchor.visited.font.color.r,91
    anchor.visited.font.color.g,92
    anchor.visited.font.color.b,93
    """.utf8).write(to: directory.appending(path: "descript.txt"))

    let balloon = try BalloonLoader().load(from: directory)

    #expect(balloon.cursorStyle.shape == .square)
    #expect(balloon.cursorStyle.fontColor == BalloonColor(red: 10, green: 20, blue: 30))
    #expect(balloon.cursorStyle.brushColor == BalloonColor(red: 40, green: 50, blue: 60))
    #expect(balloon.cursorNotSelectedStyle.shape == .none)
    #expect(balloon.anchorStyle.shape == .underline)
    #expect(balloon.anchorStyle.penColor == BalloonColor(red: 70, green: 80, blue: 90))
    #expect(balloon.anchorVisitedStyle.shape == .square)
    #expect(balloon.anchorVisitedStyle.fontColor == BalloonColor(red: 91, green: 92, blue: 93))
}

@Test
func `loads default balloon font decoration`() throws {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try Data("""
    type,balloon
    name,Decorated Balloon
    font.name,Helvetica
    font.shadowcolor.r,10
    font.shadowcolor.g,20
    font.shadowcolor.b,30
    font.shadowstyle,outline
    font.bold,1
    font.italic,true
    font.underline,on
    font.strike,1
    font.outline,1
    """.utf8).write(to: directory.appending(path: "descript.txt"))

    let balloon = try BalloonLoader().load(from: directory)

    #expect(balloon.fontName == "Helvetica")
    #expect(balloon.fontShadowColor == BalloonColor(red: 10, green: 20, blue: 30))
    #expect(balloon.fontShadowStyle == "outline")
    #expect(balloon.fontBold)
    #expect(balloon.fontItalic)
    #expect(balloon.fontUnderline)
    #expect(balloon.fontStrike)
    #expect(balloon.fontOutline)
}

@Test
func `loads disabled balloon font overrides`() throws {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try Data("""
    type,balloon
    name,Disabled Font Balloon
    disable.font.name,Helvetica
    disable.font.height,15
    disable.font.color.r,120
    disable.font.color.g,130
    disable.font.color.b,140
    disable.font.shadowcolor.r,20
    disable.font.shadowcolor.g,30
    disable.font.shadowcolor.b,40
    disable.font.shadowstyle,outline
    disable.font.bold,1
    disable.font.italic,0
    disable.font.underline,on
    disable.font.strike,off
    disable.font.outline,true
    """.utf8).write(to: directory.appending(path: "descript.txt"))

    let style = try BalloonLoader().load(from: directory).disabledFontStyle

    #expect(style.name == "Helvetica")
    #expect(style.height == 15)
    #expect(style.color == BalloonColor(red: 120, green: 130, blue: 140))
    #expect(style.shadowColor == BalloonColor(red: 20, green: 30, blue: 40))
    #expect(style.shadowStyle == "outline")
    #expect(style.bold == true)
    #expect(style.italic == false)
    #expect(style.underline == true)
    #expect(style.strike == false)
    #expect(style.outline == true)
}

@Test
func `loads marker number transparency and window placement settings`() throws {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try Data("""
    type,balloon
    name,Presentation Balloon
    arrow1.x,-20
    arrow1.y,-10
    clickwaitmarker.x,-40
    clickwaitmarker.y,-30
    onlinemarker.x,-24
    onlinemarker.y,16
    onlinemarker.interval,20
    sstpmarker.x,22
    sstpmarker.y,-19
    sstpmessage.font.name,Helvetica
    sstpmessage.font.height,12
    sstpmessage.font.color.r,10
    sstpmessage.font.color.g,20
    sstpmessage.font.color.b,30
    sstpmessage.x,35
    sstpmessage.y,-20
    sstpmessage.xr,-10
    sstpmessage.yb,-5
    number.font.name,Helvetica
    number.font.height,14
    number.font.color.r,10
    number.font.color.g,20
    number.font.color.b,30
    number.xr,-32
    number.y,-18
    use_self_alpha,true
    windowposition.x,center
    windowposition.y,-12
    windowposition.limit,0
    """.utf8).write(to: directory.appending(path: "descript.txt"))

    let balloon = try BalloonLoader().load(from: directory)

    #expect(balloon.clickWaitMarkerX == -40)
    #expect(balloon.clickWaitMarkerY == -30)
    #expect(balloon.onlineMarkerX == -24)
    #expect(balloon.onlineMarkerY == 16)
    #expect(balloon.onlineMarkerIntervalMilliseconds == 50)
    #expect(balloon.sstpMarkerX == 22)
    #expect(balloon.sstpMarkerY == -19)
    #expect(balloon.sstpMessageFontName == "Helvetica")
    #expect(balloon.sstpMessageFontHeight == 12)
    #expect(balloon.sstpMessageFontColor == BalloonColor(red: 10, green: 20, blue: 30))
    #expect(balloon.sstpMessageX == 35)
    #expect(balloon.sstpMessageY == -20)
    #expect(balloon.sstpMessageRightX == -10)
    #expect(balloon.sstpMessageBottomY == -5)
    #expect(balloon.numberFontName == "Helvetica")
    #expect(balloon.numberFontHeight == 14)
    #expect(balloon.numberFontColor == BalloonColor(red: 10, green: 20, blue: 30))
    #expect(balloon.numberRightX == -32)
    #expect(balloon.numberY == -18)
    #expect(balloon.usesSelfAlpha)
    #expect(balloon.windowPositionX == .center)
    #expect(balloon.windowPositionY == -12)
    #expect(!balloon.limitsWindowPosition)
}

@Test
func `loads full self alpha mode`() throws {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try Data("""
    type,balloon
    name,Full Alpha Balloon
    use_self_alpha,full
    """.utf8).write(to: directory.appending(path: "descript.txt"))

    let balloon = try BalloonLoader().load(from: directory)

    #expect(balloon.usesSelfAlpha)
    #expect(balloon.usesFullSelfAlpha)
}

@Test
func `loads input appearance and balloonc surface overrides`() throws {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try Data("""
    type,balloon
    name,Input Balloon
    communicatebox.font.name,Helvetica
    communicatebox.font.height,15
    communicatebox.font.color.r,10
    communicatebox.font.color.g,20
    communicatebox.font.color.b,30
    communicatebox.placeholder.color.r,70
    communicatebox.placeholder.color.g,80
    communicatebox.placeholder.color.b,90
    communicatebox.background.color.r,40
    communicatebox.background.color.g,50
    communicatebox.background.color.b,60
    communicatebox.x,24
    communicatebox.y,18
    communicatebox.width,260
    communicatebox.height,28
    """.utf8).write(to: directory.appending(path: "descript.txt"))
    try Data("""
    communicatebox.x,32
    communicatebox.width,280
    """.utf8).write(to: directory.appending(path: "balloonc1s.txt"))
    try Data().write(to: directory.appending(path: "balloonc1.png"))
    try Data("communicatebox.x,48\n".utf8).write(to: directory.appending(path: "balloonc7s.txt"))
    try Data().write(to: directory.appending(path: "balloonc7.png"))
    let loader = BalloonLoader()
    let balloon = try loader.load(from: directory)

    let effective = loader.effectiveInputDefinition(for: balloon, style: .communicate)

    #expect(effective.communicateBoxFontName == "Helvetica")
    #expect(effective.communicateBoxFontHeight == 15)
    #expect(effective.communicateBoxFontColor == BalloonColor(red: 10, green: 20, blue: 30))
    #expect(effective.communicateBoxPlaceholderColor == BalloonColor(red: 70, green: 80, blue: 90))
    #expect(effective.communicateBoxBackgroundColor == BalloonColor(red: 40, green: 50, blue: 60))
    #expect(effective.communicateBoxX == 32)
    #expect(effective.communicateBoxY == 18)
    #expect(effective.communicateBoxWidth == 280)
    #expect(effective.communicateBoxHeight == 28)
    #expect(loader.inputImageURL(style: .communicate, in: balloon)?.lastPathComponent == "balloonc1.png")
    #expect(loader.effectiveInputDefinition(for: balloon, id: 7).communicateBoxX == 48)
    #expect(loader.inputImageURL(id: 7, in: balloon)?.lastPathComponent == "balloonc7.png")
}

@Test
func `applies per surface balloon settings and replacement filenames`() throws {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try Data("""
    type,balloon
    name,Variant Balloon
    font.height,12
    arrow1.x,-10
    """.utf8).write(to: directory.appending(path: "descript.txt"))
    try Data("""
    font.height,18
    clickwaitmarker.x,-44
    marker.filename,custom-marker
    clickwaitmarker.filename,custom-click
    arrow.filename,custom-arrow
    sstpmarker.filename,custom-sstp
    """.utf8).write(to: directory.appending(path: "balloons2s.txt"))
    for filename in ["custom-marker.png", "custom-click.png", "custom-arrow1.png", "custom-sstp.png"] {
        try Data().write(to: directory.appending(path: filename))
    }
    let loader = BalloonLoader()
    let balloon = try loader.load(from: directory)

    let effective = loader.effectiveDefinition(for: balloon, speaker: .sakura, style: 2)

    #expect(effective.fontHeight == 18)
    #expect(effective.clickWaitMarkerX == -44)
    #expect(loader.markerImageURL(speaker: .sakura, style: 2, in: balloon)?.lastPathComponent == "custom-marker.png")
    #expect(loader.clickWaitMarkerImageURL(speaker: .sakura, style: 2, in: balloon)?.lastPathComponent == "custom-click.png")
    #expect(loader.arrowImageURL(index: 1, speaker: .sakura, style: 2, in: balloon)?.lastPathComponent == "custom-arrow1.png")
    #expect(loader.sstpMarkerImageURL(speaker: .sakura, style: 2, in: balloon)?.lastPathComponent == "custom-sstp.png")
}

@Test
func `uses scope specific marker and falls back to common marker`() throws {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let balloon = BalloonDefinition(
        directory: directory,
        name: "test",
        originX: 0,
        originY: 0,
        wordWrapPointX: 0,
        wordWrapPointY: 0,
        fontHeight: 12,
        fontColor: BalloonColor(red: 0, green: 0, blue: 0)
    )
    let loader = BalloonLoader()
    let common = directory.appending(path: "marker.png")
    try Data().write(to: common)
    #expect(loader.markerImageURL(speaker: .sakura, in: balloon) == common)

    let sakura = directory.appending(path: "markers.png")
    try Data().write(to: sakura)
    #expect(loader.markerImageURL(speaker: .sakura, in: balloon) == sakura)
}

@Test
func `uses scope specific arrows and numbered online markers`() throws {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let balloon = BalloonDefinition(
        directory: directory,
        name: "test",
        originX: 0,
        originY: 0,
        wordWrapPointX: 0,
        wordWrapPointY: 0,
        fontHeight: 12,
        fontColor: BalloonColor(red: 0, green: 0, blue: 0)
    )
    let loader = BalloonLoader()
    for filename in ["arrow0.png", "arrowk0.png", "online0.png", "online1.png", "sstp.png"] {
        try Data().write(to: directory.appending(path: filename))
    }

    #expect(loader.arrowImageURL(index: 0, speaker: .kero, in: balloon)?.lastPathComponent == "arrowk0.png")
    #expect(loader.arrowImageURL(index: 0, speaker: .character(scope: 2), in: balloon)?.lastPathComponent == "arrowk0.png")
    #expect(loader.onlineMarkerImageURLs(speaker: .sakura, in: balloon).map(\.lastPathComponent) == [
        "online0.png", "online1.png"
    ])
    #expect(loader.sstpMarkerImageURL(speaker: .sakura, in: balloon)?.lastPathComponent == "sstp.png")

    try Data().write(to: directory.appending(path: "arrowp2def0.png"))
    try Data().write(to: directory.appending(path: "onlinep2def0.png"))
    try Data().write(to: directory.appending(path: "sstp_newp2def.png"))
    #expect(loader.arrowImageURL(index: 0, speaker: .character(scope: 2), in: balloon)?.lastPathComponent == "arrowp2def0.png")
    #expect(loader.onlineMarkerImageURLs(speaker: .character(scope: 2), in: balloon).map(\.lastPathComponent) == [
        "onlinep2def0.png"
    ])
    #expect(loader.sstpMarkerImageURL(speaker: .character(scope: 2), in: balloon)?.lastPathComponent == "sstp_newp2def.png")
}

@Test
func `uses scope specific balloon image and falls back for additional characters`() throws {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let balloon = BalloonDefinition(
        directory: directory,
        name: "test",
        originX: 0,
        originY: 0,
        wordWrapPointX: 0,
        wordWrapPointY: 0,
        fontHeight: 12,
        fontColor: BalloonColor(red: 0, green: 0, blue: 0)
    )
    let loader = BalloonLoader()
    let kero = directory.appending(path: "balloonk0.png")
    try Data().write(to: kero)
    #expect(try loader.imageURL(speaker: .character(scope: 2), in: balloon) == kero)
    #expect(loader.displayStyle(10, speaker: .kero, in: balloon) == 0)
    #expect(loader.displayStyle(-1, speaker: .kero, in: balloon) == -1)
    #expect(loader.displayStyle(11, speaker: .kero, in: balloon) == 11)
    try Data().write(to: directory.appending(path: "balloonk1.png"))
    #expect(loader.displayStyle(11, speaker: .kero, in: balloon) == 1)
    try Data().write(to: directory.appending(path: "balloons10.png"))
    #expect(loader.displayStyle(10, speaker: .kero, in: balloon) == 10)

    let scope2 = directory.appending(path: "balloonp2def0.png")
    try Data().write(to: scope2)
    #expect(try loader.imageURL(speaker: .character(scope: 2), in: balloon) == scope2)
}

@Test func `balloon information includes extra scopes and only real image files`() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    for name in ["balloons10.png", "balloons2.png", "balloonk0.png", "balloonp2def3.png", "balloonp10def0.png", "BALLOONP2DEF4.PNG",
                 "balloons99.txt", "balloonp2def3s.txt", "balloons-1.png", "balloonp2def7.jpg", "balloonp0def5.png"]
    {
        try Data().write(to: directory.appending(path: name))
    }
    try FileManager.default.createDirectory(at: directory.appending(path: "balloons500.png"), withIntermediateDirectories: true)
    #expect(BalloonLoader().surfaceList(in: directory) == "0:2,10 1:0 2:3,4 10:0")
}
