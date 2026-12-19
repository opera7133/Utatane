import AppKit
import Testing
import UtataneBalloon
import UtataneCore
@testable import UtatanePlatformMacOS
import UtataneRuntime
import UtataneSakuraScript

@MainActor
struct TextInputWindowControllerTests {
    @Test func `teach box reopens after more and advice`() async throws {
        let controller = TextInputWindowController()
        defer { controller.close() }
        var events = [GhostEvent]()
        let task = Task { @MainActor in
            await controller.showTeachBox(initialValue: "hint", appearance: nil, isActive: { true }) { event in
                guard case .shiori("OnTeach", _) = event else { return nil }
                events.append(event)
                switch events.count {
                case 1: return .teachResponse(for: event, status: 311)
                case 2: return .teachResponse(for: event, status: 312)
                default: return .init(script: .init(rawValue: "saved"))
                }
            }
        }
        defer { task.cancel() }
        for (index, text) in ["name", "incorrect", "correct"].enumerated() {
            try await requireEventually { controller.window != nil }
            _ = try #require(controller.window)
            #expect(controller.currentValue == (index == 0 ? "hint" : ""))
            controller.submitCurrent(text)
        }
        #expect(await task.value?.rawValue == "saved")
        #expect(controller.window == nil)
        #expect(events.last == SHIORIEventFactory.teach(history: ["name", "correct"]))
    }

    @Test func `plugin input requests completion before showing and submits to its event owner`() async throws {
        let controller = TextInputWindowController()
        defer { controller.close() }
        var events: [GhostEvent] = []
        let owner = UUID()
        let command = SakuraScriptInputCommand(kind: .text, id: "OnPluginInput", timeoutMilliseconds: nil, initialValue: "")
        let task = Task { @MainActor in
            await controller.showScriptInput(command: command, appearance: nil, ownerID: owner, sendEvent: { event in
                events.append(event)
                if case .shiori("inputbox.autocomplete", _) = event {
                    return .init(rawValue: "候補\u{1}候補\u{1}別の候補")
                }
                return .init(rawValue: "saved")
            }, playResponse: { _ in })
        }
        try await requireEventually { controller.window != nil }
        #expect(controller.currentRequest?.autocompleteValues == ["候補", "別の候補"])
        #expect(controller.currentRequest?.ownerID == owner)
        controller.submitCurrent("入力")
        #expect(await task.value?.rawValue == "saved")
        #expect(events == [.shiori(id: "inputbox.autocomplete", references: [0: "inputbox", 1: "OnPluginInput"]), SHIORIEventFactory.userInput(id: "OnPluginInput", value: "入力")])
    }

    @Test func `plugin reload closes only owned input and stale completion cannot reopen it`() async {
        let controller = TextInputWindowController()
        defer { controller.close() }
        controller.show(.init(title: "Ghost", onCommit: { _ in }))
        controller.closePluginInput()
        #expect(controller.window != nil)
        controller.show(.init(title: "Plugin", ownerID: UUID(), onCommit: { _ in }))
        controller.closePluginInput()
        #expect(controller.window == nil)
        var current = true
        let command = SakuraScriptInputCommand(kind: .password, id: "OnSecret", timeoutMilliseconds: nil, initialValue: "")
        _ = await controller.showScriptInput(command: command, appearance: nil, ownerID: UUID(), isCurrent: { current },
                                             sendEvent: { _ in current = false; return .init(rawValue: "old") }, playResponse: { _ in })
        #expect(controller.window == nil)
    }

    @Test
    func `shows and closes input window`() {
        let controller = TextInputWindowController()
        var committedText: String?
        var cancelled = false

        controller.show(.init(
            id: "test-input",
            title: "テスト入力",
            prompt: "何か入力してください",
            initialValue: "初期値",
            onCommit: { text in
                committedText = text
            },
            onCancel: {
                cancelled = true
            }
        ))

        #expect(committedText == nil)
        #expect(!cancelled)

        controller.close(id: "test-input")
        #expect(cancelled)
    }

    @Test
    func `closes system all input`() {
        let controller = TextInputWindowController()
        var cancelled = false

        controller.show(.init(
            id: "unique-input-id",
            title: "テスト入力",
            onCommit: { _ in },
            onCancel: { cancelled = true }
        ))

        controller.close(id: "__SYSTEM_ALL_INPUT__")
        #expect(cancelled)
    }

    @Test
    func `does not close mismatched ID`() {
        let controller = TextInputWindowController()
        var cancelled = false

        controller.show(.init(
            id: "input-1",
            title: "テスト入力",
            onCommit: { _ in },
            onCancel: { cancelled = true }
        ))

        controller.close(id: "input-2")
        #expect(!cancelled)

        controller.close(id: "input-1")
        #expect(cancelled)
    }

    @Test
    func `persistent input accepts repeated submissions until closed`() {
        let controller = TextInputWindowController()
        var submissions: [String] = []
        var cancelled = false

        controller.show(.init(
            id: "persistent-input",
            title: "継続入力",
            keepsOpenAfterCommit: true,
            onCommit: { submissions.append($0) },
            onCancel: { cancelled = true }
        ))

        controller.submitCurrent("first")
        controller.submitCurrent("second")
        #expect(submissions == ["first", "second"])
        #expect(!cancelled)

        controller.close(id: "persistent-input")
        #expect(cancelled)
    }

    @Test
    func `times out an input window`() async {
        let controller = TextInputWindowController()

        let result = await controller.showPrompt(
            id: "timed-input",
            title: "テスト入力",
            timeoutMilliseconds: 10
        )

        #expect(result == nil)
    }

    @Test
    func `reports timeout separately for SakuraScript input`() async {
        let controller = TextInputWindowController()

        let result = await controller.showInput(
            id: "timed-script-input",
            title: "テスト入力",
            initialValue: "",
            inputKind: .text,
            maximumLength: nil,
            autocompleteValues: [],
            appearance: nil,
            timeoutMilliseconds: 10
        )

        #expect(result == .cancelled(timedOut: true))
    }

    @Test
    func `parses autocomplete values separated by byte one`() {
        let values = TextInputWindowController.autocompleteValues(
            from: "apple\u{1}banana\u{1}apple\u{1}\u{1}cherry"
        )

        #expect(values == ["apple", "banana", "cherry"])
        #expect(TextInputWindowController.autocompleteValues(from: nil).isEmpty)
    }

    @Test
    func `preserves native skin dimensions even when field and buttons need more width`() {
        let balloon = BalloonDefinition(
            directory: URL(filePath: "/tmp/balloon"),
            name: "test",
            originX: 0,
            originY: 0,
            wordWrapPointX: 0,
            wordWrapPointY: 0,
            fontHeight: 12,
            fontColor: BalloonColor(red: 0, green: 0, blue: 0),
            communicateBoxX: 80,
            communicateBoxY: 50,
            communicateBoxWidth: 420,
            communicateBoxHeight: 32
        )
        let appearance = TextInputWindowController.Appearance(balloon: balloon, backgroundImageURL: nil)

        let size = TextInputWindowController.panelSize(
            for: appearance,
            backgroundImageSize: NSSize(width: 400, height: 60)
        )

        #expect(size == NSSize(width: 400, height: 60))
    }

    @Test
    func `compact borderless input remains keyable and renders at its requested size`() throws {
        let controller = TextInputWindowController()
        var cancelled = false
        var appearance: TextInputWindowController.Appearance?
        if let path = ProcessInfo.processInfo.environment["UTATANE_INPUT_BALLOON"] {
            let loader = BalloonLoader()
            let balloon = try loader.load(from: URL(filePath: path))
            let imageID = ProcessInfo.processInfo.environment["UTATANE_INPUT_IMAGE_ID"].flatMap(Int.init) ?? 0
            appearance = .init(balloon: loader.effectiveInputDefinition(for: balloon, id: imageID), backgroundImageURL: loader.inputImageURL(id: imageID, in: balloon))
        }
        controller.show(.init(id: "compact-input", title: "Input", initialValue: "おにいちゃん", appearance: appearance,
                              onCommit: { _ in }, onCancel: { cancelled = true }))
        defer { controller.close() }
        let window = try #require(controller.window)
        #expect(window.canBecomeKey)
        #expect(!window.styleMask.contains(.titled))
        #expect(try #require(window.contentView?.bounds.height) < 100)
        let view = try #require(window.contentView)
        if let appearance, let url = appearance.backgroundImageURL {
            let skin = try TextInputWindowController.loadSkinImage(url, appearance: appearance)
            #expect(view.bounds.size == skin.size)
        }
        view.layoutSubtreeIfNeeded()
        view.display()
        if let path = ProcessInfo.processInfo.environment["UTATANE_INPUT_PREVIEW"] {
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try #require(bitmap.representation(using: .png, properties: [:])).write(to: URL(filePath: path))
        }
        controller.close()
        #expect(cancelled)
    }

    @Test
    func `textarea keeps draft on close and never falls back to a timeout submission`() async {
        let controller = TextInputWindowController()
        var events: [GhostEvent] = []
        let command = SakuraScriptInputCommand(kind: .textArea, id: "memo", timeoutMilliseconds: 10,
                                               initialValue: "draft\u{1}line", references: ["extra"])
        _ = await controller.showTextArea(command: command, appearance: nil, sendEvent: { events.append($0); return nil }, playResponse: { _ in })
        #expect(events == [SHIORIEventFactory.textAreaInputCancel(id: "memo", timedOut: true, value: "draft\nline", additionalReferences: ["extra"])])
        let input = Task { @MainActor in
            await controller.showInput(id: "draft", title: "Input", initialValue: "", inputKind: .textArea,
                                       maximumLength: nil, autocompleteValues: [], appearance: nil, timeoutMilliseconds: nil)
        }
        while controller.window == nil {
            await Task.yield()
        }
        controller.updateCurrentText("edited\ntext")
        controller.close(id: "draft")
        #expect(await input.value == .cancelled(timedOut: false, value: "edited\ntext"))
    }

    @Test
    func `textarea normalizes line breaks and counts them toward the limit`() {
        #expect(TextInputWindowController.editableValue("a\r\nb\u{1}c", kind: .textArea, maximumLength: 4) == "a\nb\n")
        #expect(TextInputWindowController.editableValue("a\u{1}b", kind: .text, maximumLength: nil) == "a\u{1}b")
        #expect(TextInputWindowController.panelSize(for: nil, backgroundImageSize: nil, isTextArea: true).height > 180)
    }

    @Test
    func `textarea editor inserts newline with Enter and submits only with Control Enter`() throws {
        let editor = TextAreaEditor(frame: NSRect(x: 0, y: 0, width: 300, height: 120))
        editor.isRichText = false
        editor.string = "draft"
        editor.setSelectedRange(NSRange(location: 5, length: 0))
        var submissions = 0
        editor.onCommit = { submissions += 1 }
        editor.insertNewline(nil)
        #expect(editor.string == "draft\n")
        let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.control], timestamp: 0,
                                                windowNumber: 0, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
        editor.keyDown(with: key)
        #expect(submissions == 1)
        #expect(editor.string == "draft\n")
    }

    @Test
    func `textarea selects its skin and falls back to the current speakers body region`() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let pixels = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 320, pixelsHigh: 200,
                                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                                   bitmapFormat: [], bytesPerRow: 1280, bitsPerPixel: 32))
        let png = try #require(pixels.representation(using: .png, properties: [:]))
        try png.write(to: directory.appending(path: "balloonp2def3.png"))
        try "type,balloon\nname,test\nfont.height,17\nvalidrect.left,22\nvalidrect.top,26\nvalidrect.right,290\nvalidrect.bottom,170\n".write(to: directory.appending(path: "descript.txt"), atomically: true, encoding: .utf8)
        try "font.height,19\n".write(to: directory.appending(path: "balloonp2def3s.txt"), atomically: true, encoding: .utf8)
        let balloon = try BalloonLoader().load(from: directory)
        let fallback = TextInputWindowController.Appearance.textArea(balloon: balloon, balloonID: nil, scope: 2, surfaceID: 3)
        #expect(fallback.backgroundImageURL?.lastPathComponent == "balloonp2def3.png")
        #expect(fallback.fontHeight == 19)
        #expect(fallback.inputX == 22)
        #expect(fallback.inputY == 26)
        #expect(fallback.inputWidth == 268)
        #expect(fallback.inputHeight == 144)
        try png.write(to: directory.appending(path: "balloonc5.png"))
        try png.write(to: directory.appending(path: "balloonc7.png"))
        try "communicatebox.height,100\n".write(to: directory.appending(path: "balloonc7s.txt"), atomically: true, encoding: .utf8)
        #expect(TextInputWindowController.Appearance.textArea(balloon: balloon, balloonID: nil, scope: 2, surfaceID: 3).backgroundImageURL?.lastPathComponent == "balloonc5.png")
        let explicit = TextInputWindowController.Appearance.textArea(balloon: balloon, balloonID: 7, scope: 2, surfaceID: 3)
        #expect(explicit.backgroundImageURL?.lastPathComponent == "balloonc7.png")
        #expect(explicit.inputHeight == 100)
    }

    @Test
    func `textarea renders a multiline panel and restores the current draft`() throws {
        let controller = TextInputWindowController()
        controller.show(.init(id: "area", title: "Input", initialValue: "first\u{1}second", inputKind: .textArea,
                              placeholder: "placeholder", onCommit: { _ in }))
        defer { controller.close() }
        let window = try #require(controller.window)
        #expect(window.frame.height > 180)
        #expect(controller.currentValue == "first\nsecond")
        let view = try #require(window.contentView)
        view.layoutSubtreeIfNeeded()
        view.display()
        if let path = ProcessInfo.processInfo.environment["UTATANE_TEXTAREA_PREVIEW"] {
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try #require(bitmap.representation(using: .png, properties: [:])).write(to: URL(filePath: path))
        }
    }

    @Test
    func `input skin uses chroma key PNA and declared self alpha`() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 3, pixelsHigh: 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bitmapFormat: [], bytesPerRow: 12, bitsPerPixel: 32))
        let data = try #require(bitmap.bitmapData)
        for y in 0 ..< 2 {
            for x in 0 ..< 3 {
                let offset = y * bitmap.bytesPerRow + x * 4
                data[offset] = x == 0 ? 0 : 255
                data[offset + 1] = x == 0 ? 255 : 0
                data[offset + 2] = 0
                data[offset + 3] = 255
            }
        }
        let url = directory.appending(path: "balloonc0.png")
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)
        var descriptor = "type,balloon\nname,test\n"
        let descriptorURL = directory.appending(path: "descript.txt")
        try descriptor.write(to: descriptorURL, atomically: true, encoding: .utf8)
        let loader = BalloonLoader()
        let appearance = try TextInputWindowController.Appearance(balloon: loader.load(from: directory), backgroundImageURL: url)
        let image = try TextInputWindowController.loadSkinImage(url, appearance: appearance)
        let pixels = try #require(image.representations.first as? NSBitmapImageRep)
        #expect(image.size == NSSize(width: 3, height: 2))
        #expect(try #require(pixels.colorAt(x: 0, y: 0)).alphaComponent == 0)
        let solidAlpha = try #require(pixels.colorAt(x: 1, y: 0)).alphaComponent
        #expect(solidAlpha > 0.99)
        descriptor += "use_self_alpha,1\n"
        try descriptor.write(to: descriptorURL, atomically: true, encoding: .utf8)
        let opaque = try TextInputWindowController.loadSkinImage(url, appearance: .init(balloon: loader.load(from: directory), backgroundImageURL: url))
        let selfAlpha = try #require((opaque.representations.first as? NSBitmapImageRep)?.colorAt(x: 0, y: 0)).alphaComponent
        #expect(selfAlpha > 0.99)
        for y in 0 ..< 2 {
            for x in 0 ..< 3 {
                let offset = y * bitmap.bytesPerRow + x * 4
                for channel in 0 ..< 3 {
                    data[offset + channel] = x == 0 ? 0 : 255
                }
                data[offset + 3] = 255
            }
        }
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: url.deletingPathExtension().appendingPathExtension("pna"))
        let masked = try TextInputWindowController.loadSkinImage(url, appearance: appearance)
        #expect(try #require((masked.representations.first as? NSBitmapImageRep)?.colorAt(x: 0, y: 0)).alphaComponent == 0)
    }

    @Test
    func `loads owner drawn button images from the balloon directory`() throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        for name in ["ok_up.png", "ok_down.png", "cancel_up.png", "cancel_down.png"] {
            try Data([0]).write(to: directory.appending(path: name))
        }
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

        let appearance = TextInputWindowController.Appearance(balloon: balloon, backgroundImageURL: nil)

        #expect(appearance.confirmButtonUpImageURL?.lastPathComponent == "ok_up.png")
        #expect(appearance.confirmButtonDownImageURL?.lastPathComponent == "ok_down.png")
        #expect(appearance.cancelButtonUpImageURL?.lastPathComponent == "cancel_up.png")
        #expect(appearance.cancelButtonDownImageURL?.lastPathComponent == "cancel_down.png")
    }
}
