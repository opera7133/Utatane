import CryptoKit
import Foundation
import Testing
import UtataneCore
import UtataneModuleHost
import UtataneShiori
import UtataneWindowsShiori

struct WindowsEmulatedShioriTests {
    private let environment = ProcessInfo.processInfo.environment
    private let helper = URL(filePath: #filePath).deletingLastPathComponent()
        .appending(path: "../../../../../tools/windows-saori-host/utatane-windows-saori-host.py").standardizedFileURL
    private let events: [GhostEvent] = [.boot, .mouse(.init(kind: .doubleClick, scope: 0, region: "Head", x: 0, y: 0)), .close]

    private func settings(_ dll: URL, digest: String, role: String = "SHIORI") throws -> WindowsEmulatedDLLSettings {
        let manifest = dll.deletingLastPathComponent().appending(path: "allow.json")
        try JSONEncoder().encode([dll.resolvingSymlinksInPath().path: digest]).write(to: manifest)
        return try #require(WindowsEmulatedDLLSettings(environment: [
            "UTATANE_WINDOWS_DLL_PYTHON": environment["UTATANE_WINDOWS_DLL_PYTHON"] ?? environment["UTATANE_WINDOWS_SAORI_PYTHON"] ?? "/unused",
            "UTATANE_WINDOWS_\(role)_APPROVALS": manifest.path
        ], helper: helper))
    }

    @Test func `approval is specific to role and directory`() throws {
        let temp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let dll = temp.appending(path: "unknown.dll")
        try Data().write(to: dll)
        let saori = try settings(dll, digest: "invalid", role: "SAORI")
        #expect(try saori.openApprovedShiori(dll, masterDirectory: temp, charset: "UTF-8") == nil)
        let shiori = try settings(dll, digest: "invalid")
        #expect(!shiori.approvesSaori(dll))
        #expect(try shiori.openApprovedShiori(dll, masterDirectory: temp.appending(path: "other"), charset: "UTF-8") == nil)
        #expect(throws: (any Error).self) { try shiori.openApprovedShiori(dll, masterDirectory: temp, charset: "UTF-8") }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["UTATANE_EMULATED_SHIORI_TEST_DLL"] != nil))
    func `renamed haine 153 answers shiori events`() throws {
        let source = try URL(filePath: #require(environment["UTATANE_EMULATED_SHIORI_TEST_DLL"]))
        let temp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let dll = temp.appending(path: "unknown.dll")
        try FileManager.default.copyItem(at: source, to: dll)
        let digest = "649aa59980327c35e671a9dd19e28b04cda41b1e8525dccd7f0963c2f4d53c1a"
        let config = try settings(dll, digest: digest)
        let state = temp.appending(path: "state")
        func openSession() throws -> WindowsEmulatedShiori {
            try #require(try config.openApprovedShiori(dll, masterDirectory: temp, charset: "UTF-8", stateDirectory: state))
        }
        let session = try openSession()
        func event(_ event: GhostEvent) throws -> ShioriResponse {
            let request = GhostEventShioriAdapter().request(for: event, context: .init(charset: session.charset))
            return try ShioriMessageParser.parseResponse(session.request(request.serialized()))
        }
        #expect(try event(.shiori(id: "version", references: [:])).value == "1.5.3")
        #expect(try event(.shiori(id: "OnFirstBoot", references: [0: "0"])).statusCode == 204)
        for action in events {
            let response = try event(action)
            #expect(response.statusCode == 200)
            let script = try #require(response.playableScriptValue)
            #expect(script.contains("\\"))
            #expect(script.unicodeScalars.contains { $0.value > 127 })
        }
        try session.close()
        #expect(throws: (any Error).self) { try event(.boot) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: temp.path).sorted() == ["allow.json", "state", "unknown.dll"])
        let files = try FileManager.default.contentsOfDirectory(at: state, includingPropertiesForKeys: nil)
        #expect(files.count == 1)
        struct State: Decodable {
            let total_boot_count: Int
        }
        func bootCount() throws -> Int {
            let saved = try JSONDecoder().decode([String: Data].self, from: Data(contentsOf: #require(files.first)))
            #expect(saved["haine.log"] == nil)
            return try JSONDecoder().decode(State.self, from: #require(saved["vars.json"])).total_boot_count
        }
        #expect(try bootCount() == 1)
        let reopened = try openSession()
        let boot = GhostEventShioriAdapter().request(for: .boot)
        let second = try ShioriMessageParser.parseResponse(reopened.request(boot.serialized()))
        #expect(second.statusCode == 200)
        #expect(second.playableScriptValue != nil)
        try reopened.close()
        #expect(try bootCount() == 2)
        #expect(try SHA256.hash(data: Data(contentsOf: dll)).map { String(format: "%02x", $0) }.joined() == digest)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["UTATANE_KAWARI_TEST_MASTER"] != nil))
    func `legacy kawari dictionary boots through native module`() async throws {
        let source = try URL(filePath: #require(environment["UTATANE_KAWARI_TEST_MASTER"]))
        let module = try URL(filePath: #require(environment["UTATANE_KAWARI_TEST_MODULE"]))
        let temp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let master = temp.appending(path: "ghost/master")
        try FileManager.default.createDirectory(at: master.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        try FileManager.default.copyItem(at: source, to: master)
        #expect(ShioriCatalog.identify(masterDirectory: master, declaredModuleFilename: "shiori.dll")?.id.rawValue == "kawari")
        let session = try NativeShioriSession(directoryURL: master, moduleURL: module, selectedKind: .kawari)
        for action in events {
            let request = GhostEventShioriAdapter().request(for: action)
            let response = try await ShioriMessageParser.parseResponse(session.requestAsync(request.serialized()))
            #expect(response.statusCode == 200)
            let script = try #require(response.playableScriptValue)
            #expect(script.unicodeScalars.contains { $0.value > 127 })
        }
        try await session.closeAsync()
    }
}
