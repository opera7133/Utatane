import Foundation
import Testing
@testable import UtataneSakuraScript

@Test
func `parses initial playback command set`() {
    let tokens = SakuraScriptParser().parse(
        #"\0こんにちは\n\w4\s[10]\1相方\_w[250]\x\x[noclear]\c消去後\e無視"#
    )

    #expect(tokens == [
        .scope(0),
        .text("こんにちは"),
        .lineBreak(scale: nil),
        .wait(milliseconds: 200),
        .surface(10),
        .scope(1),
        .text("相方"),
        .wait(milliseconds: 250),
        .waitForClick(clearOnResume: true),
        .waitForClick(clearOnResume: false),
        .clear,
        .text("消去後"),
        .end
    ])
}

@Test func `parses input box and asynchronous network commands`() {
    let tokens = SakuraScriptParser().parse(
        #"\![open,inputbox,OnNameInput,0,おにいちゃん]\![execute,http-get,https://example.com/feed.json,--async=OnLoaded]\![execute,weather-get,--async=OnWeather]"#
    )

    #expect(tokens == [
        .inputBox(SakuraScriptInputCommand(
            kind: .text,
            id: "OnNameInput",
            timeoutMilliseconds: 0,
            initialValue: "おにいちゃん"
        )),
        .http(SakuraScriptHTTPRequest(
            method: "GET",
            url: "https://example.com/feed.json",
            eventID: "OnLoaded",
            waitsForCompletion: false
        )),
        .weatherGet(eventID: "OnWeather")
    ])
}

@Test func `parses specialized input boxes and modern options`() {
    let tokens = SakuraScriptParser().parse(
        #"\![open,passwordinput,OnPassword,--timeout=1500,--text=secret,--limit=8,--reference=extra]\![open,dateinput,date,0,2026,9,20]\![open,sliderinput,volume,--text="50,0,100"]\![open,timeinput,time,0,23,45,12]\![open,ipinput,address,0,192,168,0,1]\![open,inputbox,memo,--option=noclose,--option=noclear,--balloon=7]"#
    )

    #expect(tokens == [
        .inputBox(.init(
            kind: .password,
            id: "OnPassword",
            timeoutMilliseconds: 1500,
            initialValue: "secret",
            maximumLength: 8,
            references: ["extra"]
        )),
        .inputBox(.init(kind: .date, id: "date", timeoutMilliseconds: 0, initialValue: "2026,9,20")),
        .inputBox(.init(
            kind: .slider(minimum: 0, maximum: 100),
            id: "volume",
            timeoutMilliseconds: nil,
            initialValue: "50"
        )),
        .inputBox(.init(kind: .time, id: "time", timeoutMilliseconds: 0, initialValue: "23,45,12")),
        .inputBox(.init(kind: .ipAddress, id: "address", timeoutMilliseconds: 0, initialValue: "192,168,0,1")),
        .inputBox(.init(
            kind: .text,
            id: "memo",
            timeoutMilliseconds: nil,
            initialValue: "",
            options: ["noclose", "noclear"],
            balloonID: 7
        ))
    ])
    guard case let .inputBox(persistent) = tokens.last else {
        Issue.record("persistent input command was not parsed")
        return
    }
    #expect(persistent.keepsOpenAfterSubmit)
    #expect(persistent.keepsValueAfterSubmit)
}

@Test func `parses SNTP commands`() {
    #expect(SakuraScriptParser().parse(#"\7\![executesntp]\6"#) == [
        .sntpStart,
        .sntpStart,
        .sntpCorrect
    ])
}

@Test
func `parses all HTTP methods and common request options`() {
    #expect(SakuraScriptParser().parse(
        #"\![execute,http-post,https://example.com/api,--sync=OnSaved,--param=a=1,--param=b=2,--authorization=Bearer token,--header=X-Test: yes,--content-type=application/json,--timeout=5,--no-cache,--nofile=Shift_JIS]\![execute,http-head,https://example.com,--file=headers.txt]\![execute,http-put,https://example.com,a=1]\![execute,http-delete,https://example.com]\![execute,http-patch,https://example.com,--async=result]\![execute,http-options,https://example.com]"#
    ) == [
        .http(SakuraScriptHTTPRequest(
            method: "POST", url: "https://example.com/api", eventID: "OnSaved",
            waitsForCompletion: true, parameters: ["a=1", "b=2"],
            headers: ["Authorization: Bearer token", "X-Test: yes", "Content-Type: application/json", "Cache-Control: no-cache"],
            timeoutSeconds: 5, output: .memory(characterEncoding: "Shift_JIS")
        )),
        .http(SakuraScriptHTTPRequest(method: "HEAD", url: "https://example.com", eventID: nil, waitsForCompletion: false, output: .file("headers.txt"))),
        .http(SakuraScriptHTTPRequest(method: "PUT", url: "https://example.com", eventID: nil, waitsForCompletion: false, parameters: ["a=1"])),
        .http(SakuraScriptHTTPRequest(method: "DELETE", url: "https://example.com", eventID: nil, waitsForCompletion: false)),
        .http(SakuraScriptHTTPRequest(method: "PATCH", url: "https://example.com", eventID: "result", waitsForCompletion: false)),
        .http(SakuraScriptHTTPRequest(method: "OPTIONS", url: "https://example.com", eventID: nil, waitsForCompletion: false))
    ])
}

@Test
func `preserves HTTP input file and parameter charset options`() {
    #expect(SakuraScriptParser().parse(
        #"\![execute,http-post,https://example.com/api,--async=OnUploaded,--param-input-file=送信.dat,--param-charset=Shift_JIS,--content-type=multipart/form-data]"#
    ) == [.http(SakuraScriptHTTPRequest(method: "POST", url: "https://example.com/api", eventID: "OnUploaded", waitsForCompletion: false,
                                        options: ["--param-input-file=送信.dat", "--param-charset=Shift_JIS"], headers: ["Content-Type: multipart/form-data"]))])
}

@Test
func `parses ping and nslookup diagnostics`() {
    #expect(SakuraScriptParser().parse(
        #"\![execute,ping,--host=example.com,--event=OnChecked,--count=2,--size=64,--timeout=1000,--ttl=32,--df=true,--data=hello]\![execute,nslookup,--host=127.0.0.1,--event=lookup]"#
    ) == [
        .networkDiagnostic(.ping(
            host: "example.com", eventID: "OnChecked", count: 2, size: 64,
            timeoutMilliseconds: 1000, ttl: 32, dontFragment: true, data: "hello"
        )),
        .networkDiagnostic(.nslookup(host: "127.0.0.1", eventID: "lookup"))
    ])
}

@Test
func `parses WebSocket lifecycle and frames`() {
    #expect(SakuraScriptParser().parse(
        #"\![execute,websocket,wss://example.com/chat,--event=OnChat,--header=Authorization: token,--m_websocketProtocol=chat]\![send,websocket,wss://example.com/chat,Hello,World]\![send,websocket-binary,wss://example.com/chat,SGVsbG8=]\![close,websocket,wss://example.com/chat,1001]\![cancel,websocket,wss://example.com/chat]"#
    ) == [
        .webSocket(.connect(url: "wss://example.com/chat", eventID: "OnChat", headers: ["Authorization: token"], protocolName: "chat")),
        .webSocket(.sendText(url: "wss://example.com/chat", value: "Hello\r\nWorld")),
        .webSocket(.sendBinary(url: "wss://example.com/chat", value: Data("Hello".utf8))),
        .webSocket(.close(url: "wss://example.com/chat", code: 1001)),
        .webSocket(.cancel(url: "wss://example.com/chat"))
    ])
}

@Test
func `parses property system environment and commands`() {
    #expect(SakuraScriptParser().parse(
        #"%property[baseware.name]\![get,property,OnProperties,system.year,currentghost.name]\![set,property,currentghost.shelllist(master).menu,hidden]"#
    ) == [
        .property("baseware.name"),
        .getProperties(eventID: "OnProperties", properties: ["system.year", "currentghost.name"]),
        .setProperty(property: "currentghost.shelllist(master).menu", value: "hidden")
    ])
}

@Test
func `supports aliases short arguments and escaped backslash`() {
    let tokens = SakuraScriptParser().parse(#"\h\s1A\\B\u\p[2]C"#)

    #expect(tokens == [
        .scope(0),
        .surface(1),
        .text("A\\B"),
        .scope(1),
        .scope(2),
        .text("C")
    ])
}

@Test
func `keeps unbracketed IDs to one digit and parses bracketed multi-digit IDs`() {
    #expect(SakuraScriptParser().parse(#"\p12\s34\b56\p[12]\s[345]\b[67]\C"#) == [
        .scope(1),
        .text("2"),
        .surface(3),
        .text("4"),
        .balloonSurface(5),
        .text("6"),
        .scope(12),
        .surface(345),
        .balloonSurface(67),
        .clearAll
    ])
}

@Test
func `parses double-underscore millisecond wait`() {
    #expect(SakuraScriptParser().parse(#"\__w[250]\__w[-10]\__w[clear]"#) == [
        .waitUntil(milliseconds: 250),
        .waitUntil(milliseconds: 0),
        .waitUntil(milliseconds: nil)
    ])
}

@Test
func `parses backlog and voice text modes`() {
    #expect(SakuraScriptParser().parse(
        #"通常\__v[disable]記録しない\__v\__v[alternate,"読み,代替"]表示\__v"#
    ) == [
        .text("通常"),
        .voiceMode(.disabled),
        .text("記録しない"),
        .voiceMode(.defaultValue),
        .voiceMode(.alternate("読み,代替")),
        .text("表示"),
        .voiceMode(.defaultValue)
    ])
}

@Test
func `parses a named surface alias`() {
    #expect(SakuraScriptParser().parse("\\s[smile]") == [.namedSurface("smile")])
}

@Test
func `parses balloon surface commands`() {
    #expect(SakuraScriptParser().parse(#"\b2\b[10]"#) == [
        .balloonSurface(2),
        .balloonSurface(10)
    ])
}

@Test
func `parses bind commands including toggle and noevent`() {
    #expect(SakuraScriptParser().parse(
        #"\![bind,服,冬服,1]\![bind,腕,,0]\![bind-noevent,飾り,リボン]"#
    ) == [
        .bind(category: "服", part: "冬服", enabled: true, notifiesEvents: true),
        .bind(category: "腕", part: "", enabled: false, notifiesEvents: true),
        .bind(category: "飾り", part: "リボン", enabled: nil, notifiesEvents: false)
    ])
}

@Test
func `parses font commands`() {
    #expect(SakuraScriptParser().parse(#"\f[color,100,150,200]色\f[bold,true]\f[default]"#) == [
        .font(name: "color", arguments: ["100", "150", "200"]),
        .text("色"),
        .font(name: "bold", arguments: ["true"]),
        .font(name: "default", arguments: [])
    ])
}

@Test
func `parses extended choices and quick sections`() {
    #expect(SakuraScriptParser().parse(#"\__q[OnSelect,arg]選択肢\__q\_q速い\_q\![quicksection,true]\![quicksection,0]"#) == [
        .choiceStart(id: "OnSelect", arguments: ["arg"]),
        .text("選択肢"),
        .choiceEnd,
        .quickSection(nil),
        .text("速い"),
        .quickSection(nil),
        .quickSection(true),
        .quickSection(false)
    ])
}

@Test
func `parses browser commands`() {
    #expect(SakuraScriptParser().parse(#"\j[https://example.com/]\![open,browser,https://example.net/]"#) == [
        .open("https://example.com/"),
        .open("https://example.net/")
    ])
}

@Test
func `parses SSP utility window commands`() {
    #expect(SakuraScriptParser().parse(#"\![open,backlogviewer]\![open,calendar]\![open,messenger]"#) == [
        .open("backlogviewer"),
        .open("calendar"),
        .open("messenger")
    ])
}

@Test
func `parses SSP content explorer commands`() {
    #expect(SakuraScriptParser().parse(
        #"\![open,ghostexplorer]\![open,shellexplorer]\![open,balloonexplorer]\![open,headlinesensorexplorer]\![open,pluginexplorer]"#
    ) == [
        .contentAction(.openContentExplorer("ghostexplorer")),
        .contentAction(.openContentExplorer("shellexplorer")),
        .contentAction(.openContentExplorer("balloonexplorer")),
        .contentAction(.openContentExplorer("headlinesensorexplorer")),
        .contentAction(.openContentExplorer("pluginexplorer"))
    ])
}

@Test
func `parses SSP dressup picture and archive viewer commands`() {
    #expect(SakuraScriptParser().parse(
        #"\![open,dressupexplorer]\![open,pictureviewer,image.png]\![open,pictureviewer]\![open,archiveviewer,ghost.nar]\![open,archiveviewer]"#
    ) == [
        .contentAction(.openDressupExplorer),
        .contentAction(.openPictureViewer("image.png")),
        .contentAction(.openPictureViewer(nil)),
        .contentAction(.openArchiveViewer("ghost.nar")),
        .contentAction(.openArchiveViewer(nil))
    ])
}

@Test
func `parses SSP self vanish commands`() {
    #expect(SakuraScriptParser().parse(
        #"\![vanishbymyself]\![vanishbymyself,Emily]\![vanishbymyself,--option=query]"#
    ) == [
        .contentAction(.vanishByMyself(replacement: nil, asksConfirmation: false)),
        .contentAction(.vanishByMyself(replacement: "Emily", asksConfirmation: false)),
        .contentAction(.vanishByMyself(replacement: nil, asksConfirmation: true))
    ])
}

@Test
func `parses implemented SSP developer tool commands`() {
    #expect(SakuraScriptParser().parse(
        #"\![open,developer]\![open,surfacetest]\![open,shiorirequest]\![open,errorlog]"#
    ) == [
        .contentAction(.openDeveloperTool("developer")),
        .contentAction(.openDeveloperTool("surfacetest")),
        .contentAction(.openDeveloperTool("shiorirequest")),
        .contentAction(.openDeveloperTool("errorlog"))
    ])
}

@Test
func `parses environment variables and escaped percent`() {
    #expect(SakuraScriptParser().parse(#"%month/%day %selfnameと%keroname \%username %* %unknown"#) == [
        .environmentVariable("month"),
        .text("/"),
        .environmentVariable("day"),
        .text(" "),
        .environmentVariable("selfname"),
        .text("と"),
        .environmentVariable("keroname"),
        .text(" "),
        .text("%"),
        .text("username "),
        .marker,
        .text(" %unknown")
    ])
}

@Test
func `parses legacy choice script terminator as end`() {
    #expect(SakuraScriptParser().parse(#"選択肢の後\z表示されない"#) == [
        .text("選択肢の後"),
        .end
    ])
}

@Test
func `parses choice timeout controls`() {
    #expect(SakuraScriptParser().parse(
        #"\![set,choicetimeout,1500]\![set,choicetimeout,0]\![set,choicetimeout]\*"#
    ) == [
        .choiceTimeout(.milliseconds(1500)),
        .choiceTimeout(.disabled),
        .choiceTimeout(.defaultValue),
        .choiceTimeout(.disabled)
    ])
}

@Test
func `parses balloon playback controls`() {
    #expect(SakuraScriptParser().parse(
        #"\![set,balloontimeout,1200]\![set,balloontimeout,0]\![set,balloontimeout]\![set,balloonwait,1.5]\![set,balloonwait,75%]\![set,balloonwait,20ms]\![set,balloonwait]\![set,balloonoffset,@100,-50]\![set,balloonalign,top]\![set,balloonalign,invalid]\![set,balloonmarker,更新中]\![set,balloonmarker]\![set,balloonnum,download.zip,2,5]\![set,balloonnum,,,]\![set,serikotalk,false]\![set,serikotalk,true]\![set,autoscroll,disable]\![set,autoscroll,enable]"#
    ) == [
        .balloonTimeout(.milliseconds(1200)),
        .balloonTimeout(.disabled),
        .balloonTimeout(.defaultValue),
        .balloonWait(.multiplier(1.5)),
        .balloonWait(.multiplier(0.75)),
        .balloonWait(.milliseconds(20)),
        .balloonWait(.defaultValue),
        .balloonOffset(
            x: SakuraScriptBalloonCoordinate(value: 100, isRelative: true),
            y: SakuraScriptBalloonCoordinate(value: -50, isRelative: false)
        ),
        .balloonAlignment(.top),
        .balloonAlignment(.none),
        .balloonMarker("更新中"),
        .balloonMarker(""),
        .balloonNumber(file: "download.zip", current: "2", maximum: "5"),
        .balloonNumber(file: "", current: "", maximum: ""),
        .serikoTalk(false),
        .serikoTalk(true),
        .autoscroll(false),
        .autoscroll(true)
    ])
}

@Test
func `parses tray balloons for the menu bar`() {
    #expect(SakuraScriptParser().parse(
        #"\![set,trayballoon,--text=1行目,--text=2行目,--title=更新,--icon=info,--timeout=20]"#
    ) == [
        .trayBalloon(.init(title: "更新", text: "1行目\n2行目", icon: "info", timeoutSeconds: 20))
    ])
    #expect(SakuraScriptParser().parse(
        #"\![set,trayballoon,--title=本文なし]"#
    ) == [.unknown(#"\![set,trayballoon,--title=本文なし]"#)])
}

@Test
func `parses surface alpha transitions`() {
    #expect(SakuraScriptParser().parse(
        #"\![set,alpha,50]\![set,alpha,200,--time=300,--wait]\![set,alpha,-1,250]"#
    ) == [
        .surfaceAlpha(percent: 50, durationMilliseconds: 0, waitsForCompletion: false),
        .surfaceAlpha(percent: 100, durationMilliseconds: 300, waitsForCompletion: true),
        .surfaceAlpha(percent: nil, durationMilliseconds: 250, waitsForCompletion: false)
    ])
}

@Test
func `parses surface scaling transitions`() {
    #expect(SakuraScriptParser().parse(
        #"\![set,scaling,50]\![set,scaling,-100,75,--time=300,--wait]\![set,scaling,125,80,250]"#
    ) == [
        .surfaceScaling(
            horizontalPercent: 50,
            verticalPercent: 50,
            durationMilliseconds: 0,
            waitsForCompletion: false
        ),
        .surfaceScaling(
            horizontalPercent: -100,
            verticalPercent: 75,
            durationMilliseconds: 300,
            waitsForCompletion: true
        ),
        .surfaceScaling(
            horizontalPercent: 125,
            verticalPercent: 80,
            durationMilliseconds: 250,
            waitsForCompletion: false
        )
    ])
}

@Test
func `parses desktop alignment aliases and directions`() {
    #expect(SakuraScriptParser().parse(
        #"\![set,alignmentondesktop,bottom]\![set,alignmenttodesktop,top]\![set,alignmenttodesktop,left]\![set,alignmenttodesktop,right]\![set,alignmenttodesktop,free]\![set,alignmenttodesktop,default]"#
    ) == [
        .desktopAlignment(.bottom),
        .desktopAlignment(.top),
        .desktopAlignment(.left),
        .desktopAlignment(.right),
        .desktopAlignment(.free),
        .desktopAlignment(.defaultValue)
    ])
}

@Test
func `parses window position reset commands`() {
    #expect(SakuraScriptParser().parse(
        #"\![execute,resetwindowpos]\![execute,resetballoonpos]"#
    ) == [
        .resetWindowPositions,
        .resetBalloonPositions
    ])
}

@Test
func `parses automatic line break and partial clear commands`() {
    #expect(SakuraScriptParser().parse(#"\n[half]\n[150]\n[75%]"#) == [
        .lineBreak(scale: 0.5),
        .lineBreak(scale: 1.5),
        .lineBreak(scale: 0.75)
    ])
    #expect(SakuraScriptParser().parse(
        #"\_n折返しなし\_n\c[char,3]\c[char,2,4]\c[line,1]\c[line,2,3]"#
    ) == [
        .automaticLineBreak,
        .text("折返しなし"),
        .automaticLineBreak,
        .partialClear(unit: .character, count: 3, start: nil),
        .partialClear(unit: .character, count: 2, start: 4),
        .partialClear(unit: .line, count: 1, start: nil),
        .partialClear(unit: .line, count: 2, start: 3)
    ])
}

@Test
func `parses numeric balloon cursor moves`() {
    #expect(SakuraScriptParser().parse(#"\_l[40]\_l[0,0]\_l[,@12]\_l[@-30,]\_l[1.5em,@+70%]\_l[2lh,]"#) == [
        .cursorMove(
            x: SakuraScriptBalloonCoordinate(value: 40, isRelative: false),
            y: nil
        ),
        .cursorMove(
            x: SakuraScriptBalloonCoordinate(value: 0, isRelative: false),
            y: SakuraScriptBalloonCoordinate(value: 0, isRelative: false)
        ),
        .cursorMove(
            x: nil,
            y: SakuraScriptBalloonCoordinate(value: 12, isRelative: true)
        ),
        .cursorMove(
            x: SakuraScriptBalloonCoordinate(value: -30, isRelative: true),
            y: nil
        ),
        .cursorMove(
            x: SakuraScriptBalloonCoordinate(value: 1.5, isRelative: false, unit: .em),
            y: SakuraScriptBalloonCoordinate(value: 70, isRelative: true, unit: .percent)
        ),
        .cursorMove(
            x: SakuraScriptBalloonCoordinate(value: 2, isRelative: false, unit: .lineHeight),
            y: nil
        )
    ])
}

@Test
func `parses balloon repaint and movement locks`() {
    #expect(SakuraScriptParser().parse(
        #"\![lock,balloonrepaint]\![lock,balloonrepaint,manual]\![unlock,balloonrepaint]\![lock,balloonmove]\![unlock,balloonmove]"#
    ) == [
        .balloonRepaintLock(locked: true, manual: false),
        .balloonRepaintLock(locked: true, manual: true),
        .balloonRepaintLock(locked: false, manual: false),
        .balloonMoveLock(true),
        .balloonMoveLock(false)
    ])
}

@Test
func `parses time critical sections`() {
    #expect(SakuraScriptParser().parse(#"通常\t抑止中\e"#) == [
        .text("通常"),
        .timeCritical,
        .text("抑止中"),
        .end
    ])
}

@Test
func `parses synchronized scope sections`() {
    #expect(SakuraScriptParser().parse(#"\_s両方\_s\_s[0,2,3]複数\_s"#) == [
        .synchronizeScopes(nil),
        .text("両方"),
        .synchronizeScopes(nil),
        .synchronizeScopes([0, 2, 3]),
        .text("複数"),
        .synchronizeScopes(nil)
    ])
}

@Test
func `parses surface animation commands`() {
    #expect(SakuraScriptParser().parse(
        #"\i[blink]\i[12,wait]\![anim,clear,12]\![anim,stop,3]\![anim,pause,12]\![anim,resume,12]\![anim,offset,blink,4,-2]\![lock,repaint]\![unlock,repaint]\__w[animation,12]"#
    ) == [
        .animation(identifier: "blink", waitsForCompletion: false),
        .animation(identifier: "12", waitsForCompletion: true),
        .stopAnimation("12"),
        .stopAnimation("3"),
        .pauseAnimation("12"),
        .resumeAnimation("12"),
        .offsetAnimation(identifier: "blink", x: 4, y: -2),
        .repaintLock(locked: true, manual: false),
        .repaintLock(locked: false, manual: false),
        .waitForAnimation("12")
    ])
}

@Test
func `parses dynamic surface animation additions`() {
    #expect(SakuraScriptParser().parse(
        #"\![anim,add,overlay,10,2,3,40,11,4,5,60,always]\![anim,add,overlayfast,12]\![anim,add,base,20]\![anim,add,move,8,-4]\![anim,add,text,1,2,120,30,hello,500,255,128,0,14,Helvetica]"#
    ) == [
        .addAnimation(.surfaces(method: "overlay", frames: [
            .init(surfaceID: 10, x: 2, y: 3, durationMilliseconds: 40),
            .init(surfaceID: 11, x: 4, y: 5, durationMilliseconds: 60)
        ], repeats: true)),
        .addAnimation(.surfaces(method: "overlayfast", frames: [.init(surfaceID: 12)], repeats: false)),
        .addAnimation(.surfaces(method: "base", frames: [.init(surfaceID: 20)], repeats: false)),
        .addAnimation(.move(x: 8, y: -4)),
        .addAnimation(.text(
            x: 1, y: 2, width: 120, height: 30, text: "hello", durationMilliseconds: 500,
            color: (red: 255, green: 128, blue: 0), fontSize: 14, fontName: "Helvetica"
        ))
    ])
}

@Test
func `decodes UCS-2 ASCII and common entity references`() {
    #expect(SakuraScriptParser().parse(#"\_u[0x22EE]\_u[12354]\_m[0x41]\_m[66]\&[amp]\&[lt]\&[quot]"#) == [
        .text("⋮"),
        .text("あ"),
        .text("A"),
        .text("B"),
        .text("&"),
        .text("<"),
        .text("\"")
    ])
}

@Test
func `rejects invalid encoded characters`() {
    #expect(SakuraScriptParser().parse(#"\_u[0xD800]\_u[0x10000]\_m[128]\&[unknown]"#) == [
        .unknown("\\_u"),
        .unknown("\\_u"),
        .unknown("\\_m"),
        .unknown("\\&")
    ])
}

@Test
func `parses raised events`() {
    #expect(SakuraScriptParser().parse(#"before\![raise,OnRaised,arg]after"#) == [
        .text("before"),
        .raisedEvent(id: "OnRaised", arguments: ["arg"]),
        .text("after")
    ])
}

@Test
func `parses online user break and sync object controls`() {
    #expect(SakuraScriptParser().parse(
        #"\![enter,onlinemode]\![leave,onlinemode]\![enter,nouserbreakmode]\![leave,nouserbreakmode]\![set,syncobject,ready]\![wait,syncobject,ready,--timeout=250]\![reset,syncobject,ready]"#
    ) == [
        .onlineMode(true),
        .onlineMode(false),
        .noUserBreakMode(true),
        .noUserBreakMode(false),
        .syncObjectSet("ready"),
        .syncObjectWait(name: "ready", timeoutMilliseconds: 250),
        .syncObjectReset("ready")
    ])
}

@Test
func `parses content actions`() {
    #expect(SakuraScriptParser().parse(#"\+\_+\![change,ghost,Ria]\![call,ghost,Emily]\![change,shell,master]\![change,balloon,origin]\![updatebymyself]\![update,balloon]\![update,platform]\![update,ghost+shell+balloon]\![updateother,--plugin=clock,--headline=news,--option=checkonly]\![execute,headline,recall]"#) == [
        .contentAction(.randomGhost),
        .contentAction(.nextGhost),
        .contentAction(.changeGhost("Ria")),
        .contentAction(.callGhost("Emily")),
        .contentAction(.changeShell("master")),
        .contentAction(.changeBalloon("origin")),
        .contentAction(.updateGhost),
        .contentAction(.updateBalloon),
        .contentAction(.updatePlatform),
        .contentAction(.updateTargets(["ghost", "shell", "balloon"])),
        .contentAction(.updateOther(["--plugin=clock", "--headline=news", "--option=checkonly"])),
        .contentAction(.headline("recall"))
    ])
}

@Test
func `parses content changes that explicitly raise menu events`() {
    #expect(SakuraScriptParser().parse(
        #"\![change,ghost,Ria,--option=raise-event]\![call,ghost,Emily,--option=raise-event]\![change,shell,master,--option=raise-event]"#
    ) == [
        .contentAction(.changeGhostWithEvent("Ria")),
        .contentAction(.callGhostWithEvent("Emily")),
        .contentAction(.changeShellWithEvent("master"))
    ])
}

@Test
func `parses notification and timer events`() {
    #expect(SakuraScriptParser().parse(#"\![notify,OnNotice,a]\![timerraise,5000,1,OnOnce,b]\![timernotify,1000,0,OnRepeat,c]\![timerraise,0,1,OnOnce]"#) == [
        .notifyEvent(id: "OnNotice", arguments: ["a"]),
        .timerEvent(milliseconds: 5000, repeats: false, reflectsResponse: true, id: "OnOnce", arguments: ["b"]),
        .timerEvent(milliseconds: 1000, repeats: true, reflectsResponse: false, id: "OnRepeat", arguments: ["c"]),
        .timerEvent(milliseconds: 0, repeats: false, reflectsResponse: true, id: "OnOnce", arguments: [])
    ])
}

@Test
func `parses other ghost events`() {
    #expect(SakuraScriptParser().parse(#"\![raiseother,Emily,OnPing,a]\![notifyother,__SYSTEM_ALL_GHOST__,OnNotice,b]"#) == [
        .otherEvent(target: "Emily", id: "OnPing", arguments: ["a"], reflectsResponse: true),
        .otherEvent(
            target: "__SYSTEM_ALL_GHOST__",
            id: "OnNotice",
            arguments: ["b"],
            reflectsResponse: false
        )
    ])
}

@Test
func `parses sound commands`() {
    #expect(SakuraScriptParser().parse(#"\8[chime.wav]\_v[voice.mp3]\_V\![sound,loop,bgm.mp3]\![sound,pause]\![sound,resume]\![sound,stop]"#) == [
        .sound(.play(file: "chime.wav", loop: false, options: [])),
        .sound(.play(file: "voice.mp3", loop: false, options: [])),
        .sound(.wait),
        .sound(.play(file: "bgm.mp3", loop: true, options: [])),
        .sound(.pause),
        .sound(.resume),
        .sound(.stop)
    ])
    #expect(SakuraScriptParser().parse(#"\![sound,pause,sound\effect.wav]\![sound,resume,music.wav]\![sound,stop,music.wav]"#) == [
        .sound(.pause(file: #"sound\effect.wav"#)),
        .sound(.resume(file: "music.wav")),
        .sound(.stop(file: "music.wav"))
    ])
}

@Test
func `parses sound loading and options`() {
    #expect(SakuraScriptParser().parse(#"\![sound,load,bgm.mp3,--volume=40]\![sound,play,bgm.mp3,--balance=-20,--rate=120]\![sound,option,bgm.mp3,--seektime=1500]"#) == [
        .sound(.load(file: "bgm.mp3", options: ["--volume=40"])),
        .sound(.play(file: "bgm.mp3", loop: false, options: ["--balance=-20", "--rate=120"])),
        .sound(.option(file: "bgm.mp3", options: ["--seektime=1500"]))
    ])
}

@Test
func `parses choices anchors and quoted arguments`() {
    let tokens = SakuraScriptParser().parse(
        #"\q[選択肢,OnChoice,"a,b"] \_a[OnAnchor,arg]リンク\_a"#
    )

    #expect(tokens == [
        .choice(label: "選択肢", id: "OnChoice", arguments: ["a,b"]),
        .text(" "),
        .anchorStart(id: "OnAnchor", arguments: ["arg"]),
        .text("リンク"),
        .anchorEnd
    ])
}

@Test
func `preserves direct scripts in regular and ranged choices`() {
    #expect(SakuraScriptParser().parse(#"\q[実行,script:\0通常\e]\__q[script:\0範囲\e]実行\__q"#) == [
        .choice(label: "実行", id: #"script:\0通常\e"#, arguments: []),
        .choiceStart(id: #"script:\0範囲\e"#, arguments: []),
        .text("実行"),
        .choiceEnd
    ])
}

@Test
func `parses embedded SHIORI events`() {
    #expect(SakuraScriptParser().parse(#"\![embed,OnCallSurface,5]\![embedrestart,OnFrame,1]"#) == [
        .embeddedEvent(id: "OnCallSurface", arguments: ["5"]),
        .restartingEmbeddedEvent(id: "OnFrame", arguments: ["1"])
    ])
}

@Test
func `consumes anchor display marker without leaking question marks`() {
    let tokens = SakuraScriptParser().parse(#"\_a[https://example.test/]News\_a"#)

    #expect(tokens == [
        .anchorStart(id: "https://example.test/", arguments: []),
        .text("News"),
        .anchorEnd
    ])
}

@Test
func `preserves SakuraScript commands inside literal sections`() {
    #expect(SakuraScriptParser().parse(#"before\_?\1\n%month\_?middle\_!\s[10]\e\_!after"#) == [
        .text("before"),
        .text(#"\1\n%month"#),
        .text("middle"),
        .text(#"\s[10]\e"#),
        .text("after")
    ])
}

@Test
func `treats an unterminated literal section as text through the end`() {
    #expect(SakuraScriptParser().parse(#"\_?\1still literal"#) == [
        .text(#"\1still literal"#)
    ])
}

@Test
func `parses balloon marker command`() {
    #expect(SakuraScriptParser().parse(#"\![*]\q[選択肢,OnChoice]"#) == [
        .marker,
        .choice(label: "選択肢", id: "OnChoice", arguments: [])
    ])
}

@Test
func `parses close ghost, AITalk, stayontop and windowstate commands`() {
    #expect(SakuraScriptParser().parse(#"\-\a\v\![set,windowstate,stayontop]\![set,windowstate,!stayontop]"#) == [
        .contentAction(.closeGhost),
        .raisedEvent(id: "OnAITalk", arguments: []),
        .stayOnTop(true),
        .stayOnTop(true),
        .stayOnTop(false)
    ])
}

@Test
func `parses rss-get and rss-post commands`() {
    #expect(SakuraScriptParser().parse(
        #"\![execute,rss-get,https://example.test/feed.xml,--async=OnFeedLoaded]\![execute,rss-post,https://example.test/rss,--param=q=news]"#
    ) == [
        .http(SakuraScriptHTTPRequest(
            method: "GET",
            url: "https://example.test/feed.xml",
            eventID: "OnFeedLoaded",
            waitsForCompletion: false,
            isFeed: true
        )),
        .http(SakuraScriptHTTPRequest(
            method: "POST",
            url: "https://example.test/rss",
            eventID: nil,
            waitsForCompletion: false,
            parameters: ["q=news"],
            isFeed: true
        ))
    ])
}

@Test
func `parses http cancellation and inputbox close commands`() {
    #expect(SakuraScriptParser().parse(
        #"\![cancel,http,https://example.test/file.zip]\![cancel,http]\![close,inputbox,OnNameInput]\![close,inputbox,__SYSTEM_ALL_INPUT__]"#
    ) == [
        .cancelHTTP(url: "https://example.test/file.zip"),
        .cancelHTTP(url: nil),
        .closeInputBox(id: "OnNameInput"),
        .closeInputBox(id: "__SYSTEM_ALL_INPUT__")
    ])
}

@Test
func `parses other ghost timer commands and cancellation`() {
    #expect(SakuraScriptParser().parse(
        #"\![timerraiseother,30000,0,Emily,OnRoastedPotato,sweet potato]\![timerraiseother,0,1,Emily]\![timernotifyother,1000,1,*,OnPing]"#
    ) == [
        .otherTimerEvent(
            target: "Emily",
            milliseconds: 30000,
            repeats: true,
            reflectsResponse: true,
            id: "OnRoastedPotato",
            arguments: ["sweet potato"]
        ),
        .otherTimerEvent(
            target: "Emily",
            milliseconds: 0,
            repeats: false,
            reflectsResponse: true,
            id: "",
            arguments: []
        ),
        .otherTimerEvent(
            target: "*",
            milliseconds: 1000,
            repeats: false,
            reflectsResponse: false,
            id: "OnPing",
            arguments: []
        )
    ])
}

@Test
func `parses install and archive execution commands`() {
    #expect(SakuraScriptParser().parse(
        #"\![execute,install,path,/tmp/test.nar]\![execute,install,url,https://example.test/ghost.nar,nar]\![execute,extractarchive,/tmp/a.zip,/tmp/dest,--event=OnExtractComplete,--password=secret]\![execute,compressarchive,/tmp/out.zip,/tmp/src]"#
    ) == [
        .contentAction(.install(.path("/tmp/test.nar"))),
        .contentAction(.install(.url("https://example.test/ghost.nar", type: "nar"))),
        .archive(.extract(
            archivePath: "/tmp/a.zip",
            destinationPath: "/tmp/dest",
            eventID: "OnExtractComplete",
            password: "secret"
        )),
        .archive(.compress(
            archivePath: "/tmp/out.zip",
            sourceDirectoryPath: "/tmp/src",
            eventID: nil,
            password: nil
        ))
    ])
}

@Test
func `parses expanded HTML and XML entity references`() {
    #expect(SakuraScriptParser().parse(
        #"\&[yen]\&[copy]\&[trade]\&[euro]\&[half_solidus]\&[deg]\&[plusmn]\&[hellip]"#
    ) == [
        .text("¥"),
        .text("©"),
        .text("™"),
        .text("€"),
        .text("/"),
        .text("°"),
        .text("±"),
        .text("…")
    ])
}

@Test
func `parses other ghost talk and surface change commands`() {
    #expect(SakuraScriptParser().parse(
        #"\![otherghosttalk,Emily,\0\s[0]こんにちは]\![othersurfacechange,Emily,0,10]"#
    ) == [
        .otherGhostTalk(target: "Emily", script: #"\0\s[0]こんにちは"#),
        .otherSurfaceChange(target: "Emily", scope: 0, surfaceID: 10)
    ])
}

@Test
func `parses communicatebox and teachbox commands`() {
    #expect(SakuraScriptParser().parse(
        #"\![open,communicatebox,おはよう]\![open,teachbox]"#
    ) == [
        .communicateBox(initialValue: "おはよう"),
        .teachBox(initialValue: "")
    ])
}

@Test
func `parses reload content actions and createnar commands`() {
    #expect(SakuraScriptParser().parse(
        #"\![reload,ghost]\![reload,shell]\![reload,balloon]\![reloadsurface]\![reload,surface]\![reload,shiori]\![reload,makoto]\![reload,descript]\![reload,descript,shell balloon headline plugin calendar skin]\![execute,createnar,/tmp/out.nar,/tmp/target,--event=OnExported]"#
    ) == [
        .contentAction(.reloadGhost),
        .contentAction(.reloadShell),
        .contentAction(.reloadBalloon),
        .contentAction(.reloadShell),
        .contentAction(.reloadShell),
        .contentAction(.reloadShiori),
        .contentAction(.reloadMakoto),
        .contentAction(.reloadGhost),
        .contentAction(.reloadHeadlines),
        .contentAction(.reloadPlugins),
        .contentAction(.reloadCalendarSkins),
        .contentAction(.reloadShell),
        .contentAction(.reloadBalloon),
        .contentAction(.reloadHeadlines),
        .contentAction(.reloadPlugins),
        .contentAction(.reloadCalendarSkins),
        .archive(.createNar(
            narPath: "/tmp/out.nar",
            sourceDirectoryPath: "/tmp/target",
            eventID: "OnExported"
        ))
    ])
}

@Test
func `parses standard createnar command without a destination`() {
    #expect(SakuraScriptParser().parse(#"\![execute,createnar]"#) == [
        .archive(.createNar(narPath: nil, sourceDirectoryPath: nil, eventID: nil))
    ])
}

@Test
func `parses negative balloon surface ID for hiding balloon`() {
    #expect(SakuraScriptParser().parse(#"\b[-1]"#) == [
        .balloonSurface(-1)
    ])
}

@Test
func `parses character separation and approach commands`() {
    #expect(SakuraScriptParser().parse(#"\4\5"#) == [
        .separateCharacters,
        .approachCharacters
    ])
}

@Test
func `parses old format choice commands with and without marker`() {
    #expect(SakuraScriptParser().parse(#"\q[0][はい]\q*[1][いいえ]\q2[talkinterval][普通]"#) == [
        .choice(label: "はい", id: "0", arguments: []),
        .lineBreak(scale: nil),
        .marker,
        .choice(label: "いいえ", id: "1", arguments: []),
        .lineBreak(scale: nil),
        .choice(label: "普通", id: "talkinterval", arguments: []),
        .lineBreak(scale: nil)
    ])
}

@Test
func `parses move commands`() {
    #expect(SakuraScriptParser().parse(#"\![move,100,200,1000]\![moveasync,--X=50,--Y=60,--time=500]"#) == [
        .moveSurface(x: 100, y: 200, time: 1000, isAsync: false, options: ["100", "200", "1000"]),
        .moveSurface(x: 50, y: 60, time: 500, isAsync: true, options: ["--X=50", "--Y=60", "--time=500"])
    ])
}

@Test
func `parses collision display mode commands`() {
    #expect(SakuraScriptParser().parse(
        #"\![enter,collisionmode]\![enter,collisionmode,rect]\![leave,collisionmode]"#
    ) == [
        .collisionMode(enabled: true, showsNames: true),
        .collisionMode(enabled: true, showsNames: false),
        .collisionMode(enabled: false, showsNames: true)
    ])
}

@Test
func `parses passive and induction mode commands`() {
    #expect(SakuraScriptParser().parse(
        #"\![enter,passivemode]\![leave,passivemode]\![enter,inductionmode]\![leave,inductionmode]"#
    ) == [
        .interactionMode(.passive, enabled: true),
        .interactionMode(.passive, enabled: false),
        .interactionMode(.induction, enabled: true),
        .interactionMode(.induction, enabled: false)
    ])
}

@Test
func `parses open ui dialog and utility commands`() {
    #expect(SakuraScriptParser().parse(
        #"\![open,configurationdialog]\![open,readme]\![open,help]\![open,terms]\![open,file,/tmp/a.txt]\![open,folder,/tmp]\![execute,dumpsurface,/tmp/out,1,"surface0-2,!surface1",dump,OnDumped,1]\![execute,createupdatedata,/tmp/dir,--event=OnUpdated]"#
    ) == [
        .contentAction(.openConfigurationDialog(nil)),
        .contentAction(.openReadme),
        .contentAction(.openHelp),
        .contentAction(.openTerms),
        .contentAction(.openFile("/tmp/a.txt")),
        .contentAction(.openFolder("/tmp")),
        .archive(.dumpSurface(.init(
            directoryPath: "/tmp/out", scope: 1, surfaceList: "surface0-2,!surface1",
            prefix: "dump", eventID: "OnDumped", cropsFromZero: true
        ))),
        .archive(.createUpdateData(outputPath: "/tmp/dir", eventID: "OnUpdated"))
    ])
}

@Test
func `parses AI graph open and reload commands`() {
    #expect(SakuraScriptParser().parse(#"\![open,aigraph]\![reload,aigraph]"#) == [
        .contentAction(.openAIGraph),
        .contentAction(.reloadAIGraph)
    ])
}

@Test
func `parses window minimization wallpaper and settings pane commands`() {
    #expect(SakuraScriptParser().parse(
        #"\![set,windowstate,minimize]\![save,wallpaper]\![restore,wallpaper]\![set,wallpaper,image.png,fit]\![set,wallpaper,--file=other.png,--position=fill,--color=navy]\![open,configurationdialog,talk]"#
    ) == [
        .contentAction(.minimizeWindows),
        .contentAction(.saveWallpaper),
        .contentAction(.restoreWallpaper),
        .contentAction(.setWallpaper(.init(file: "image.png", position: "fit"))),
        .contentAction(.setWallpaper(.init(file: "other.png", position: "fill", color: "navy"))),
        .contentAction(.openConfigurationDialog("talk"))
    ])
}

@Test
func `parses system dialog commands and options`() {
    #expect(SakuraScriptParser().parse(
        #"\![open,dialog,open,--title=辞書,--dir=/tmp,--filter=辞書|*.dic,--id=OnPick]\![open,dialog,save,--name=test,--ext=txt,--id=save1]\![open,dialog,folder,--id=folder1]\![open,dialog,color,--color=255 0 128,--id=color1]\![close,dialog,__SYSTEM_ALL_DIALOG__]"#
    ) == [
        .systemDialog(.init(
            kind: .open, id: "OnPick", title: "辞書", directory: "/tmp", filter: "辞書|*.dic"
        )),
        .systemDialog(.init(kind: .save, id: "save1", fileExtension: "txt", name: "test")),
        .systemDialog(.init(kind: .folder, id: "folder1")),
        .systemDialog(.init(kind: .color, id: "color1", color: "255 0 128")),
        .closeSystemDialog(id: "__SYSTEM_ALL_DIALOG__")
    ])
}

@Test
func `parses createupdatedata without arguments for the current ghost`() {
    #expect(SakuraScriptParser().parse(#"\![execute,createupdatedata]"#) == [
        .archive(.createUpdateData(outputPath: nil, eventID: nil))
    ])
}

@Test
func `parses async sound playback and sound wait commands`() {
    #expect(SakuraScriptParser().parse(#"\_v[test.wav]\_V"#) == [
        .sound(.play(file: "test.wav", loop: false, options: [])),
        .sound(.wait)
    ])
}

@Test
func `parses inline balloon image commands`() {
    #expect(SakuraScriptParser().parse(#"\_b[test.png,inline]\_b[sample.png,inline,opaque]"#) == [
        .inlineImage(path: "test.png", isOpaque: false, options: []),
        .inlineImage(path: "sample.png", isOpaque: true, options: ["opaque"])
    ])
    #expect(SakuraScriptParser().parse(#"\_b[test.png,50,100]\_b[sample.png,-5,20,--option=opaque]"#) == [
        .positionedImage(path: "test.png", x: 50, y: 100, isOpaque: false, options: []),
        .positionedImage(path: "sample.png", x: -5, y: 20, isOpaque: true, options: ["--option=opaque"])
    ])
}

@Test
func `parses zorder and sticky window commands`() {
    #expect(SakuraScriptParser().parse(
        #"\![set,zorder,1,0]\![reset,zorder]\![set,sticky-window,1,0]\![reset,sticky-window]"#
    ) == [
        .setZOrder(["1", "0"]),
        .resetZOrder,
        .setStickyWindows([1, 0]),
        .resetStickyWindows
    ])
}

@Test
func `parses fixed position commands`() {
    #expect(SakuraScriptParser().parse(
        #"\![set,position,120,-30,1]\![reset,position]"#
    ) == [
        .setPosition(x: 120, y: -30, scope: 1),
        .resetPosition
    ])
}

@Test
func `parses plugin raise and notify commands`() {
    #expect(SakuraScriptParser().parse(
        #"\![raiseplugin,clock,OnAlarm,one,two]\![notifyplugin,clock,OnQuiet]"#
    ) == [
        .pluginEvent(target: "clock", id: "OnAlarm", arguments: ["one", "two"], reflectsResponse: true),
        .pluginEvent(target: "clock", id: "OnQuiet", arguments: [], reflectsResponse: false)
    ])
}

@Test
func `parses cross ghost notification modes`() {
    #expect(SakuraScriptParser().parse(
        #"\![set,otherghosttalk,before]\![set,otherghosttalk,true]\![set,otherghosttalk,false]\![set,othersurfacechange,true]"#
    ) == [
        .otherGhostTalkMode(.before),
        .otherGhostTalkMode(.after),
        .otherGhostTalkMode(.disabled),
        .otherSurfaceChangeNotifications(true)
    ])
}

@Test
func `parses recycle bin and screen selection commands`() {
    #expect(SakuraScriptParser().parse(
        #"\![execute,emptyrecyclebin]\![enter,selectrect]\![leave,selectrect]"#
    ) == [
        .emptyRecycleBin,
        .selectRectangle(enabled: true),
        .selectRectangle(enabled: false)
    ])
}

@Test
func `parses HTTP progress and streaming options`() {
    #expect(SakuraScriptParser().parse(
        #"\![execute,http-get,https://example.com/feed,--async=download,--nofile,--progress-notify,--streaming=sse]"#
    ) == [
        .http(.init(
            method: "GET",
            url: "https://example.com/feed",
            eventID: "download",
            waitsForCompletion: false,
            output: .memory(characterEncoding: nil),
            notifiesProgress: true,
            streamingMode: "sse"
        ))
    ])
}

@Test
func `parses mail check commands`() {
    #expect(SakuraScriptParser().parse(#"\![biff]\![biff,work]"#) == [
        .checkMail(account: nil),
        .checkMail(account: "work")
    ])
}

@Test
func `parses component lifecycle and SHIORI debug commands`() {
    #expect(SakuraScriptParser().parse(
        #"\![unload,shiori]\![load,shiori]\![unload,makoto]\![load,makoto]\![set,shioridebugmode,true]\![set,shioridebugmode,false]"#
    ) == [
        .componentLifecycle(component: .shiori, loads: false),
        .componentLifecycle(component: .shiori, loads: true),
        .componentLifecycle(component: .makoto, loads: false),
        .componentLifecycle(component: .makoto, loads: true),
        .shioriDebugMode(true),
        .shioriDebugMode(false)
    ])
}

@Test
func `parses plugin timers and macOS content commands`() {
    #expect(SakuraScriptParser().parse(
        #"\![timerraiseplugin,1000,0,clock,OnTick,arg]\![timernotifyplugin,0,1,clock,OnTick]\![change,calendarskin,Simple]\![set,tasktrayicon,status.png,Talking]\![set,tasktrayicon,blink.ico,Blink,--duration=80,--runcount=3]"#
    ) == [
        .pluginTimerEvent(
            target: "clock",
            milliseconds: 1000,
            repeats: true,
            reflectsResponse: true,
            id: "OnTick",
            arguments: ["arg"]
        ),
        .pluginTimerEvent(
            target: "clock",
            milliseconds: 0,
            repeats: false,
            reflectsResponse: false,
            id: "OnTick",
            arguments: []
        ),
        .contentAction(.changeCalendarSkin("Simple")),
        .contentAction(.setTaskTrayIcon(
            file: "status.png", tooltip: "Talking", durationMilliseconds: nil, runCount: nil
        )),
        .contentAction(.setTaskTrayIcon(
            file: "blink.ico", tooltip: "Blink", durationMilliseconds: 80, runCount: 3
        ))
    ])
}

@Test
func `parses iCalendar schedule and file watch commands`() {
    #expect(SakuraScriptParser().parse(
        #"\![execute,ical-get,https://example.com/calendar.ics,--async=OnCalendar,--limit=5,--progress-notify]\![cancel,ical,https://example.com/calendar.ics]"#
    ) == [
        .http(.init(
            method: "GET",
            url: "https://example.com/calendar.ics",
            eventID: "OnCalendar",
            waitsForCompletion: false,
            options: ["--async=OnCalendar", "--limit=5", "--progress-notify"],
            isCalendar: true,
            notifiesProgress: true
        )),
        .cancelHTTP(url: "https://example.com/calendar.ics")
    ])
    #expect(SakuraScriptParser().parse(
        #"\![execute,schedule-add,--uid=test,--summary=予定,--start=20260920,--event=OnAdded]\![execute,schedule-delete,test,--event=OnDeleted]\![execute,schedule-get,--limit=3,--event=OnSchedules]"#
    ) == [
        .schedule(.add(options: ["uid": "test", "summary": "予定", "start": "20260920", "event": "OnAdded"])),
        .schedule(.delete(uid: "test", eventID: "OnDeleted")),
        .schedule(.get(options: ["limit": "3", "event": "OnSchedules"]))
    ])
    #expect(SakuraScriptParser().parse(
        #"\![execute,filewatch,config.json,--async=OnConfigChanged,--debounce=250]\![cancel,filewatch,config.json]"#
    ) == [
        .fileWatch(.start(path: "config.json", eventID: "OnConfigChanged", debounceMilliseconds: 250)),
        .fileWatch(.cancel(path: "config.json"))
    ])
}

@Test func `dump commands mix named and positional arguments without losing quoted commas`() {
    let parser = SakuraScriptParser()
    let surface = parser.parse(#"\![execute,dumpsurface,dump,--scope=1,"--surface=0,2-4",--prefix=test,--async=OnDump,--fromzero=true]"#)
    #expect(surface == [.archive(.dumpSurface(.init(directoryPath: "dump", scope: 1, surfaceList: "0,2-4", prefix: "test", eventID: "OnDump", cropsFromZero: true)))])
    let balloon = parser.parse(#"\![execute,dumpballoon,--dir=dump,--scope=2,--prefix=view,--event=OnDump,"--hide=balloonmarker,balloonnum"]"#)
    #expect(balloon == [.archive(.dumpBalloon(.init(arguments: ["--dir=dump", "--scope=2", "--prefix=view", "--event=OnDump", "--hide=balloonmarker,balloonnum"])))])
    #expect(SakuraScriptDumpBalloonCommand(arguments: ["dump", "1", "", "OnReady"]).prefix == "balloon")
    #expect(parser.splitArguments(#"dump,1,"0,2",prefix"#) == ["dump", "1", "0,2", "prefix"])
}

@Test func `parses textarea options without collapsing byte one line separators`() {
    let tokens = SakuraScriptParser().parse("\\![open,textareabox,OnDiary,--text=一行目\u{1}二行目,--placeholder=案内\u{1}続き,--limit=40,--reference=extra,--balloon=5,--option=noclose,--option=noclear]\\![close,textareabox,OnDiary]\\![close,inputbox,__SYSTEM_ALL_INPUT__]")
    let command = SakuraScriptInputCommand(kind: .textArea, id: "OnDiary", timeoutMilliseconds: nil,
                                           initialValue: "一行目\u{1}二行目", maximumLength: 40, references: ["extra"],
                                           options: ["noclose", "noclear"], balloonID: 5, placeholder: "案内\u{1}続き")
    #expect(tokens == [.inputBox(command), .closeTextAreaBox(id: "OnDiary"), .closeInputBox(id: "__SYSTEM_ALL_INPUT__")])
    #expect(command.keepsOpenAfterSubmit)
    #expect(command.keepsValueAfterSubmit)
    #expect(command.inputTypeName == "textareabox")
    #expect(SakuraScriptParser().parse(#"\![open,inputbox,name,--placeholder=名前]\![open,passwordinput,pw,--placeholder=秘密]"#) == [
        .inputBox(.init(kind: .text, id: "name", timeoutMilliseconds: nil, initialValue: "", placeholder: "名前")),
        .inputBox(.init(kind: .password, id: "pw", timeoutMilliseconds: nil, initialValue: "", placeholder: "秘密"))
    ])
    #expect(SakuraScriptParser().parse("\\![open,textareabox,memo,1000,初期\u{1}値]") == [
        .inputBox(.init(kind: .textArea, id: "memo", timeoutMilliseconds: 1000, initialValue: "初期\u{1}値"))
    ])
}

@Test func `parses osuwari options without changing ordinary alignment`() {
    let script = SakuraScriptParser().parse(#"\![set,alignmenttodesktop,osuwari,--target=fix,--origin=br]\![set,alignmenttodesktop,default]"#)
    #expect(script == [.osuwari(["--target=fix", "--origin=br"]), .desktopAlignment(.defaultValue)])
}
