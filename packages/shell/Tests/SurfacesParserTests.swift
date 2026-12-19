import Foundation
import Testing
@testable import UtataneShell

@Test func `accepts opening braces on block headers used by distributed shells`() throws {
    let document = SurfacesParser().parseDocument("""
    descript{ // header comment
    maxwidth,512
    }
    surface8,20-22,!20{ // selector comment
    element0,base,part{button}.png,0,0
    animation0.interval,runonce
    animation0.pattern0,overlay,8,0,0,0
    }
    surface.append8,21 {
    collision0,0,0,10,10,Button
    }
    surface30{}
    surface.append30{
    name,empty base
    }
    surface.append99{
    name,does not exist
    }
    sakura.surface.alias{
    popup,[21]
    }
    surface40
    {
    name,separate braces
    }
    """)

    #expect(document.surfaces.keys.sorted() == [8, 21, 22, 30, 40])
    #expect(document.maximumSurfaceWidth == 512)
    #expect(document.aliases[0]?["popup"] == [21])
    let popup = try #require(document.surfaces[21])
    #expect(popup.elements.first?.filename == "part{button}.png")
    #expect(popup.animations.first?.patterns.first?.surfaceID == 8)
    #expect(popup.collisions.first?.name == "Button")
    #expect(document.surfaces[22]?.collisions.isEmpty == true)
    #expect(document.surfaces[30]?.name == "empty base")
    #expect(document.surfaces[40]?.name == "separate braces")
}

@Test func `parses legacy SERIKO interval and pattern directives`() throws {
    let surfaces = SurfacesParser().parse("""
    surface1
    {
    6interval,never
    6pattern0,160,0,overlay,8,0
    }
    """)
    let animation = try #require(surfaces[1]?.animations.first)
    #expect(animation.id == 6)
    #expect(animation.interval == "never")
    #expect(animation.patterns == [
        SurfaceAnimationPattern(
            order: 0,
            method: "overlay",
            surfaceID: 160,
            waitMilliseconds: 0,
            x: 8,
            y: 0
        )
    ])
}

@Test
func `parses collisions and animation patterns`() throws {
    let source = """
    charset,UTF-8

    surface0
    {
    element0,overlay,surface0000.png,0,0
    element1,overlay,face.png,10,20
    animation0.name,blink
    animation0.interval,sometimes
    animation0.pattern1,overlay,1000,100,3,4
    animation0.pattern2,overlay,-1,200,0,0
    collision0,10,20,30,40,Head
    }
    """

    let surface = try #require(SurfacesParser().parse(source)[0])
    let collision = try #require(surface.collisions.first)
    let animation = try #require(surface.animations.first)

    #expect(surface.elements.map(\.filename) == ["surface0000.png", "face.png"])
    #expect(surface.elements.last?.x == 10)
    #expect(surface.elements.last?.y == 20)
    #expect(collision.name == "Head")
    #expect(collision.contains(x: 20, y: 30))
    #expect(!collision.contains(x: 9, y: 30))
    #expect(animation.interval == "sometimes")
    #expect(animation.name == "blink")
    #expect(animation.patterns.map(\.surfaceID) == [1000, -1])
    #expect(animation.patterns.first?.x == 3)
    #expect(animation.patterns.first?.y == 4)
}

@Test
func `parses stop animation pattern without wait field`() throws {
    let surfaces = SurfacesParser().parse("""
    surface0
    {
    animation101.interval,bind+rarely
    animation101.pattern0,stop,100
    animation101.pattern1,overlay,16000,0,0,0
    }
    """)

    let animation = try #require(surfaces[0]?.animations.first)
    #expect(animation.patterns.count == 2)
    #expect(animation.patterns[0].method == "stop")
    #expect(animation.patterns[0].surfaceID == 100)
    #expect(animation.patterns[0].waitMilliseconds == 0)
}

@Test
func `parses SERIKO animation control targets in compatible forms`() throws {
    let surfaces = SurfacesParser().parse("""
    surface0
    {
    animation0.pattern0,alternativestart,(1,2,2)
    animation0.pattern1,parallelstop,[3.4.5.]
    animation0.pattern2,start,6
    animation0.pattern3,insert,7
    1pattern0,0,0,alternativestart,[8.9]
    }
    """)

    let animations = try #require(surfaces[0]?.animations)
    let patterns = try #require(animations.first { $0.id == 0 }?.patterns)
    #expect(patterns[0].targetAnimationIDs == [1, 2, 2])
    #expect(patterns[1].targetAnimationIDs == [3, 4, 5])
    #expect(patterns[2].targetAnimationIDs == [6])
    #expect(patterns[3].targetAnimationIDs == [7])
    #expect(animations.first { $0.id == 1 }?.patterns[0].targetAnimationIDs == [8, 9])
}

@Test
func `parses SERIKO imported animation and scaling parameters`() throws {
    let surface = try #require(SurfacesParser().parse("""
    surface0
    {
    animation0.pattern0,import,blink.webp,120,4,5
    animation0.pattern1,scaling,10,80,92.5,75
    }
    """)[0])

    #expect(surface.animations[0].patterns[0].fileName == "blink.webp")
    #expect(surface.animations[0].patterns[0].waitMilliseconds == 120)
    #expect(surface.animations[0].patterns[0].x == 4)
    #expect(surface.animations[0].patterns[0].y == 5)
    #expect(surface.animations[0].patterns[1].surfaceID == 10)
    #expect(surface.animations[0].patterns[1].x == 92)
    #expect(surface.animations[0].patterns[1].y == 75)
    #expect(surface.animations[0].patterns[1].scaleXPercent == 92.5)
    #expect(surface.animations[0].patterns[1].scaleYPercent == 75)
}

@Test
func `parses parameterized animation intervals`() throws {
    let surface = try #require(SurfacesParser().parse("""
    surface0
    {
    animation0.interval,random,5
    animation0.pattern0,overlay,1,0,0,0
    animation1.interval,bind+periodic,12
    animation1.pattern0,overlay,2,0,0,0
    }
    """)[0])

    #expect(surface.animations.first { $0.id == 0 }?.interval == "random")
    #expect(surface.animations.first { $0.id == 0 }?.intervalParameter == 5)
    #expect(surface.animations.first { $0.id == 1 }?.interval == "bind+periodic")
    #expect(surface.animations.first { $0.id == 1 }?.intervalParameter == 12)
}

@Test
func `parses ranges exclusions append definitions and aliases`() {
    let source = """
    surface0-3,!2
    {
    collision0,0,0,10,10,Base // inline comment
    element0,base,base.png,0,0 // inline comment
    }

    surface.append0-4
    {
    collision1,10,10,20,20,Added
    }

    sakura.surface.alias
    {
    smile,[1,3]
    3,[1]
    }

    kero.surface.alias
    {
    normal,[10]
    }
    """

    let document = SurfacesParser().parseDocument(source)

    #expect(document.surfaces.keys.sorted() == [0, 1, 3])
    #expect(document.surfaces[0]?.collisions.map(\.name) == ["Base", "Added"])
    #expect(document.surfaces[3]?.collisions.map(\.name) == ["Base", "Added"])
    #expect(document.surfaces[0]?.elements.first?.filename == "base.png")
    #expect(document.aliases[0]?["smile"] == [1, 3])
    #expect(document.aliases[0]?["3"] == [1])
    #expect(document.aliases[1]?["normal"] == [10])
    let shell = ShellDefinition(
        directory: URL(filePath: "/tmp/numeric-alias-test"),
        surfaces: document.surfaces,
        surfaceAliases: document.aliases
    )
    #expect(shell.resolveSurface("3", scope: 0) == 1)
}

@Test
func `resolves a surface name like an alias`() {
    let shell = ShellDefinition(
        directory: URL(filePath: "/tmp/named-surface-test"),
        surfaces: [
            0: SurfaceDefinition(id: 0, name: "normal", collisions: [], animations: []),
            5: SurfaceDefinition(id: 5, name: "smile", collisions: [], animations: [])
        ],
        surfaceAliases: [0: ["alias": [0]]]
    )

    #expect(shell.resolveSurface("smile", scope: 0) == 5)
    #expect(shell.resolveSurface("alias", scope: 0) == 0)
    #expect(shell.resolveSurface("5", scope: 0) == 5)
    #expect(shell.resolveSurface("missing", scope: 0) == nil)
}

@Test
func `parses extended rectangle and polygon collisions`() throws {
    let source = """
    surface0
    {
    collisionex0,head,rect,1,2,10,20
    collisionex1,hair,polygon,0,0,20,0,20,20,0,20
    }
    """

    let surface = try #require(SurfacesParser().parse(source)[0])
    let head = try #require(surface.collisions.first { $0.name == "head" })
    let hair = try #require(surface.collisions.first { $0.name == "hair" })

    #expect(head.contains(x: 5, y: 10))
    #expect(!head.contains(x: 0, y: 10))
    #expect(hair.polygon.count == 4)
    #expect(hair.contains(x: 10, y: 10))
    #expect(!hair.contains(x: 21, y: 10))
}

@Test
func `parses curved and animation specific collisions and options`() throws {
    let surface = try #require(SurfacesParser().parse("""
    surface0
    {
    collisionex0,face,ellipse,0,0,20,10
    collisionex1,button,circle,30,30,5
    animation2.interval,sometimes
    animation2.option,exclusive+background+shared-index,(1,3,5)
    animation2.collision0,1,2,11,12,hand
    animation2.collisionex1,effect,ellipse,20,20,40,30
    animation2.pattern0,overlay,100,50,0,0
    }
    """)[0])
    let face = try #require(surface.collisions.first { $0.name == "face" })
    let button = try #require(surface.collisions.first { $0.name == "button" })
    let animation = try #require(surface.animations.first)

    #expect(face.contains(x: 10, y: 5))
    #expect(!face.contains(x: 0, y: 0))
    #expect(button.contains(x: 33, y: 33))
    #expect(!button.contains(x: 36, y: 30))
    #expect(animation.options == ["exclusive", "background", "shared-index"])
    #expect(animation.exclusiveAnimationIDs == [1, 3, 5])
    #expect(animation.collisions.map(\.name) == ["hand", "effect"])
}

@Test
func `parses image color collision regions`() throws {
    let surface = try #require(SurfacesParser().parse("""
    surface0
    {
    collisionex0,red,region,hit.png,255,0,0
    animation2.interval,bind
    animation2.collisionex0,not-blue,region,parts\\hit.png,0,0,255,true
    }
    """)[0])

    #expect(surface.collisions.first?.shape == .region(
        filename: "hit.png", red: 255, green: 0, blue: 0, inverted: false
    ))
    #expect(surface.animations.first?.collisions.first?.shape == .region(
        filename: "parts\\hit.png", red: 0, green: 0, blue: 255, inverted: true
    ))
}

@Test
func `parses surface names offsets points and icon rectangle`() throws {
    let surface = try #require(SurfacesParser().parse("""
    surface0
    {
    name,normal
    balloon.offsetx,10
    balloon.offsety,-20
    sakura.balloon.offsetx,30
    sakura.balloon.offsety,40
    point.centerx,50
    point.centery,60
    point.kinoko.centerx,70
    point.kinoko.centery,80
    point.basepos.x,90
    point.basepos.y,100
    icon.rect,1,2,31,42
    }
    """)[0])

    #expect(surface.name == "normal")
    #expect(surface.balloonOffset == SurfacePoint(x: 10, y: -20))
    #expect(surface.scopeBalloonOffsets[0] == SurfacePoint(x: 30, y: 40))
    #expect(surface.points["center"] == SurfacePoint(x: 50, y: 60))
    #expect(surface.points["kinoko.center"] == SurfacePoint(x: 70, y: 80))
    #expect(surface.points["basepos"] == SurfacePoint(x: 90, y: 100))
    #expect(surface.iconRect == SurfaceRect(left: 1, top: 2, right: 31, bottom: 42))
}

@Test
func `parses descript width and applies collision and animation sorting`() throws {
    let document = SurfacesParser().parseDocument("""
    descript
    {
    version,1
    maxwidth,640
    collision-sort,descend
    animation-sort,ascend
    }
    surface0
    {
    collision1,0,0,10,10,lower
    collision3,0,0,10,10,higher
    animation3.interval,runonce
    animation1.interval,runonce
    }
    """)
    let surface = try #require(document.surfaces[0])

    #expect(document.maximumSurfaceWidth == 640)
    #expect(document.collisionSort == .descending)
    #expect(document.animationSort == .ascending)
    #expect(surface.collisions.map(\.id) == [3, 1])
    #expect(surface.animations.map(\.id) == [1, 3])
    #expect(surface.collisionSort == .descending)
    #expect(surface.animationSort == .ascending)
}

@Test
func `preserves collision definition order when collision sorting is omitted`() throws {
    let surface = try #require(SurfacesParser().parse("""
    surface0
    {
    collision7,0,0,10,10,first
    collision2,0,0,10,10,second
    }
    """)[0])

    #expect(surface.collisions.map(\.id) == [7, 2])
}

@Test
func `keeps descript sorting local to each surfaces file`() {
    let document = SurfacesParser().parseDocuments([
        """
        descript
        {
        collision-sort,ascend
        animation-sort,descend
        }
        surface0
        {
        collision3,0,0,10,10,three
        collision1,0,0,10,10,one
        animation1.interval,runonce
        animation3.interval,runonce
        }
        """,
        """
        descript
        {
        collision-sort,descend
        animation-sort,ascend
        }
        surface1
        {
        collision1,0,0,10,10,one
        collision3,0,0,10,10,three
        animation3.interval,runonce
        animation1.interval,runonce
        }
        """
    ])

    #expect(document.surfaces[0]?.collisions.map(\.id) == [1, 3])
    #expect(document.surfaces[0]?.animations.map(\.id) == [3, 1])
    #expect(document.surfaces[1]?.collisions.map(\.id) == [3, 1])
    #expect(document.surfaces[1]?.animations.map(\.id) == [1, 3])
}

@Test
func `parses scoped cursor and tooltip braces`() {
    let document = SurfacesParser().parseDocument("""
    sakura.cursor
    {
    mouseup0,Head,system:hand
    mousedown0,Head,system:grip
    mouserightdown0,Bust,system:finger
    mousewheel0,Face,system:cross
    mousehover0,MenuButton,system:help
    }
    char2.tooltips
    {
    Head,頭です。
    Bust,カンマ,も保持します。
    }
    """)

    #expect(document.cursorDefinitions[0] == [
        SurfaceCursorDefinition(trigger: .mouseUp, region: "Head", cursor: "system:hand"),
        SurfaceCursorDefinition(trigger: .mouseDown, region: "Head", cursor: "system:grip"),
        SurfaceCursorDefinition(trigger: .mouseRightDown, region: "Bust", cursor: "system:finger"),
        SurfaceCursorDefinition(trigger: .mouseWheel, region: "Face", cursor: "system:cross"),
        SurfaceCursorDefinition(trigger: .mouseHover, region: "MenuButton", cursor: "system:help")
    ])
    #expect(document.tooltips[2]?["Head"] == "頭です。")
    #expect(document.tooltips[2]?["Bust"] == "カンマ,も保持します。")
}

@Test func `parses element clipping rectangles and opacity without dropping offsets`() throws {
    let surfaces = SurfacesParser().parse("""
    surface0 {
    element0,base,part.png,10,20,--clipping,1,2,30,40,--alpha,128
    element1,overlay,part.png,-4,3,--alpha,999
    }
    """)
    let elements = try #require(surfaces[0]?.elements)
    #expect(elements[0].clipping == SurfaceRect(left: 1, top: 2, right: 30, bottom: 40))
    #expect(elements[0].alpha == 128)
    #expect(elements[0].x == 10 && elements[0].y == 20)
    #expect(elements[1].alpha == 255)
    #expect(elements[1].clipping == nil)
}

@Test func `legacy seriko wait matches modern patterns`() throws {
    let surfaces = SurfacesParser().parse("""
    surface0{
    1pattern0,101,70,overlay,200,100
    1pattern1,-1,70,overlay,0,0
    1pattern2,10,8,scaling,92.5,75
    1pattern3,0,3,move,1,2
    1pattern4,0,70,alternativestart,[1,2]
    1pattern5,0,70,start,6
    1pattern6,0,70,stop,6
    }
    surface1{
    animation1.pattern0,overlay,101,700,200,100
    animation1.pattern1,overlay,-1,700,0,0
    animation1.pattern2,scaling,10,80,92.5,75
    animation1.pattern3,move,0,30,1,2
    animation1.pattern4,alternativestart,(1,2)
    animation1.pattern5,start,6
    animation1.pattern6,stop,6
    }
    """)
    let legacy = try #require(surfaces[0]?.animations.first?.patterns)
    let modern = try #require(surfaces[1]?.animations.first?.patterns)
    #expect(legacy == modern)
    #expect(legacy.map(\.waitMilliseconds) == [700, 700, 80, 30, 0, 0, 0])
    #expect(legacy.first { $0.method == "alternativestart" }?.targetAnimationIDs == [1, 2])
}

@Test func `invalid legacy wait cannot overflow`() throws {
    let surfaces = SurfacesParser().parse("""
    surface0{
    1pattern0,101,\(Int.max),overlay,0,0
    1pattern1,101,broken,overlay,0,0
    }
    """)
    let patterns = try #require(surfaces[0]?.animations.first?.patterns)
    #expect(patterns.map(\.waitMilliseconds) == [0, 0])
}
