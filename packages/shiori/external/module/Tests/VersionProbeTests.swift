import Foundation
import Testing
import UtataneModuleHost
import UtataneShiori

@Test(.enabled(if: ProcessInfo.processInfo.environment["UTATANE_PROBE_LIBS"] != nil), arguments: ["yaya", "yaya-6", "satori", "kawari", "akari", "misaka"])
func `version probe with native modules`(_ id: String) throws {
    let env = ProcessInfo.processInfo.environment
    let host = try URL(filePath: #require(env["UTATANE_PROBE_HOST"]))
    let libs = try URL(filePath: #require(env["UTATANE_PROBE_LIBS"]))
    func boot(probe: Bool) throws -> ShioriResponse? {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let master = root.appending(path: "master")
        try FileManager.default.createDirectory(at: master, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        func put(_ file: String, _ text: String, _ encoding: String.Encoding = .utf8) throws {
            try text.write(to: master.appending(path: file), atomically: true, encoding: encoding)
        }
        switch id {
        case "yaya", "yaya-6":
            try put("yaya.txt", "charset, UTF-8\ndic, test.dic\n")
            try put("test.dic", """
            request
            {
                count++
                "SHIORI/3.0 200 OK%(CHR(13))%(CHR(10))Charset: UTF-8%(CHR(13))%(CHR(10))Value: %(count)%(CHR(13))%(CHR(10))%(CHR(13))%(CHR(10))"
            }
            """)
        case "satori": try put("dic00.txt", "＊OnBoot\r\n：起動。\r\n", .shiftJIS)
        case "akari": try put("akari.txt", "＊OnBoot\n・（０）起動。\n")
        case "kawari":
            try put("kawari.ini", "dict : events.txt\r\n", .shiftJIS)
            try put("events.txt", "event.OnBoot : \\0起動\\e\r\n", .shiftJIS)
        case "misaka":
            try put("misaka.ini", "dictionaries\n{\nmisaka.txt\n}\n", .shiftJIS)
            try put("misaka.txt", "$OnBoot\n起動\n", .shiftJIS)
        default: Issue.record("unknown module")
        }
        let session = try NativeShioriSession(directoryURL: master, moduleURL: libs.appending(path: "lib\(id).dylib"), stateDirectoryURL: root, hostURL: host)
        defer { try? session.close() }
        if probe {
            do {
                let reply = try ShioriMessageParser.parseResponse(session.request(Shiori2Compatibility.versionRequest(charset: "UTF-8").serialized()))
                print("version probe \(id) \(reply.version) \(reply.statusCode)")
                #expect(reply.version == "SHIORI/3.0" && reply.statusCode == 200)
            } catch UtataneModuleError.callFailed(1, _) where id == "misaka" {
                // The module rejects the request but remains usable.
            } catch NativeShioriProcessError.hostFailure(4, _) where id == "akari" || id == "kawari" {
                do {
                    _ = try session.request("GET SHIORI/3.0\r\nID: OnBoot\r\nCharset: UTF-8\r\n\r\n")
                    Issue.record("Expected the host to close after an invalid response")
                } catch NativeShioriProcessError.ended {}
                return nil
            }
        }
        return try ShioriMessageParser.parseResponse(session.request("GET SHIORI/3.0\r\nID: OnBoot\r\nCharset: UTF-8\r\nSender: Utatane\r\n\r\n"))
    }
    let direct = try #require(try boot(probe: false))
    #expect(direct.statusCode == 200 && direct.value != nil)
    guard let after = try boot(probe: true) else { return }
    print("boot \(id) \(direct.statusCode) \(direct.value ?? "-") / \(after.statusCode) \(after.value ?? "-")")
    #expect(after.statusCode == 200)
    if id.hasPrefix("yaya") {
        #expect(direct.value == "1" && after.value == "2")
    } else {
        #expect(direct.value == after.value)
    }
}
