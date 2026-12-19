import AppKit
import Foundation
import Testing
@testable import UtatanePlatformMacOS

@MainActor
@Test func `content explorer keeps one shared catalog across content kinds`() throws {
    let ghost = ContentExplorerEntry(
        kind: .ghost,
        name: "Emily",
        detail: "emily4",
        directory: URL(filePath: "/tmp/Ghosts/emily4", directoryHint: .isDirectory)
    )
    let balloon = ContentExplorerEntry(
        kind: .balloon,
        name: "Origin",
        detail: "origin",
        directory: URL(filePath: "/tmp/Balloons/origin", directoryHint: .isDirectory)
    )
    let suite = "Explorer." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let model = ContentExplorerModel(defaults: defaults)
    model.favoritesOnly = true
    model.update(entries: [ghost, balloon], preferredKind: .ghost)
    #expect(model.filteredEntries.isEmpty)
    model.toggleFavorite(ghost)
    #expect(ContentExplorerModel(defaults: defaults).favorites == [ghost.id])
    model.favoritesOnly = false

    model.update(entries: [ghost, balloon], preferredKind: .ghost)
    #expect(model.filteredEntries == [ghost])
    #expect(model.selectedEntry == ghost)

    model.selectedKind = .balloon
    model.searchText = "orig"
    model.selection = Set(model.filteredEntries.first.map { [$0.id] } ?? [])
    #expect(model.filteredEntries == [balloon])
    #expect(model.selectedEntry == balloon)
    #expect(model.favorites == [ghost.id])
    model.toggleFavorite(balloon)
    model.update(entries: [balloon])
    #expect(model.favorites == [balloon.id])
    #expect(ContentExplorerModel(defaults: defaults).favorites == [balloon.id])
}

@MainActor
@Test func `content explorer selects an available kind when a catalog changes`() {
    let plugin = ContentExplorerEntry(
        kind: .plugin,
        name: "Sample Plugin",
        directory: URL(filePath: "/tmp/Plugins/sample", directoryHint: .isDirectory)
    )
    let model = ContentExplorerModel()

    model.update(entries: [plugin], preferredKind: .ghost)

    #expect(model.selectedKind == .plugin)
    #expect(model.selectedEntry == plugin)
}

@MainActor
@Test func `content explorer opens at a practical browsing size`() throws {
    let controller = ContentExplorerWindowController()
    let entry = ContentExplorerEntry(
        kind: .ghost,
        name: "Emily",
        directory: URL(filePath: "/tmp/Ghosts/emily4", directoryHint: .isDirectory)
    )
    controller.show(
        entries: [entry],
        onActivate: { _ in },
        onCheckUpdate: { _ in },
        onUpdate: { _ in },
        onRemove: { _ in }
    )
    defer { controller.close() }

    let contentSize = try #require(controller.contentSize)
    let desiredFrameSize = NSWindow.frameRect(
        forContentRect: NSRect(origin: .zero, size: ContentExplorerWindowController.initialContentSize),
        styleMask: [.titled, .closable, .resizable, .miniaturizable]
    ).size
    if let visibleSize = NSScreen.main?.visibleFrame.size,
       visibleSize.width >= desiredFrameSize.width,
       visibleSize.height >= desiredFrameSize.height
    {
        #expect(contentSize == ContentExplorerWindowController.initialContentSize)
    } else {
        #expect(contentSize.width <= ContentExplorerWindowController.initialContentSize.width)
        #expect(contentSize.height <= ContentExplorerWindowController.initialContentSize.height)
        #expect(contentSize.width >= ContentExplorerWindowController.minimumContentSize.width)
        #expect(contentSize.height >= ContentExplorerWindowController.minimumContentSize.height)
    }
    #expect(ContentExplorerWindowController.minimumContentSize.width < ContentExplorerWindowController.initialContentSize.width)
    #expect(ContentExplorerWindowController.minimumContentSize.height < ContentExplorerWindowController.initialContentSize.height)
}

@MainActor
@Test func `content explorer keeps distribution and update URLs separate`() throws {
    let distributionURL = try #require(URL(string: "https://example.test/plugin/"))
    let updateURL = try #require(URL(string: "https://updates.example.test/plugin/"))
    let entry = ContentExplorerEntry(
        kind: .plugin,
        name: "Sample Plugin",
        directory: URL(filePath: "/tmp/Plugins/sample", directoryHint: .isDirectory),
        websiteURL: distributionURL,
        updateURL: updateURL
    )

    #expect(entry.websiteURL == distributionURL)
    #expect(entry.updateURL == updateURL)
    #expect(entry.hasUpdateAction)
    #expect(entry.canUpdate)

    let updateOnlyEntry = ContentExplorerEntry(
        kind: .balloon,
        name: "Origin",
        directory: URL(filePath: "/tmp/Balloons/origin", directoryHint: .isDirectory),
        updateURL: updateURL
    )
    #expect(updateOnlyEntry.websiteURL == nil)
    #expect(updateOnlyEntry.hasUpdateAction)
}

@Test func `content explorer can expose runtime resolved ghost updates`() {
    let entry = ContentExplorerEntry(
        kind: .ghost,
        name: "Emily",
        directory: URL(filePath: "/tmp/Ghosts/emily4", directoryHint: .isDirectory),
        resolvesUpdateURLDynamically: true
    )

    #expect(entry.updateURL == nil)
    #expect(entry.hasUpdateAction)
}

@MainActor
@Test func `content explorer keeps multiple update selections in visible order`() throws {
    let updateURL = try #require(URL(string: "https://example.test/update/"))
    let first = ContentExplorerEntry(
        kind: .ghost,
        name: "First",
        directory: URL(filePath: "/tmp/Ghosts/first", directoryHint: .isDirectory),
        updateURL: updateURL
    )
    let second = ContentExplorerEntry(
        kind: .ghost,
        name: "Second",
        directory: URL(filePath: "/tmp/Ghosts/second", directoryHint: .isDirectory),
        updateURL: updateURL
    )
    let noUpdate = ContentExplorerEntry(
        kind: .ghost,
        name: "Local",
        directory: URL(filePath: "/tmp/Ghosts/local", directoryHint: .isDirectory),
        canUpdate: false
    )
    let model = ContentExplorerModel()
    model.update(entries: [first, second, noUpdate], preferredKind: .ghost)
    model.selection = [second.id, first.id, noUpdate.id]

    #expect(model.selectedEntry == nil)
    #expect(model.selectedEntries == [first, second, noUpdate])
    #expect(model.visibleBatchEntries == [first, second])
    #expect(model.checkedBatchEntries.isEmpty)

    model.checkedIDs = [second.id, first.id]
    model.selection = [noUpdate.id]
    #expect(model.checkedBatchEntries == [first, second])
    model.searchText = "First"
    #expect(model.checkedBatchEntries == [first])
    model.searchText = ""
    #expect(model.checkedBatchEntries == [first, second])
    model.update(entries: [first, noUpdate])
    #expect(model.checkedIDs == [first.id])
}

@MainActor
@Test func `content explorer runs ghost compatibility validation`() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let entry = ContentExplorerEntry(kind: .ghost, name: "Broken", directory: directory)
    let model = ContentExplorerModel()
    model.update(entries: [entry])

    model.validate(entry)
    try await requireEventually {
        model.validationReports[entry.id] != nil
    }

    #expect(model.validationReports[entry.id]?.errorCount == 1)
    #expect(!model.validatingEntryIDs.contains(entry.id))
}

@Test @MainActor func `removable local content participates in checked batches without update support`() {
    let removable = ContentExplorerEntry(kind: .ghost, name: "Local", directory: URL(filePath: "/tmp/Ghosts/local"), removalContainer: URL(filePath: "/tmp/Ghosts"), canUpdate: false)
    let protected = ContentExplorerEntry(kind: .ghost, name: "Bundled", directory: URL(filePath: "/tmp/Bundled/ghost"), canUpdate: false)
    let hidden = ContentExplorerEntry(kind: .balloon, name: "Balloon", directory: URL(filePath: "/tmp/Balloons/a"), removalContainer: URL(filePath: "/tmp/Balloons"))
    let model = ContentExplorerModel()
    model.update(entries: [removable, protected, hidden], preferredKind: .ghost)
    model.checkedIDs = [removable.id, protected.id, hidden.id]
    #expect(model.visibleBatchEntries == [removable])
    #expect(model.checkedBatchEntries == [removable])
    model.searchText = "Bundled"
    #expect(model.checkedBatchEntries.isEmpty)
    model.searchText = ""
    model.update(entries: [protected, hidden])
    #expect(!model.checkedIDs.contains(removable.id))
}
