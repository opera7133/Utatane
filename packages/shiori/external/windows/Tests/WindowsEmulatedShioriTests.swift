import CryptoKit
import Foundation
import Testing
import UtataneCore
import UtataneModuleHost
import UtataneShiori
@testable import UtataneWindowsShiori

struct WindowsEmulatedShioriTests {
    private let environment = ProcessInfo.processInfo.environment
    private let events: [GhostEvent] = [.boot, .mouse(.init(kind: .doubleClick, scope: 0, region: "Head", x: 0, y: 0)), .close]

    private func settings(_ dll: URL, digest: String, role: String = "SHIORI", root: URL? = nil, helper: URL? = nil) throws -> WindowsEmulatedDLLSettings {
        let manifest = (root ?? dll.deletingLastPathComponent()).appending(path: "allow.json")
        try JSONEncoder().encode([dll.resolvingSymlinksInPath().path: digest]).write(to: manifest)
        return try #require(WindowsEmulatedDLLSettings(environment: [
            "UTATANE_WINDOWS_DLL_NATIVE_HOST": helper?.path ?? environment["UTATANE_WINDOWS_DLL_NATIVE_HOST"] ?? "/unused",
            "UTATANE_WINDOWS_\(role)_APPROVALS": manifest.path
        ]))
    }

    @Test(arguments: ["exit", "stall", "memory"])
    func `a failed helper leaves the previous save and a second session intact`(_ failure: String) throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let digest = String(repeating: "0", count: 64)
        let saved = Data(#"{"save":"AQ=="}"#.utf8)
        let reply = "SHIORI/3.0 204 No Content\r\n\r\n"
        let memoryError = "Windows DLL memory limit exceeded"
        func packet(_ value: Data) throws -> String {
            try WindowsShioriFrameCodec.encode(value).map { String(format: "\\%03o", $0) }.joined()
        }

        /// The fixture consumes one saved state and a one-byte request using the real pipe protocol.
        func open(_ name: String, action: String) throws -> (WindowsEmulatedShiori, URL) {
            let dll = root.appending(path: name + ".dll").resolvingSymlinksInPath()
            try Data().write(to: dll)
            let helper = root.appending(path: name)
            let state = WindowsShioriState(directory: root, dll: dll, digest: digest, previous: nil, bundled: false)
            try saved.write(to: state.file)
            let script = """
            #!/bin/sh
            set -e
            dd bs=1 count=\(4 + saved.count) >/dev/null 2>/dev/null
            printf '\\000\\000\\000\\000'
            dd bs=1 count=5 >/dev/null 2>/dev/null
            \(action)
            """
            try Data(script.utf8).write(to: helper)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)
            let config = try settings(dll, digest: digest, helper: helper)
            let session = try #require(try config.openApprovedShiori(dll, masterDirectory: root, charset: "UTF-8", stateDirectory: root))
            return (session, state.file)
        }

        let action = switch failure {
        case "stall": "exec /bin/sleep 30"
        case "memory": try "printf '\\377\\377\\377\\377" + packet(Data(memoryError.utf8)) + "'"
        default: "kill -KILL $$"
        }
        let (healthy, _) = try open("healthy", action: "printf '\\376\\377\\377\\377" + packet(Data(reply.utf8)) + packet(saved) + "'")
        let (failed, file) = try open("failed", action: action)
        let expected = failure == "stall" ? "timed out" : failure == "memory" ? memoryError : "exited"
        let error = try #require(throws: (any Error).self) { try failed.request("X") }
        #expect(error.localizedDescription.contains(expected))
        #expect(failed.isStopped)
        #expect(throws: (any Error).self) { try failed.close() }
        #expect(try Data(contentsOf: file) == saved)
        #expect(try healthy.request("X") == reply)
        #expect(healthy.deniedSaoriLoad)
        try healthy.close()
    }

    @Test func `native host needs both an absolute executable path and a manifest`() throws {
        let manifest = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: manifest) }
        try JSONEncoder().encode(["/fixture.dll": String(repeating: "0", count: 64)]).write(to: manifest)
        var env = ["UTATANE_WINDOWS_SHIORI_APPROVALS": manifest.path]
        #expect(WindowsEmulatedDLLSettings(environment: env) == nil)
        env["UTATANE_WINDOWS_DLL_NATIVE_HOST"] = "relative-host"
        #expect(WindowsEmulatedDLLSettings(environment: env) == nil)
        env["UTATANE_WINDOWS_DLL_NATIVE_HOST"] = "/absolute-host"
        #expect(WindowsEmulatedDLLSettings(environment: env) != nil)
        env["UTATANE_WINDOWS_SHIORI_APPROVALS"] = nil
        #expect(WindowsEmulatedDLLSettings(environment: env) == nil)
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
        #expect(!shiori.isConfiguredShiori(dll, masterDirectory: temp))
        #expect(!shiori.approvesSaori(dll))
        #expect(try shiori.openApprovedShiori(dll, masterDirectory: temp.appending(path: "other"), charset: "UTF-8") == nil)
        #expect(throws: (any Error).self) { try shiori.openApprovedShiori(dll, masterDirectory: temp, charset: "UTF-8") }
    }

    private func requestImage() -> Data {
        var data = Data(count: 1024)
        func put(_ offset: Int, _ value: UInt32) {
            withUnsafeBytes(of: value.littleEndian) { data.replaceSubrange(offset ..< offset + 4, with: $0) }
        }
        put(0, 0x5A4D)
        put(60, 128)
        put(128, 0x4550)
        put(132, 0x0001_014C)
        put(148, 0x2002_00E0)
        put(152, 0x10B)
        put(244, 16)
        put(248, 4096)
        put(252, 128)
        put(388, 4096)
        put(392, 512)
        put(396, 512)
        put(536, 1)
        put(544, 4160)
        put(576, 4176)
        data.replaceSubrange(592 ..< 600, with: "request\0".utf8)
        return data
    }

    @Test func `Lua requires a paired approval for the same role and bytes`() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: UUID().uuidString)
        let master = root.appending(path: "master")
        try fm.createDirectory(at: master, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let dll = master.appending(path: "module.dll")
        let runtime = master.appending(path: "lua54.dll")
        let outside = root.appending(path: "outside.dll")
        func candidate() -> WindowsDLLApproval? {
            WindowsDLLApproval(dll: dll, master: master, role: .shiori, ghostName: "Test")
        }
        var image = requestImage()
        func put(_ offset: Int, _ value: UInt32) {
            withUnsafeBytes(of: value.littleEndian) { image.replaceSubrange(offset ..< offset + 4, with: $0) }
        }
        try image.write(to: dll)
        let ordinary = try #require(candidate())
        #expect(!ordinary.includesLua54)
        put(256, 4224)
        put(260, 40)
        put(652, 4288)
        put(656, 4320)
        image.replaceSubrange(704 ..< 714, with: "LUA54.DLL\0".utf8)
        try image.write(to: dll)
        #expect(candidate() == nil)
        try image.write(to: outside)
        try fm.createSymbolicLink(at: runtime, withDestinationURL: outside)
        #expect(candidate() == nil)
        try fm.removeItem(at: runtime)
        try fm.linkItem(at: outside, to: runtime)
        #expect(candidate() == nil)
        try fm.removeItem(at: runtime)
        try image.write(to: runtime)
        let grant = try #require(candidate())
        #expect(grant.includesLua54)
        var saved = WindowsDLLApprovals(data: Data())
        saved.allow([grant])
        let helper = URL(filePath: "/usr/bin/true")
        func settings(_ data: Data) throws -> WindowsEmulatedDLLSettings {
            try #require(WindowsEmulatedDLLSettings(bundledHelper: helper, approvals: WindowsDLLApprovals(data: data)))
        }
        let config = try settings(saved.encoded())
        #expect(config.isConfiguredShiori(dll, masterDirectory: master))
        #expect(!config.isConfiguredPlugin(dll, directory: master))
        var legacy = try #require(try JSONSerialization.jsonObject(with: saved.encoded()) as? [[String: Any]])
        legacy[0]["luaDigest"] = nil
        let old = try settings(JSONSerialization.data(withJSONObject: legacy))
        #expect(!old.isConfiguredShiori(dll, masterDirectory: master))
        let folder = master.appending(path: "lib/sub")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let extensionURL = folder.appending(path: "extra.dll")
        var module = image
        module.replaceSubrange(592 ..< 606, with: "luaopen_extra\0".utf8)
        try module.write(to: extensionURL)
        #expect(!config.isConfiguredShiori(dll, masterDirectory: master))
        let extended = try #require(candidate())
        #expect(extended.luaExtensionNames == ["lib/sub/extra.dll"])
        var paired = saved
        paired.allow([extended])
        let extensions = try settings(paired.encoded())
        #expect(extensions.isConfiguredShiori(dll, masterDirectory: master))
        try (module + Data([0])).write(to: extensionURL)
        #expect(!extensions.isConfiguredShiori(dll, masterDirectory: master))
        try fm.removeItem(at: extensionURL)
        try fm.createSymbolicLink(at: extensionURL, withDestinationURL: outside)
        #expect(!extensions.isConfiguredShiori(dll, masterDirectory: master))
        #expect(config.isConfiguredShiori(dll, masterDirectory: master))
        try (image + Data([0])).write(to: runtime)
        #expect(!config.isConfiguredShiori(dll, masterDirectory: master))
        #expect(try config.openApprovedShiori(dll, masterDirectory: master, charset: "UTF-8") == nil)
        try saved.allow([#require(candidate())])
        #expect(try settings(saved.encoded()).isConfiguredShiori(dll, masterDirectory: master))
        try fm.removeItem(at: runtime)
        #expect(!config.isConfiguredShiori(dll, masterDirectory: master))
    }

    @Test func `content approvals cover dictionary changes and preserve private saves`() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: UUID().uuidString)
        let master = root.appending(path: "master")
        try fm.createDirectory(at: master.appending(path: "dic"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let dll = master.appending(path: "unknown.dll")
        try requestImage().write(to: dll)
        let dictionary = master.appending(path: "dic/main.dic")
        try Data("talk".utf8).write(to: dictionary)
        func grant(_ role: WindowsDLLApproval.Role) throws -> WindowsDLLApproval {
            try #require(WindowsDLLApproval(dll: dll, master: master, role: role, ghostName: "Test"))
        }
        let original = try grant(.shiori)
        var saved = WindowsDLLApprovals(data: Data())
        try saved.allow([original, grant(.plugin), grant(.saori)])
        func settings(_ data: Data) throws -> WindowsEmulatedDLLSettings {
            try #require(WindowsEmulatedDLLSettings(bundledHelper: URL(filePath: "/usr/bin/true"), approvals: WindowsDLLApprovals(data: data)))
        }
        let config = try settings(saved.encoded())
        var legacy = try #require(try JSONSerialization.jsonObject(with: saved.encoded()) as? [[String: Any]])
        for index in legacy.indices {
            legacy[index]["contentManifest"] = nil
        }
        let old = try settings(JSONSerialization.data(withJSONObject: legacy))
        #expect(!old.isConfiguredShiori(dll, masterDirectory: master))
        #expect(old.hasSavedShioriApproval(for: dll))
        #expect(!old.hasSavedShioriApproval(for: master.appending(path: "different.dll")))
        #expect(!old.isConfiguredPlugin(dll, directory: master))
        #expect(old.approvesSaori(dll))
        try Data("save".utf8).write(to: root.appending(path: "state.json"))
        try Data().write(to: master.appending(path: ".DS_Store"))
        #expect(config.isConfiguredShiori(dll, masterDirectory: master))
        #expect(config.isConfiguredPlugin(dll, directory: master))
        try Data("edit".utf8).write(to: dictionary)
        #expect(config.hasSavedShioriApproval(for: dll))
        #expect(!config.isConfiguredShiori(dll, masterDirectory: master))
        #expect(!config.isConfiguredPlugin(dll, directory: master))
        #expect(try config.openApprovedShiori(dll, masterDirectory: master, charset: "UTF-8") == nil)
        #expect(try config.openApprovedPlugin(dll, directory: master, stateDirectory: root) == nil)
        #expect(config.approvesSaori(dll))
        let changed = try grant(.shiori)
        #expect(changed.changedFiles(since: original) == ["dic/main.dic"])
        saved.allow([changed])
        let refreshed = try settings(saved.encoded())
        #expect(refreshed.isConfiguredShiori(dll, masterDirectory: master))
        try Data().write(to: master.appending(path: "index.lua"))
        #expect(!refreshed.isConfiguredShiori(dll, masterDirectory: master))
        try fm.removeItem(at: dictionary)
        #expect(try grant(.shiori).changedFiles(since: changed) == ["dic/main.dic", "index.lua"])
    }

    @Test func `bundled host permission follows role path and bytes and can be revoked`() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let master = root.appending(path: "ghost/master")
        try FileManager.default.createDirectory(at: master, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let dll = master.appending(path: "unknown.dll")
        func candidate(_ role: WindowsDLLApproval.Role) -> WindowsDLLApproval? {
            WindowsDLLApproval(dll: dll, master: master, role: role, ghostName: "Test")
        }
        var data = requestImage()
        data.resetBytes(in: 592 ..< 600)
        try data.write(to: dll)
        #expect(candidate(.shiori) == nil)
        data.replaceSubrange(592 ..< 600, with: "request\0".utf8)
        try data.write(to: dll)
        let grant = try #require(candidate(.shiori))
        let other = master.appending(path: "other.dll")
        try data.write(to: other)
        let outside = root.appending(path: "outside.dll")
        try data.write(to: outside)
        let link = master.appending(path: "link.dll")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        #expect(WindowsDLLApproval(dll: link, master: master, role: .shiori, ghostName: "Test") == nil)
        var saved = WindowsDLLApprovals(data: Data("invalid".utf8))
        let helper = URL(filePath: "/usr/bin/true")
        #expect(WindowsEmulatedDLLSettings(bundledHelper: helper, approvals: saved) == nil)
        saved.allow([grant, grant])
        saved = try WindowsDLLApprovals(data: saved.encoded())
        #expect(saved.entries == [grant])
        let config = try #require(WindowsEmulatedDLLSettings(bundledHelper: helper, approvals: saved))
        #expect(config.isConfiguredShiori(dll, masterDirectory: master))
        #expect(!config.approvesSaori(dll))
        #expect(!config.isConfiguredShiori(other, masterDirectory: master))
        #expect(!config.isConfiguredPlugin(dll, directory: master))
        #expect(try config.openApprovedPlugin(dll, directory: master, stateDirectory: root) == nil)
        let plugin = try #require(candidate(.plugin))
        saved.allow([plugin])
        let combined = try #require(WindowsEmulatedDLLSettings(bundledHelper: helper, approvals: WindowsDLLApprovals(data: saved.encoded())))
        #expect(combined.isConfiguredPlugin(dll, directory: master))
        #expect(!combined.isConfiguredPlugin(other, directory: master))
        #expect(!combined.isConfiguredPlugin(dll, directory: root.appending(path: "other")))
        #expect(WindowsDLLApproval(dll: link, master: master, role: .plugin, ghostName: "Test") == nil)
        saved.revoke(plugin)
        let revoked = try #require(WindowsEmulatedDLLSettings(bundledHelper: helper, approvals: saved))
        #expect(!revoked.isConfiguredPlugin(dll, directory: master))
        #expect(revoked.isConfiguredShiori(dll, masterDirectory: master))
        data.append(1)
        try data.write(to: dll)
        #expect(!config.isConfiguredShiori(dll, masterDirectory: master))
        #expect(!combined.isConfiguredPlugin(dll, directory: master))
        #expect(try combined.openApprovedPlugin(dll, directory: master, stateDirectory: root) == nil)
        let update = try #require(candidate(.shiori))
        let saori = try #require(candidate(.saori))
        saved.allow([update, saori])
        #expect(saved.entries.map(\.id) == [update.id, saori.id])
        #expect(saved.entries.first?.previousDigest == grant.digest)
        saved.revoke(update)
        let remaining = try #require(WindowsEmulatedDLLSettings(bundledHelper: helper, approvals: saved))
        #expect(!remaining.isConfiguredShiori(dll, masterDirectory: master))
        #expect(remaining.approvesSaori(dll))
        #expect(!remaining.isConfiguredPlugin(dll, directory: master))
        data.replaceSubrange(376 ..< 379, with: "UPX".utf8)
        try data.write(to: dll)
        #expect(candidate(.shiori) == nil)
        #expect(!remaining.approvesSaori(dll))
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["UTATANE_EMULATED_KAGARI_DLL"] != nil))
    func `Windows Kagari loads a Lua module and restores virtual state`() throws {
        let source = try URL(filePath: #require(environment["UTATANE_EMULATED_KAGARI_DLL"]))
        let helper = try URL(filePath: #require(environment["UTATANE_WINDOWS_DLL_NATIVE_HOST"]))
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let master = root.appending(path: "master")
        let state = root.appending(path: "state")
        let fm = FileManager.default
        try fm.createDirectory(at: master.appending(path: "lib"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let dll = master.appending(path: "renamed.dll")
        let lua = master.appending(path: "lua54.dll")
        try fm.copyItem(at: source, to: dll)
        try fm.copyItem(at: source.deletingLastPathComponent().appending(path: "lua54.dll"), to: lua)
        try "return '会話'".write(to: master.appending(path: "lib/helper.lua"), atomically: true, encoding: .utf8)
        let script = #"""
        local helper = require("helper")
        local count, root = 0
        return {
          load = function(path)
            root = path
            assert(not io.open(path .. "lua54.dll", "rb"))
            local f = io.open(path .. "count.txt", "r")
            if f then count = tonumber(f:read("*a")); f:close() end
            return true
          end,
          request = function(req)
            assert(not pcall(error, "caught"))
            count = count + 1
            return "SHIORI/3.0 200 OK\r\nCharset: UTF-8\r\nValue: " .. helper .. count .. "\r\n\r\n"
          end,
          unload = function()
            local f = assert(io.open(root .. "count.txt", "w"))
            f:write(tostring(count)); f:close()
            return true
          end
        }
        """#
        try script.write(to: master.appending(path: "index.lua"), atomically: true, encoding: .utf8)
        let grant = try #require(WindowsDLLApproval(dll: dll, master: master, role: .shiori, ghostName: "Lua"))
        #expect(grant.includesLua54)
        var saved = WindowsDLLApprovals(data: Data())
        saved.allow([grant])
        let config = try #require(WindowsEmulatedDLLSettings(bundledHelper: helper, approvals: WindowsDLLApprovals(data: saved.encoded())))
        for pass in 0 ... 1 {
            let session = try #require(try config.openApprovedShiori(dll, masterDirectory: master, charset: "UTF-8", stateDirectory: state))
            for (index, event) in events.enumerated() {
                let request = GhostEventShioriAdapter().request(for: event)
                let response = try ShioriMessageParser.parseResponse(session.request(request.serialized()))
                #expect(response.value == "会話\(pass * events.count + index + 1)")
            }
            try session.close()
            #expect(!fm.fileExists(atPath: master.appending(path: "count.txt").path))
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["UTATANE_EMULATED_KAGARI_MASTER"] != nil))
    func `Windows Lua extensions load in a real dictionary and reopen`() throws {
        let source = try URL(filePath: #require(environment["UTATANE_EMULATED_KAGARI_MASTER"]))
        let helper = try URL(filePath: #require(environment["UTATANE_WINDOWS_DLL_NATIVE_HOST"]))
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let master = root.appending(path: "master")
        let state = root.appending(path: "state")
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try fm.copyItem(at: source, to: master)
        let dll = master.appending(path: "kagari.dll")
        let grant = try #require(WindowsDLLApproval(dll: dll, master: master, role: .shiori, ghostName: "Lua"))
        try #require(!grant.luaExtensionNames.isEmpty)
        var saved = WindowsDLLApprovals(data: Data())
        saved.allow([grant])
        let settings = try #require(WindowsEmulatedDLLSettings(bundledHelper: helper, approvals: WindowsDLLApprovals(data: saved.encoded())))
        let file = WindowsShioriState(directory: state, dll: dll.resolvingSymlinksInPath(), digest: grant.digest, previous: nil, bundled: true).file
        for _ in 0 ..< 2 {
            let session = try #require(try settings.openApprovedShiori(dll, masterDirectory: master, charset: "UTF-8", stateDirectory: state))
            let language = GhostEventShioriAdapter().request(for: .shiori(id: "OnLanguageChange", references: [0: "Japanese"]))
            _ = try session.request(ShioriRequest(method: "NOTIFY", version: "SHIORI/3.0", headers: language.headers).serialized())
            for event: GhostEvent in [.boot, .mouse(.init(kind: .doubleClick, scope: 0, region: "", x: 0, y: 0)), .close] {
                let request = GhostEventShioriAdapter().request(for: event)
                let response = try ShioriMessageParser.parseResponse(session.request(request.serialized()))
                #expect(response.statusCode == 200)
                #expect(response.value?.isEmpty == false)
                #expect(response.headers["ErrorDescription"] == nil)
            }
            try session.close()
            let records = try JSONDecoder().decode([String: Data].self, from: Data(contentsOf: file))
            #expect(records["kagari_save.lua"]?.isEmpty == false)
        }
    }

    @Test(arguments: ["YAYA5", "YAYA6", "SATORI", "KAWARI"].filter {
        ProcessInfo.processInfo.environment["UTATANE_EMULATED_\($0)_DLL"] != nil
    })
    func `approved Windows engines read a synthetic dictionary and reopen`(_ engine: String) throws {
        let source = try URL(filePath: #require(environment["UTATANE_EMULATED_\(engine)_DLL"]))
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let master = root.appending(path: "master")
        let state = root.appending(path: "state")
        try FileManager.default.createDirectory(at: master, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let yaya = engine.hasPrefix("YAYA")
        let dll = master.appending(path: yaya ? "renamed.dll" : source.lastPathComponent)
        try FileManager.default.copyItem(at: source, to: dll)
        let helper = try URL(filePath: #require(environment["UTATANE_WINDOWS_DLL_NATIVE_HOST"]))
        func put(_ name: String, _ text: String) throws {
            let data = try #require(text.data(using: yaya ? .utf8 : .shiftJIS))
            try data.write(to: master.appending(path: name))
        }
        if yaya {
            try put("renamed.txt", "charset, UTF-8\r\ndic, test.dic\r\n")
            try put("test.dic", """
            request
            {
                count++
                "SHIORI/3.0 200 OK%(CHR(13))%(CHR(10))Charset: UTF-8%(CHR(13))%(CHR(10))Value: hello%(count)%(CHR(13))%(CHR(10))%(CHR(13))%(CHR(10))"
            }

            """.replacingOccurrences(of: "\n", with: "\r\n"))
        } else if engine == "SATORI" {
            try put("dic00.txt", "＊OnBoot\r\n：起動。\r\n\r\n＊OnMouseDoubleClick\r\n：会話。\r\n")
        } else {
            try put("kawari.ini", "dict : events.txt\r\n")
            try put("events.txt", "event.OnBoot : \\0起動\\e\r\nevent.OnMouseDoubleClick : \\0会話\\e\r\n")
        }
        let grant = try #require(WindowsDLLApproval(dll: dll, master: master, role: .shiori, ghostName: engine))
        var approvals = WindowsDLLApprovals(data: Data())
        approvals.allow([grant])
        let config = try #require(WindowsEmulatedDLLSettings(bundledHelper: helper, approvals: approvals))
        #expect(config.isConfiguredShiori(dll, masterDirectory: master))
        for pass in 0 ... 1 {
            let session = try #require(try config.openApprovedShiori(dll, masterDirectory: master, charset: "UTF-8", stateDirectory: state))
            for (index, event) in events.enumerated() {
                let request = GhostEventShioriAdapter().request(for: event)
                let response = try ShioriMessageParser.parseResponse(session.request(request.serialized()))
                if yaya {
                    #expect(response.value == "hello\(pass * events.count + index + 1)")
                } else if index < 2 {
                    #expect(response.value?.contains(index == 0 ? "起動" : "会話") == true)
                } else {
                    #expect([200, 204].contains(response.statusCode))
                }
            }
            try session.close()
            if yaya || engine == "SATORI" {
                let name = yaya ? "renamed_variable.cfg" : "satori_savedata.txt"
                let file = WindowsShioriState(directory: state, dll: dll.resolvingSymlinksInPath(), digest: grant.digest, previous: nil, bundled: true).file
                let saved = try JSONDecoder().decode([String: Data].self, from: Data(contentsOf: file))
                #expect(saved[name]?.isEmpty == false)
                #expect(!FileManager.default.fileExists(atPath: master.appending(path: name).path))
            }
        }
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
        #expect(config.isConfiguredShiori(dll, masterDirectory: temp))
        #expect(!config.isConfiguredShiori(dll, masterDirectory: temp.appending(path: "other")))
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

    private func prepareDemo(in root: URL) throws -> (URL, URL, URL, WindowsDLLApproval) {
        let source = try URL(filePath: #require(environment["UTATANE_EMULATED_AOSORA_MASTER"]))
        let master = root.appending(path: "ghost/master")
        try FileManager.default.createDirectory(at: master, withIntermediateDirectories: true)
        let dll = master.appending(path: "unknown.dll")
        try FileManager.default.copyItem(at: source.appending(path: "aosora.dll"), to: dll)
        let digest = try SHA256.hash(data: Data(contentsOf: dll)).map { String(format: "%02x", $0) }.joined()
        try #require([
            "8960406c3fc43c3accd0c79971cff4e66aa90aba02b1764a1d09d3308adbb30c",
            "5210ca01241f8233ba66481602e490d1d7807ea4a17325bd5891e216d1fe2ad9",
            "7a3731f3a7fa1c715e5f3b9907b983d6d7962c69072de1aa33fba2231fb9df41"
        ].contains(digest))
        for name in ["ghost.asproj", "main.as", "bootend.as", "menu.as", "talk.as", "ukafeed.as"] {
            try FileManager.default.copyItem(at: source.appending(path: name), to: master.appending(path: name))
        }
        let helper = try URL(filePath: #require(environment["UTATANE_WINDOWS_DLL_NATIVE_HOST"]))
        let grant = try #require(WindowsDLLApproval(dll: dll, master: master, role: .shiori, ghostName: "Demo"))
        return (master, dll, helper, grant)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["UTATANE_EMULATED_AOSORA_MASTER"] != nil &&
            ProcessInfo.processInfo.environment["UTATANE_EMULATED_SAORI_TEST_DLL"] != nil))
    func `aosora directly requests an independently approved SSU`() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let (master, dll, helper, _) = try prepareDemo(in: root)
        let ssu = master.appending(path: "saori/test.dll")
        try FileManager.default.createDirectory(at: ssu.deletingLastPathComponent(), withIntermediateDirectories: true)
        let source = try URL(filePath: #require(environment["UTATANE_EMULATED_SAORI_TEST_DLL"]))
        try FileManager.default.copyItem(at: source, to: ssu)
        let nested = try #require(WindowsDLLApproval(dll: ssu, master: master, role: .saori, ghostName: "Demo"))
        try #require(nested.digest == "6de86a33ba550cd8fbe7a365ba6abdb59161275927d7dca1b0a5102bedf89102")
        let script = master.appending(path: "main.as")
        let probe = """

        function OnSaoriTest {
            local testModule = Saori.Load("saori/test.dll");
            return "probe=" + testModule.Request("length", "日本語").Result;
        }

        """
        try (Data(contentsOf: script) + Data(probe.utf8)).write(to: script, options: .atomic)
        let grant = try #require(WindowsDLLApproval(dll: dll, master: master, role: .shiori, ghostName: "Demo"))
        func open(_ grants: [WindowsDLLApproval]) throws -> WindowsEmulatedShiori {
            var approvals = WindowsDLLApprovals(data: Data())
            approvals.allow(grants)
            let config = try #require(WindowsEmulatedDLLSettings(bundledHelper: helper, approvals: approvals))
            return try #require(try config.openApprovedShiori(dll, masterDirectory: master, charset: "UTF-8"))
        }
        let request = GhostEventShioriAdapter().request(for: .shiori(id: "OnSaoriTest", references: [:]), context: .init(charset: "UTF-8")).serialized()
        let unapproved = try open([grant])
        #expect(try !unapproved.request(request).contains("probe=3"))
        #expect(unapproved.deniedSaoriLoad && !unapproved.isStopped)
        try unapproved.close()
        let approved = try open([grant, nested])
        let reply = try ShioriMessageParser.parseResponse(approved.request(request))
        #expect(reply.playableScriptValue == "probe=3")
        #expect(!approved.deniedSaoriLoad)
        try approved.close()
        let changed = try open([grant, nested])
        try (Data(contentsOf: ssu) + Data([0])).write(to: ssu, options: .atomic)
        let error = try #require(throws: (any Error).self) { try changed.request(request) }
        #expect(error.localizedDescription.contains("SAORI load failed"))
        #expect(changed.isStopped)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["UTATANE_EMULATED_AOSORA_MASTER"] != nil))
    func `renamed aosora demo talks and restores its menu selection without a native module`() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let (master, dll, helper, grant) = try prepareDemo(in: root)
        let state = root.appending(path: "state")
        var saved = WindowsDLLApprovals(data: Data())
        saved.allow([grant])
        let config = try #require(WindowsEmulatedDLLSettings(bundledHelper: helper, approvals: WindowsDLLApprovals(data: saved.encoded())))
        try #require(config.isConfiguredShiori(dll, masterDirectory: master))
        func open() throws -> WindowsEmulatedShiori {
            try #require(try config.openApprovedShiori(dll, masterDirectory: master, charset: "UTF-8", stateDirectory: state))
        }
        func script(_ session: WindowsEmulatedShiori, _ event: GhostEvent) throws -> String {
            let request = GhostEventShioriAdapter().request(for: event, context: .init(charset: session.charset))
            let reply = try ShioriMessageParser.parseResponse(session.request(request.serialized()))
            try #require(reply.statusCode == 200)
            let value = try #require(reply.playableScriptValue)
            #expect(value.unicodeScalars.contains { $0.value > 127 })
            return value
        }
        let first = try open()
        // Startup sends one Reference per font. A page per small CRT allocation exhausts the guest here.
        let fonts = Dictionary(uniqueKeysWithValues: (0 ..< 1600).map { ($0, "ExampleFont-Regular-\($0)") })
        let notify = GhostEventShioriAdapter().request(
            for: .notification(id: "OnNotifyFontInfo", references: fonts), context: .init(charset: first.charset)
        )
        let reply = try ShioriMessageParser.parseResponse(first.request(notify.serialized()))
        #expect(reply.statusCode == 204)
        _ = try script(first, .boot)
        let menu = try script(first, .mouse(.init(kind: .doubleClick, scope: 0, region: "", x: 0, y: 0)))
        #expect(menu.contains("OnChagneTalkInterval"))
        _ = try script(first, .shiori(id: "OnChoiceSelect", references: [0: "ランダムトーク"]))
        let interval = GhostEvent.shiori(id: "OnChagneTalkInterval", references: [:])
        #expect(try script(first, interval).contains("OnSetTalkInterval,180]←"))
        let change = GhostEvent.shiori(id: "OnSetTalkInterval", references: [0: "120"])
        #expect(try script(first, change).contains("OnSetTalkInterval,120]←"))
        _ = try script(first, .close)
        try first.close()
        let second = try open()
        _ = try script(second, .boot)
        #expect(try script(second, interval).contains("OnSetTalkInterval,120]←"))
        try second.close()
        #expect(!FileManager.default.fileExists(atPath: master.appending(path: "savedata.asv").path))
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["UTATANE_EMULATED_EMO_MASTER"] != nil))
    func `renamed lua shiori reopens nested state`() throws {
        let source = try URL(filePath: #require(environment["UTATANE_EMULATED_EMO_MASTER"]))
        let host = try #require(environment["UTATANE_WINDOWS_DLL_NATIVE_HOST"])
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let master = root.appending(path: "ghost/master")
        let state = root.appending(path: "state")
        try FileManager.default.createDirectory(at: master.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.copyItem(at: source, to: master)
        let dll = master.appending(path: "unknown.dll")
        try FileManager.default.moveItem(at: master.appending(path: "emo.dll"), to: dll)
        let digest = "79a6f8ae43270d3bfb8a25b2064d6bbc1e89d471cdc100bac1e7f9f327f8aa6d"
        var permissions = WindowsDLLApprovals(data: Data())
        func approve() throws -> WindowsEmulatedDLLSettings {
            try permissions.allow([#require(WindowsDLLApproval(dll: dll, master: master, role: .shiori, ghostName: "Lua"))])
            return try #require(WindowsEmulatedDLLSettings(bundledHelper: URL(filePath: host), approvals: permissions))
        }
        try #require(WindowsDLLApproval.matches(dll, digest: digest))
        var config = try approve()
        func open() throws -> WindowsEmulatedShiori {
            try #require(try config.openApprovedShiori(dll, masterDirectory: master, charset: "UTF-8", stateDirectory: state))
        }
        func event(_ session: WindowsEmulatedShiori, _ event: GhostEvent, status: Int = 200) throws {
            let request = GhostEventShioriAdapter().request(for: event, context: .init(charset: session.charset))
            let reply = try ShioriMessageParser.parseResponse(session.request(request.serialized()))
            #expect(reply.statusCode == status)
            #expect(reply.headers["X-Catch"] == nil)
            if status == 200 {
                let value = try #require(reply.playableScriptValue)
                #expect(value.contains("\\") && value.unicodeScalars.contains { $0.value > 127 })
            }
        }
        func snapshot() throws -> Data {
            let files = try FileManager.default.contentsOfDirectory(at: state, includingPropertiesForKeys: nil)
            let json = try Data(contentsOf: #require(files.first { $0.pathExtension == "json" }))
            let records = try JSONDecoder().decode([String: Data].self, from: json)
            #expect(records.keys.allSatisfy { $0.hasPrefix("profile\\") && !$0.hasSuffix(".log") })
            return try #require(records["profile\\emo\\save\\save.lua"])
        }
        let session = try open()
        try event(session, .shiori(id: "OnFirstBoot", references: [0: "0"]))
        try event(session, .boot)
        try event(session, .mouse(.init(kind: .doubleClick, scope: 0, region: "Head", x: 0, y: 0)))
        // This distribution records unhandled GET IDs. Only the first session sees this marker.
        let marker = "OnTest" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        try event(session, .shiori(id: marker, references: [:]), status: 204)
        try event(session, .close, status: 204)
        try session.close()
        let first = try snapshot()
        #expect(first.range(of: Data(marker.utf8)) != nil)
        // Change the approved image without changing its PE sections.
        try (Data(contentsOf: dll) + Data([0])).write(to: dll)
        #expect(!config.isConfiguredShiori(dll, masterDirectory: master))
        config = try approve()
        let second = try open()
        try event(second, .boot)
        try event(second, .shiori(id: "OnSecondSessionProbe", references: [:]), status: 204)
        try second.close()
        let saved = try snapshot()
        #expect(saved.range(of: Data(marker.utf8)) != nil)
        #expect(saved.range(of: Data("OnSecondSessionProbe".utf8)) != nil)
        #expect(!FileManager.default.fileExists(atPath: master.appending(path: "profile").path))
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

@Test func `windows save migration and recovery`() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    func store(_ path: String, _ digest: String, _ previous: String? = nil, bundled: Bool = true) -> WindowsShioriState {
        WindowsShioriState(directory: root, dll: root.appending(path: path), digest: digest, previous: previous, bundled: bundled)
    }
    let old = store("one.dll", "A", bundled: false)
    let a = Data(#"{"save":"AQ=="}"#.utf8)
    let b = Data(#"{"save":"Ag=="}"#.utf8)
    try old.save(a, replacing: old.load())
    let updated = store("one.dll", "B", "A")
    let first = try updated.load()
    #expect(first.bytes == a)
    try updated.save(b, replacing: first)
    #expect(try Data(contentsOf: updated.backup) == a)
    #expect(try old.load().bytes == a)
    #expect(try store("one.dll", "C").load().bytes == b)
    #expect(try store("two.dll", "B").load().bytes == Data("{}".utf8))
    #expect(throws: WindowsShioriState.Failure.self) { try updated.save(a, replacing: first) }
    try updated.save(a, replacing: updated.load())
    try Data("{".utf8).write(to: updated.file)
    let recovered = try updated.load()
    #expect(recovered.recovered && recovered.bytes == b)
    try updated.save(b, replacing: recovered)
    #expect(try !updated.load().recovered)
    try FileManager.default.removeItem(at: updated.file)
    try FileManager.default.createSymbolicLink(at: updated.file, withDestinationURL: old.file)
    #expect(throws: WindowsShioriState.Failure.self) { try updated.load() }
}
