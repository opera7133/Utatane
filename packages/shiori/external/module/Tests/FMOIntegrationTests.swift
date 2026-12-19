import Foundation
import Testing
import UtataneModuleHost
import UtataneNetwork
import UtataneShiori

@Test(.enabled(if: ProcessInfo.processInfo.environment["UTATANE_FMO_TEST_LIBS"] != nil))
func `yaya read FMO`() throws {
    let env = ProcessInfo.processInfo.environment
    let host = try URL(filePath: #require(env["UTATANE_FMO_TEST_HOST"]))
    let libs = try URL(filePath: #require(env["UTATANE_FMO_TEST_LIBS"]))
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: root)
        FMOSnapshot.current = ""
    }
    try "charset, UTF-8\ndic, probe.dic\n".write(to: root.appending(path: "yaya.txt"), atomically: true, encoding: .utf8)
    try #"""
    request
    {
        _data = READFMO()
        _found = STRSTR(_data, "さくら", 0)
        "SHIORI/3.0 200 OK%(CHR(13))%(CHR(10))Charset: UTF-8%(CHR(13))%(CHR(10))Value: %(_found)%(CHR(13))%(CHR(10))%(CHR(13))%(CHR(10))"
    }
    """#.write(to: root.appending(path: "probe.dic"), atomically: true, encoding: .utf8)
    for id in ["yaya", "yaya-6"] {
        let session = try NativeShioriSession(directoryURL: root, moduleURL: libs.appending(path: "out-\(id)/lib\(id).dylib"), hostURL: host)
        defer { try? session.close() }
        let message = "GET SHIORI/3.0\r\nID: OnBoot\r\nCharset: UTF-8\r\n\r\n"
        FMOSnapshot.current = SSTPFMORecord.serialize([.init(ghostDirectory: root, basewareDirectory: root, name: "さくら", partnerName: "", fullName: "テスト", surfaces: [:])])
        let first = try ShioriMessageParser.parseResponse(session.request(message))
        #expect((Int(first.value ?? "") ?? -1) > 0)
        FMOSnapshot.current = ""
        let last = try ShioriMessageParser.parseResponse(session.request(message))
        #expect(last.value == "-1")
    }
}
