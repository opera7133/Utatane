import Foundation
import Testing
@testable import UtatanePlugin
import UtataneWindowsShiori

struct WindowsEmulatedPluginTests {
    @Test func `plugin sessions use the negotiated charset and commit only complete PLUGIN replies`() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let directory = root.appending(path: "plugins/test")
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let dll = directory.appending(path: "unknown.dll")
        try Data().write(to: dll)
        try "type,plugin\nname,Test\nid,test\nfilename,unknown.dll\ncharset,Shift_JIS\n"
            .write(to: directory.appending(path: "descript.txt"), atomically: true, encoding: .utf8)
        let plugin = try #require(PluginCatalog().load(from: [root.appending(path: "plugins")]).first)
        #expect(plugin.runtime == .windowsDLL(dll.resolvingSymlinksInPath()))
        let helper = root.appending(path: "fixture")
        let manifest = root.appending(path: "permissions.json")
        let digest = String(repeating: "a", count: 64)
        try JSONEncoder().encode([plugin.moduleURL.path: digest]).write(to: manifest)
        let state = root.appending(path: "state")
        let saved = Data(#"{"counter":"MQ=="}"#.utf8)
        let expected = PluginRequest(method: "GET", id: "OnMenuExec", sender: "さくら", references: [0: "選択"])
        func fixture(_ previous: Data, reply: String) throws {
            let version = PluginRequest(method: "GET", id: "version", charset: "Shift_JIS")
            let inputs = try [previous, #require(version.serialized().data(using: .shiftJIS)), Data(expected.serialized().utf8)]
            let outputs = [Data(), Data("PLUGIN/2.0 200 OK\r\nCharset: UTF-8\r\nValue: 1\r\n\r\n".utf8), Data(reply.utf8)]
            var script = "#!/bin/sh\nset -eu\n[ \"$#\" = 4 ] && [ \"$3\" = --state ] && [ \"$4\" = --content ] || exit 1\n"
            func send(_ bytes: Data) throws -> String {
                let frame = try bytes.isEmpty ? Data(count: 4) : WindowsShioriFrameCodec.encode(bytes)
                let packet = frame.map { String(format: "\\%03o", $0) }.joined()
                return "printf '\(packet)'\n"
            }
            for index in inputs.indices {
                let frame = try WindowsShioriFrameCodec.encode(inputs[index])
                try frame.write(to: root.appending(path: "expected-\(index)"))
                script += "dd bs=1 count=\(frame.count) 2>/dev/null | cmp - expected-\(index)\n"
                if index == 2, previous == saved {
                    script += "touch restored\n"
                }
                script += try send(outputs[index])
            }
            script += "cat >/dev/null\n"
            script += try send(previous == saved ? Data("{}".utf8) : saved)
            try script.write(to: helper, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)
        }
        try fixture(Data("{}".utf8), reply: "PLUGIN/2.0 200 OK\r\nScript: 返答\r\nEvent: OnReply\r\nReference0: 1\r\n\r\n")
        let config = try #require(WindowsEmulatedDLLSettings(environment: [
            "UTATANE_WINDOWS_DLL_NATIVE_HOST": helper.path,
            "UTATANE_WINDOWS_PLUGIN_APPROVALS": manifest.path
        ]))
        #expect(config.isConfiguredPlugin(dll, directory: directory))
        #expect(!config.isConfiguredPlugin(dll, directory: root.appending(path: "other")))
        #expect(!config.isConfiguredShiori(dll, masterDirectory: directory))
        #expect(!config.approvesSaori(dll))
        let runtime = PluginRuntime()
        func run() async throws -> PluginResponse? {
            let failures = await runtime.reload([plugin]) { item in
                try #require(try WindowsEmulatedPluginTransport(plugin: item, settings: config, stateDirectoryURL: state))
            }
            try #require(failures.isEmpty)
            _ = await runtime.broadcast(event: "version")
            return try await runtime.request(pluginIDOrName: plugin.id, event: "OnMenuExec", sender: "さくら", references: [0: "選択"])
        }
        let response = try await run()
        #expect(response?.script == "返答")
        #expect(response?.event == "OnReply")
        #expect(response?.references[0] == "1")
        await runtime.unloadAll()
        let folder = PluginStateStore(directoryURL: state).stateDirectoryURL(for: plugin)
        let file = try #require(fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first)
        #expect(file.lastPathComponent.hasPrefix("windows-plugin-"))
        #expect(try Data(contentsOf: file) == saved)
        try fixture(saved, reply: "SHIORI/3.0 200 OK\r\nValue: wrong protocol\r\n\r\n")
        await #expect(throws: (any Error).self) { try await run() }
        #expect(fm.fileExists(atPath: root.appending(path: "restored").path))
        await runtime.unloadAll()
        #expect(try Data(contentsOf: file) == saved)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["UTATANE_EMULATED_PLUGIN_DIRECTORY"] != nil))
    func `approved Windows plugin answers version and menu through the bundled helper`() async throws {
        let environment = ProcessInfo.processInfo.environment
        let source = try URL(filePath: #require(environment["UTATANE_EMULATED_PLUGIN_DIRECTORY"]))
        let helper = try URL(filePath: #require(environment["UTATANE_WINDOWS_DLL_NATIVE_HOST"]))
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let directory = root.appending(path: "Plugins")
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        try fm.copyItem(at: source, to: directory.appending(path: "test"))
        let plugin = try #require(PluginCatalog().load(from: [directory]).first)
        let grant = try #require(WindowsDLLApproval(dll: plugin.moduleURL, master: plugin.directory, role: .plugin, ghostName: plugin.name))
        var approvals = WindowsDLLApprovals(data: Data())
        approvals.allow([grant])
        let config = try #require(WindowsEmulatedDLLSettings(bundledHelper: helper, approvals: approvals))
        let runtime = PluginRuntime()
        let state = root.appending(path: "state")
        for _ in 0 ..< 2 {
            let failures = await runtime.reload([plugin]) { item in
                try #require(try WindowsEmulatedPluginTransport(plugin: item, settings: config, stateDirectoryURL: state))
            }
            try #require(failures.isEmpty)
            let version = try await runtime.request(pluginIDOrName: plugin.id, event: "version")
            #expect(version?.statusCode == 200)
            #expect(version?.headers["Value"] != nil)
            _ = await runtime.broadcast(method: "NOTIFY", event: "installedballoonname", references: [0: "Balloon"])
            let menu = try await runtime.request(pluginIDOrName: plugin.id, event: "OnMenuExec",
                                                 references: [0: "probe\u{1}test", 1: "0", 2: "0", 3: "0", 4: "0"])
            #expect(menu?.statusCode == 200)
            #expect(menu?.script?.isEmpty == false || menu?.event != nil)
            await runtime.unloadAll()
        }
        let folder = PluginStateStore(directoryURL: state).stateDirectoryURL(for: plugin)
        #expect(try fm.contentsOfDirectory(atPath: folder.path).contains { $0.hasSuffix(".json") })
    }
}
