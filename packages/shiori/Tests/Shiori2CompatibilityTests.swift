import Foundation
import Testing
import UtataneCore
@testable import UtataneShiori

private typealias Legacy = Shiori2Compatibility
private func converted(_ id: String, _ refs: [String] = [], minor: Int = 6) throws -> ShioriRequest {
    let event = GhostEvent.shiori(id: id, references: Dictionary(uniqueKeysWithValues: refs.enumerated().map { ($0.offset, $0.element) }))
    let request = try #require(Legacy.convert(GhostEventShioriAdapter().request(for: event), minor: minor))
    #expect(request.headers["SecurityLevel"] == "local")
    #expect(try ShioriMessageParser.parseRequest(request.serialized()) == request)
    return request
}

@Test func `legacy version and resources`() throws {
    #expect(Legacy.versionRequest(charset: "Shift_JIS").serialized().hasPrefix("GET Version SHIORI/2.0\r\n"))
    #expect(Legacy.Mode(declaration: nil) == .automatic)
    #expect(Legacy.Mode(declaration: "SHIORI/2.3") == .legacy(3))
    #expect(Legacy.Mode(declaration: "3.0") == .modern)
    #expect(try converted("word", ["\\ms"], minor: 0).headers["Type"] == "\\ms")
    #expect(try converted("status", minor: 0).method == "GET Status")
    #expect(try converted("OnCommunicate", ["user", "質問"], minor: 0).headers["Sentence"] == "質問")
    for id in ["username", "homeurl", "sakura.recommendsites"] {
        let req = try converted(id)
        #expect(req.version == "SHIORI/2.5" && req.id == id)
        let reply = try ShioriMessageParser.parseResponse("SHIORI/2.5 200 OK\r\nString: a\u{1}b\u{2}\r\n\r\n")
        #expect(Legacy.Result(reply, for: req)?.value == "a\u{1}b\u{2}")
    }
    #expect(try converted("OnTranslate", ["原文"]).serialized().hasPrefix("TRANSLATE Sentence SHIORI/2.6"))
}

@Test func `legacy events and communication`() throws {
    let req = try converted("OnAITalk", (0 ... 10).map(String.init))
    #expect(req.version == "SHIORI/2.2" && req.reference(7) == "7" && req.reference(8) == nil)
    #expect(req.headers["Event"] == "OnRandomTalk")
    #expect(try converted("ownerghostname", ["私"]).headers["Ghost"] == "私")
    let names = ["A\u{1}1\u{1}2", "B\u{1}3\u{1}4"]
    #expect(try converted("otherghostname", names).headers.values(named: "GhostEx") == names)
    let source = GhostEventShioriAdapter().request(for: .shiori(id: "OnCommunicate", references: [0: "A", 1: "Hi", 2: "ext"]))
    let comm = try #require(Legacy.convert(source, minor: 3, surfaces: ["A": "1,2"], conversation: .init(age: 4, external: true)))
    #expect(comm.headers["Age"] == "4" && comm.headers["Surface"] == "1,2" && comm.headers["Sender"] == "A")
    #expect(comm.headers["SecurityLevel"] == "external" && comm.reference(0) == "ext")
    let reply = try ShioriMessageParser.parseResponse("SHIORI/2.3 200 OK\r\nTo: A\r\nAge: 5\r\nBalloonOffset: 1,-2\u{1}3,4\r\nSentence: Hi\r\n\r\n")
    let result = try #require(Legacy.Result(reply, for: comm))
    #expect(result.age == 5 && result.destination == "A" && result.offsets == [0: [1, -2], 1: [3, 4]])
    for code in [204, 310] {
        let empty = try #require(Legacy.Result(.init(statusCode: code, reasonPhrase: "", headers: reply.headers), for: req))
        #expect(empty.value == nil && empty.destination == nil)
    }
    let text = "①髙\u{1}あ\u{2}"
    let bytes = try #require(LegacyTextDecoder.encode(text, charset: "CP932"))
    #expect(LegacyTextDecoder.decode(bytes, strictlyUsing: "CP932") == text)
}

@Test func `legacy teach`() throws {
    let request = try converted("OnTeach", ["word", "hint"])
    #expect(request.method == "TEACH" && request.headers["Word"] == "word" && request.reference(0) == "hint")
    for (code, action) in [(311, Legacy.Result.Teach.more), (312, .advice), (200, .accepted)] {
        #expect(Legacy.Result(.init(statusCode: code, reasonPhrase: ""), for: request)?.teach == action)
    }
}

@Test func `protocol selection uses real request failures`() {
    var mode = Legacy.Mode(declaration: nil)
    for (version, code) in [("SHIORI/2.0", 200), ("SHIORI/3.0", 400), ("SHIORI/2.3", 500), ("SHIORI/2.9", 400)] {
        mode.observe(.init(version: version, statusCode: code, reasonPhrase: ""))
        #expect(mode == .automatic)
    }
    let error = ShioriResponse(version: "SHIORI/2.5", statusCode: 400, reasonPhrase: "Bad Request")
    mode.observe(error)
    #expect(mode == .legacy(5))
    mode.observe(.init(version: "SHIORI/2.0", statusCode: 400, reasonPhrase: ""))
    #expect(mode == .legacy(5))
    var explicit = Legacy.Mode(declaration: "3.0")
    explicit.observe(error)
    #expect(explicit == .modern)
}
