import CryptoKit
import Foundation
import Testing
import UtataneCore
import UtataneModuleHost
import UtataneNativeSaori
import UtataneShiori
import UtataneWindowsShiori

@Suite(.enabled(if: ProcessInfo.processInfo.environment["UTATANE_EMULATED_SAORI_TEST_DLL"] != nil))
struct WindowsEmulatedSaoriTests {
    @Test func `Misaka events call an approved Windows SSU through the normal SAORI registry`() throws {
        let environment = ProcessInfo.processInfo.environment
        let source = try URL(filePath: #require(environment["UTATANE_EMULATED_SAORI_TEST_DLL"]))
        let misaka = try URL(filePath: #require(environment["UTATANE_EMULATED_SAORI_TEST_MISAKA"]))
        let python = try #require(environment["UTATANE_WINDOWS_DLL_PYTHON"] ?? environment["UTATANE_WINDOWS_SAORI_PYTHON"])
        let repository = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../../..").standardizedFileURL
        let helper = repository.appending(path: "tools/windows-saori-host/utatane-windows-saori-host.py")
        let root = FileManager.default.temporaryDirectory.appending(path: "utatane-emulated-saori-\(UUID())")
        let master = root.appending(path: "ghost/master")
        let directory = master.appending(path: "saori")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let shiori = master.appending(path: "libmisaka.dylib")
        try FileManager.default.copyItem(at: misaka, to: shiori)
        let dll = directory.appending(path: "unknown.dll")
        try FileManager.default.copyItem(at: source, to: dll)
        let original = try Data(contentsOf: dll)
        let digest = SHA256.hash(data: original).map { String(format: "%02x", $0) }.joined()
        let approvals = root.appending(path: "allow.json")
        let canonical = dll.resolvingSymlinksInPath()
        try JSONEncoder().encode([canonical.path: digest]).write(to: approvals)
        let settings = try #require(WindowsEmulatedDLLSettings(environment: [
            "UTATANE_WINDOWS_SAORI_PYTHON": python,
            "UTATANE_WINDOWS_SAORI_APPROVALS": approvals.path
        ], helper: helper))
        #expect(settings.approvesSaori(dll))
        #expect(!settings.approvesSaori(directory.appending(path: "other.dll")))
        let store = AppLogStore()
        let diagnostics = SaoriDiagnostics(store: store)
        diagnostics.isEnabled = true
        let registry = NativeSaoriRegistry(baseDirectoryURL: master, diagnostics: diagnostics,
                                           managedModulesURL: root.appending(path: "isolated-modules"),
                                           usesPathScopedExternalModule: { settings.approvesSaori($0) },
                                           externalModuleFactory: { url, _, _ in try? settings.openSaori(url) })
        try "dictionaries\n{\nmisaka.txt\n}\n".write(to: master.appending(path: "misaka.ini"), atomically: true, encoding: .ascii)
        let dictionary = #"""
        $OnBoot
        {$loadsaori("saori/unknown.dll")}長さ：{$saori("saori/unknown.dll","length","日本語")}

        $OnMouseDoubleClick
        置換：{$saori("saori/unknown.dll","replace","日本語・日本語","日本","英")}

        $OnClose
        {$unloadsaori("saori/unknown.dll")}
        """#
        try dictionary.write(to: master.appending(path: "misaka.txt"), atomically: true, encoding: .shiftJIS)
        let state = root.appending(path: "state")
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: true)
        let session = try NativeShioriSession(directoryURL: master, moduleURL: shiori, stateDirectoryURL: state, saoriCaller: registry)
        defer { try? session.close() }
        func event(_ event: String) throws -> String? {
            let message = "GET SHIORI/3.0\r\nCharset: UTF-8\r\nSecurityLevel: local\r\nID: \(event)\r\n\r\n"
            return try ShioriMessageParser.parseResponse(session.request(message)).value
        }
        #expect(try event("OnBoot") == "長さ：3")
        #expect(registry.call("other/unknown.dll", arguments: ["length", "日本語"]).isEmpty)
        #expect(try event("OnMouseDoubleClick") == "置換：英語・英語")
        _ = try event("OnClose")
        #expect(try event("OnBoot") == "長さ：3")
        _ = try event("OnClose")
        try session.close()
        #expect(try Data(contentsOf: dll) == original)
        let entries = store.snapshot().filter { $0.category == "SAORI" }
        #expect(entries.contains { $0.message.contains("phase=load backend=Windows DLL (emulated) status=1") })
        #expect(entries.contains { $0.message.contains("phase=call backend=Windows DLL (emulated) status=200") })
        #expect(entries.contains { $0.message.contains("phase=unload backend=Windows DLL (emulated)") })
        #expect(!entries.contains { $0.message.contains("日本語") || $0.message.contains("英語") })

        try Data([0]).write(to: dll)
        do {
            _ = try settings.openSaori(dll)
            Issue.record("changed DLL was accepted")
        } catch {
            #expect(error.localizedDescription.contains("SHA-256 changed"))
        }
    }
}
