import Foundation
import Testing
import UtataneCore
@testable import UtataneModuleCatalog
import UtataneNetwork

@Test(arguments: [(5, "yaya-6"), (6, "yaya-6"), (0, "yaya-6")])
func `YAYA defaults to six regardless of DLL FileVersion`(major: Int, expected: String) throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let master = root.appending(path: "ghost/master")
    try FileManager.default.createDirectory(at: master, withIntermediateDirectories: true)
    try Data("dic, talk.dic\n".utf8).write(to: master.appending(path: "yaya.txt"))
    try yayaDLLVersionFixture(major).write(to: master.appending(path: "yaya.dll"))
    if major == 6 {
        try Data().write(to: master.appending(path: "libyaya.dylib"))
    }
    let ghost = InstalledGhost(
        name: "Test", rootDirectory: root, defaultShellDirectory: root.appending(path: "shell/master"),
        shioriFilename: "yaya.dll"
    )
    let scanner = GhostModuleRequirements()
    #expect(scanner.unresolved(for: ghost, applicationSupportURL: root.appending(path: "managed")).map(\.id) == [expected])
    let catalog = try JSONDecoder().decode(SignedModuleCatalog.self, from: Data("""
    {"schemaVersion":1,"channel":"stable","signed":true,"modules":[
      {"id":"yaya-6","displayName":"YAYA 6","kinds":["shiori"],"windowsFilenames":["yaya.dll"],"availability":"candidate","artifacts":[{"path":"artifacts/yaya-6.zip","sha256":"\(String(repeating: "0", count: 64))","size":1,"architectures":["arm64","x86_64"],"minimumOS":"14.0","abi":"shiori","version":"6","revision":1}]},
      {"id":"yaya","displayName":"YAYA 5","kinds":["shiori"],"windowsFilenames":["yaya.dll"],"availability":"candidate","artifacts":[{"path":"artifacts/yaya.zip","sha256":"\(String(repeating: "0", count: 64))","size":1,"architectures":["arm64","x86_64"],"minimumOS":"14.0","abi":"shiori","version":"5","revision":1}]}
    ]}
    """.utf8))
    #expect(scanner.missing(for: ghost, in: catalog, applicationSupportURL: root.appending(path: "managed")).map(\.id)
        == [expected])
}

private func yayaDLLVersionFixture(_ major: Int) -> Data {
    var data = Data(repeating: 0, count: 0x400)
    func put16(_ offset: Int, _ value: Int) {
        data[offset] = UInt8(truncatingIfNeeded: value)
        data[offset + 1] = UInt8(truncatingIfNeeded: value >> 8)
    }
    func put32(_ offset: Int, _ value: Int) {
        put16(offset, value)
        put16(offset + 2, value >> 16)
    }
    put16(0, 0x5A4D)
    put32(0x3C, 0x80)
    put32(0x80, 0x0000_4550)
    put16(0x86, 1)
    put16(0x94, 224)
    put16(0x98, 0x10B)
    put32(0x108, 0x1000)
    put32(0x10C, 0x200)
    put32(0x180, 0x200)
    put32(0x184, 0x1000)
    put32(0x188, 0x200)
    put32(0x18C, 0x200)
    put16(0x20E, 1)
    put32(0x210, 16)
    put32(0x214, 0x8000_0018)
    put16(0x226, 1)
    put32(0x228, 1)
    put32(0x22C, 0x8000_0030)
    put16(0x23E, 1)
    put32(0x240, 1041)
    put32(0x244, 0x48)
    put32(0x248, 0x1060)
    put32(0x24C, 92)
    put16(0x260, 92)
    put16(0x262, 52)
    for (index, unit) in "VS_VERSION_INFO".utf16.enumerated() {
        put16(0x266 + index * 2, Int(unit))
    }
    put32(0x288, 0xFEEF_04BD)
    put32(0x28C, 0x0001_0000)
    put32(0x290, major << 16)
    return data
}

@Test func `new ghost suggests missing SHIORI and SAORI from catalog DLL names`() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let master = root.appending(path: "ghost/master")
    let managed = root.appending(path: "managed")
    try FileManager.default.createDirectory(at: master, withIntermediateDirectories: true)
    try Data().write(to: master.appending(path: "minato.dll"))
    try Data().write(to: master.appending(path: "saori_cpuid.dll"))
    try Data().write(to: master.appending(path: "unrelated.dll"))
    let ghost = InstalledGhost(
        name: "Test", rootDirectory: root, defaultShellDirectory: root.appending(path: "shell/master"),
        shioriFilename: "minato.dll"
    )
    let catalog = try JSONDecoder().decode(SignedModuleCatalog.self, from: Data("""
    {"schemaVersion":1,"channel":"stable","signed":true,"modules":[
      {"id":"minato","displayName":"minato","kinds":["shiori"],"windowsFilenames":["minato.dll"],"availability":"candidate","artifacts":[{"path":"artifacts/minato.zip","sha256":"\(String(repeating: "0", count: 64))","size":1,"architectures":["arm64","x86_64"],"minimumOS":"14.0","abi":"shiori","version":"1","revision":1}]},
      {"id":"saori-cpuid","displayName":"saori_cpuid","kinds":["saori"],"windowsFilenames":["saori_cpuid.dll"],"availability":"candidate","artifacts":[{"path":"artifacts/saori.zip","sha256":"\(String(repeating: "0", count: 64))","size":1,"architectures":["arm64","x86_64"],"minimumOS":"14.0","abi":"saori","version":"1","revision":1}]}
    ]}
    """.utf8))
    let scanner = GhostModuleRequirements()
    #expect(Set(scanner.unresolved(for: ghost, applicationSupportURL: managed).map(\.kind)) == ["SHIORI", "SAORI"])
    let configured = GhostModuleRequirements { dll, directory in
        directory.standardizedFileURL.path == master.standardizedFileURL.path &&
            dll.standardizedFileURL.path == master.appending(path: "minato.dll").standardizedFileURL.path
    }
    #expect(configured.unresolved(for: ghost, applicationSupportURL: managed).map(\.kind) == ["SAORI"])
    #expect(configured.missing(for: ghost, in: catalog, applicationSupportURL: managed).map(\.id) == ["saori-cpuid"])
    let allowed = GhostModuleRequirements(configuredWindowsSaori: { $0.lastPathComponent == "saori_cpuid.dll" })
    #expect(allowed.unresolved(for: ghost, applicationSupportURL: managed).map(\.kind) == ["SHIORI"])
    #expect(allowed.needsCatalogDiscovery(for: ghost, applicationSupportURL: managed))
    try FileManager.default.removeItem(at: master.appending(path: "unrelated.dll"))
    #expect(!allowed.needsCatalogDiscovery(for: ghost, applicationSupportURL: managed))
    try Data().write(to: master.appending(path: "unrelated.dll"))
    #expect(Set(scanner.missing(for: ghost, in: catalog, applicationSupportURL: managed).map(\.id))
        == ["minato", "saori-cpuid"])
    let limitedCatalog = try JSONDecoder().decode(SignedModuleCatalog.self, from: Data("""
    {"schemaVersion":1,"channel":"stable","signed":true,"modules":[
      {"id":"minato","displayName":"minato","kinds":["shiori"],"windowsFilenames":["minato.dll"],"availability":"candidate","artifacts":[{"path":"artifacts/minato.zip","sha256":"\(String(repeating: "0", count: 64))","size":1,"architectures":["arm64","x86_64"],"minimumOS":"14.0","abi":"shiori","version":"1","revision":1}]}
    ]}
    """.utf8))
    #expect(scanner.missing(for: ghost, in: limitedCatalog, applicationSupportURL: managed).map(\.id) == ["minato"])
    let expandedCatalog = try JSONDecoder().decode(SignedModuleCatalog.self, from: Data("""
    {"schemaVersion":1,"channel":"stable","signed":true,"modules":[
      {"id":"new-saori","displayName":"New SAORI","kinds":["saori"],"windowsFilenames":["unrelated.dll"],"availability":"candidate","artifacts":[{"path":"artifacts/new.zip","sha256":"\(String(repeating: "0", count: 64))","size":1,"architectures":["arm64","x86_64"],"minimumOS":"14.0","abi":"saori","version":"1","revision":1}]}
    ]}
    """.utf8))
    #expect(scanner.unresolved(for: ghost, applicationSupportURL: managed, catalog: expandedCatalog).count == 3)
    #expect(scanner.missing(for: ghost, in: expandedCatalog, applicationSupportURL: managed).map(\.id) == ["new-saori"])

    let installed = managed.appending(path: "NativeShiori/minato/lib")
    try FileManager.default.createDirectory(at: installed, withIntermediateDirectories: true)
    let architecture: String = {
        #if arch(arm64)
            "arm64"
        #else
            "x86_64"
        #endif
    }()
    let manifest = Data("""
    {"schemaVersion":1,"id":"minato","version":"1","revision":1,"abi":"shiori","minimumOS":"14.0","architectures":["\(architecture)"],"files":{"lib/libminato.dylib":"test"}}
    """.utf8)
    try manifest.write(to: installed.deletingLastPathComponent().appending(path: "module.json"))
    try Data().write(to: installed.appending(path: "libminato.dylib"))
    try Data().write(to: master.appending(path: "libsaori_cpuid.dylib"))
    #expect(scanner.missing(for: ghost, in: catalog, applicationSupportURL: managed).isEmpty)
}

@Test(arguments: [("mae", "mae_corpus.txt"), ("dnproxy", "dnproxy.ini"), ("aosora", "ghost.asproj")])
func `engine discovery and manual shared installs agree with startup`(id: String, signature: String) throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "ghost 日本語 \(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    let master = root.appending(path: "ghost/master")
    let support = root.appending(path: "support")
    try FileManager.default.createDirectory(at: master, withIntermediateDirectories: true)
    try Data().write(to: master.appending(path: signature))
    let ghost = InstalledGhost(name: "Test", rootDirectory: root, defaultShellDirectory: root, shioriFilename: "shiori.dll")
    let scanner = GhostModuleRequirements(bundledResourcesURL: nil, environment: [:])
    #expect(scanner.unresolved(for: ghost, applicationSupportURL: support).map(\.id) == [id])
    let shared = support.appending(path: "NativeShiori/\(id)/lib\(id).dylib")
    try FileManager.default.createDirectory(at: shared.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: shared)
    // No module.json: this is usable, but its version is unknown to inventory.
    #expect(!ModuleCatalogInventory(applicationSupportURL: support).isInstalled(moduleID: id, kind: "shiori"))
    #expect(scanner.unresolved(for: ghost, applicationSupportURL: support).isEmpty)
    try FileManager.default.removeItem(at: shared)
    let nested = master.appending(path: "\(id)/lib/lib\(id).dylib")
    try FileManager.default.createDirectory(at: nested.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: nested)
    #expect(scanner.unresolved(for: ghost, applicationSupportURL: support).isEmpty)
    try FileManager.default.removeItem(at: nested)
    try Data().write(to: master.appending(path: "shiori.dylib"))
    #expect(scanner.unresolved(for: ghost, applicationSupportURL: support).isEmpty)
}

@Test func `SHIORI requirements honor bundled and explicit runtime library paths`() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let master = root.appending(path: "ghost/master")
    let resources = root.appending(path: "Resources")
    let library = resources.appending(path: "NativeShiori/aosora/lib/libaosora.dylib")
    try FileManager.default.createDirectory(at: master, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: library.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: master.appending(path: "ghost.asproj"))
    try Data().write(to: library)
    let ghost = InstalledGhost(name: "Test", rootDirectory: root, defaultShellDirectory: root, shioriFilename: "aosora.dll")
    #expect(GhostModuleRequirements(bundledResourcesURL: resources, environment: [:]).unresolved(for: ghost, applicationSupportURL: root).isEmpty)
    #expect(GhostModuleRequirements(bundledResourcesURL: nil, environment: [:]).unresolved(for: ghost, applicationSupportURL: root).map(\.id) == ["aosora"])
    let explicit = GhostModuleRequirements(bundledResourcesURL: nil, environment: ["UTATANE_AOSORA_MODULE": library.path])
    #expect(explicit.unresolved(for: ghost, applicationSupportURL: root).isEmpty)
}

@Test func `reports the missing Yuhna module for a ghost with a generic DLL name`() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let master = root.appending(path: "ghost/master")
    try FileManager.default.createDirectory(at: master, withIntermediateDirectories: true)
    try Data("YDF/1.07 fixture".utf8).write(to: master.appending(path: "dic.ydf"))
    let ghost = InstalledGhost(name: "Test", rootDirectory: root, defaultShellDirectory: root)
    let requirements = GhostModuleRequirements(bundledResourcesURL: nil, environment: [:])
    #expect(requirements.unresolved(for: ghost, applicationSupportURL: root).map(\.id) == ["yuhna"])
}

@Test func `mci audio names identify distinct modules`() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let master = root.appending(path: "ghost/master")
    try FileManager.default.createDirectory(at: master, withIntermediateDirectories: true)
    for filename in ["MCIAUDIO.DLL", "mciaudior.dll"] {
        try Data().write(to: master.appending(path: filename))
    }
    let ghost = InstalledGhost(name: "Test", rootDirectory: root, defaultShellDirectory: root.appending(path: "shell/master"), shioriFilename: "test.dll")
    let requirements = GhostModuleRequirements().unresolved(for: ghost, applicationSupportURL: root.appending(path: "managed"))
    #expect(Set(requirements.filter { $0.kind == "SAORI" }.map(\.id)) == ["mciaudio", "mciaudior"])
}

@Test func `windows shiori requires separate nested approvals`() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let master = root.appending(path: "ghost/master")
    var image = Data(count: 1024)
    let fields: [Int: UInt32] = [0: 0x5A4D, 60: 128, 128: 0x4550, 132: 0x0001_014C, 148: 0x2002_00E0,
                                 152: 0x10B, 244: 16, 248: 4096, 252: 128, 388: 4096, 392: 512, 396: 512,
                                 536: 1, 544: 4160, 576: 4176]
    for (index, value) in fields {
        withUnsafeBytes(of: value.littleEndian) { image.replaceSubrange(index ..< index + 4, with: $0) }
    }
    image.replaceSubrange(592 ..< 600, with: "request\0".utf8)
    for sub in ["saori", "other/saori"] {
        try FileManager.default.createDirectory(at: master.appending(path: sub), withIntermediateDirectories: true)
        try image.write(to: master.appending(path: sub + "/unknown.dll"))
        try Data().write(to: master.appending(path: sub + "/dependency.dll"))
    }
    try image.write(to: master.appending(path: "custom.dll"))
    try image.write(to: master.appending(path: "sibling.dll"))
    try image.write(to: master.appending(path: "other/unrelated.dll"))
    try Data().write(to: master.appending(path: "library.dll"))
    let ghost = InstalledGhost(name: "Test", rootDirectory: root, defaultShellDirectory: root, shioriFilename: "custom.dll")
    let initial = GhostModuleRequirements().unresolved(for: ghost, applicationSupportURL: root)
    #expect(initial.map(\.kind) == ["SHIORI", "SAORI", "SAORI", "SAORI"])
    #expect(initial.contains { $0.kind == "SAORI" && $0.sourceDLLURL?.lastPathComponent == "sibling.dll" })
    let scanner = GhostModuleRequirements(configuredWindowsShiori: { _, _ in true }, configuredWindowsSaori: {
        $0.path.contains("/other/") || $0.lastPathComponent == "sibling.dll"
    })
    let pending = scanner.unresolved(for: ghost, applicationSupportURL: root)
    #expect(pending.count == 1)
    #expect(pending.first?.sourceDLLURL?.path.hasSuffix("/ghost/master/saori/unknown.dll") == true)
}
