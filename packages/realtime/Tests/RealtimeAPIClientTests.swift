import Foundation
import Testing
@testable import UtataneRealtime

@Test func `normalizes OpenAI and compatible call URLs`() throws {
    #expect(try RealtimeCallRequestBuilder.callsURL(baseURL: #require(URL(string: "https://api.openai.com"))).absoluteString == "https://api.openai.com/v1/realtime/calls")
    #expect(try RealtimeCallRequestBuilder.callsURL(baseURL: #require(URL(string: "https://example.test/v1"))).absoluteString == "https://example.test/v1/realtime/calls")
    #expect(try RealtimeCallRequestBuilder.callsURL(baseURL: #require(URL(string: "https://example.test/v1/realtime/calls"))).absoluteString == "https://example.test/v1/realtime/calls")
}

@Test func `builds OpenAI-compatible multipart call`() throws {
    let request = try RealtimeCallRequestBuilder.make(
        baseURL: #require(URL(string: "https://example.test")),
        model: "model",
        voice: "character",
        offerSDP: "v=0\r\n",
        boundary: "test-boundary"
    )
    let body = String(decoding: request.body, as: UTF8.self)
    #expect(request.contentType == "multipart/form-data; boundary=test-boundary")
    #expect(body.contains("name=\"sdp\""))
    #expect(body.contains("v=0\r\n"))
    #expect(body.contains("name=\"session\""))
    #expect(body.contains("\"model\":\"model\""))
    #expect(body.contains("\"voice\":\"character\""))
    #expect(body.hasSuffix("--test-boundary--\r\n"))
}

@Test func `uses the endpoint default voice and sends an optional speaking style`() throws {
    let url = try #require(RealtimeAPIConfiguration.resolveBaseURL(
        " https://EXAMPLE.test:443/v1/ ", provider: .openAICompatible
    ))
    let request = try RealtimeCallRequestBuilder.make(
        baseURL: url,
        model: "model",
        voice: "",
        offerSDP: "v=0\r\n",
        instructions: "日本語で話す。",
        boundary: "test-boundary"
    )
    #expect(request.url.absoluteString == "https://example.test/v1/realtime/calls")
    let body = String(decoding: request.body, as: UTF8.self)
    #expect(body.contains(#""instructions":"日本語で話す。""#))
    #expect(!body.contains(#""audio""#))
    #expect(RealtimeAPIConfiguration.resolveBaseURL("https://user@example.test", provider: .openAICompatible) == nil)
}

@Test func `uses the Location call ID for hangup even if a separate session ID exists`() async throws {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [RealtimeFixtureProtocol.self]
    let session = URLSession(configuration: configuration)
    defer { session.invalidateAndCancel() }
    let client = try RealtimeAPIClient(
        configuration: RealtimeAPIConfiguration(
            provider: .openAICompatible,
            baseURL: #require(URL(string: "https://example.test/v1")),
            model: "model",
            voice: "",
            apiKey: "fixture-key"
        ),
        session: session
    )

    let call = try await client.createCall(offerSDP: "v=0\r\n")
    #expect(call.answerSDP == "v=0\r\n")
    #expect(call.id == "rtc_fixture")
    try await client.hangup(callID: #require(call.id))
}

@Test func `accumulates transcript deltas and finalizes with done text`() throws {
    var interpreter = RealtimeEventInterpreter()

    let started = try interpreter.handle(data: Data(#"{"type":"response.created"}"#.utf8))
    #expect(started.expression == .thinking)

    let first = try interpreter.handle(data: Data(#"{"type":"response.output_audio_transcript.delta","response_id":"r1","item_id":"i1","delta":"こん"}"#.utf8))
    #expect(first.transcript == RealtimeTranscriptUpdate(text: "こん", phase: .partial))
    #expect(first.expression == .speaking)

    let second = try interpreter.handle(data: Data(#"{"type":"response.output_audio_transcript.delta","response_id":"r1","item_id":"i1","delta":"にちは"}"#.utf8))
    #expect(second.transcript == RealtimeTranscriptUpdate(text: "こんにちは", phase: .partial))

    let done = try interpreter.handle(data: Data(#"{"type":"response.output_audio_transcript.done","response_id":"r1","item_id":"i1","transcript":"こんにちは。"}"#.utf8))
    #expect(done.transcript == RealtimeTranscriptUpdate(text: "こんにちは。", phase: .final))
    #expect(done.expression == .restore)
}

@Test func `supports compatible transcript fields and resets between segments`() throws {
    var interpreter = RealtimeEventInterpreter()

    let first = try interpreter.handle(data: Data(#"{"type":"response.audio_transcript.delta","segment_id":"a","text":"A"}"#.utf8))
    #expect(first.transcript?.text == "A")

    let next = try interpreter.handle(data: Data(#"{"type":"response.audio_transcript.delta","segment_id":"b","text":"B"}"#.utf8))
    #expect(next.transcript?.text == "B")

    let done = try interpreter.handle(data: Data(#"{"type":"response.audio_transcript.done","segment_id":"b"}"#.utf8))
    #expect(done.transcript?.text == "B")
    #expect(done.transcript?.phase == .final)
}

@Test func `accumulates user input transcription`() throws {
    var interpreter = RealtimeEventInterpreter()
    let partial = try interpreter.handle(data: Data(#"{"type":"conversation.item.input_audio_transcription.delta","item_id":"u1","delta":"テスト"}"#.utf8))
    #expect(partial.transcript == RealtimeTranscriptUpdate(text: "テスト", phase: .partial, role: .user))
    _ = try interpreter.handle(data: Data(#"{"type":"response.created"}"#.utf8))
    let more = try interpreter.handle(data: Data(#"{"type":"conversation.item.input_audio_transcription.delta","item_id":"u1","delta":"です"}"#.utf8))
    #expect(more.transcript?.text == "テストです")
    let done = try interpreter.handle(data: Data(#"{"type":"conversation.item.input_audio_transcription.completed","item_id":"u1","transcript":"テストです"}"#.utf8))
    #expect(done.transcript == RealtimeTranscriptUpdate(text: "テストです", phase: .final, role: .user))
}

@Test func `keeps continuous partial and final captions on the recent text`() throws {
    var interpreter = RealtimeEventInterpreter()
    let first = "最初の返事。" + String(repeating: "前の発言です。", count: 18)
    let second = "いま話している内容。"
    func event(_ fields: [String: String]) throws -> Data {
        try JSONEncoder().encode(fields)
    }
    _ = try interpreter.handle(data: event(["type": "response.output_audio_transcript.delta", "delta": first]))
    let partial = try interpreter.handle(data: event(["type": "response.output_audio_transcript.delta", "delta": second]))
    let final = try interpreter.handle(data: event(["type": "response.output_audio_transcript.done", "transcript": first + second]))
    let caption = try #require(partial.transcript?.caption)
    #expect(caption.count <= 100)
    #expect(caption.hasSuffix(second))
    #expect(!caption.contains("最初の返事"))
    #expect(caption == final.transcript?.caption)
}

@Test func `loads only ghost-declared realtime expression surfaces`() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try Data(#"{"version":1,"expressions":{"thinking":9,"speaking":0}}"#.utf8)
        .write(to: directory.appending(path: RealtimeGhostManifestLoader.filename))

    let manifest = try #require(RealtimeGhostManifestLoader.loadIfPresent(masterDirectoryURL: directory))
    #expect(manifest.expressions == [.thinking: 9, .speaking: 0])
    #expect(manifest.expressions[.restore] == nil)
    #expect(manifest.instructions == nil)
}

@Test func `supports a ghost profile with instructions alone`() throws {
    let data = Data(#"{"version":1,"instructions":"相手をお兄と呼ぶ。"}"#.utf8)
    let profile = try JSONDecoder().decode(RealtimeGhostManifest.self, from: data)
    #expect(profile.instructions == "相手をお兄と呼ぶ。")
    #expect(profile.expressions.isEmpty)
    let saved = try JSONEncoder().encode(profile)
    #expect(try JSONDecoder().decode(RealtimeGhostManifest.self, from: saved) == profile)
}

private final class RealtimeFixtureProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "example.test"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url else { return }
        let status: Int
        let headers: [String: String]
        let body: Data
        switch (request.httpMethod, request.value(forHTTPHeaderField: "Authorization"), url.path) {
        case ("POST", "Bearer fixture-key", "/v1/realtime/calls"):
            status = 201
            headers = ["Location": "/v1/realtime/calls/rtc_fixture?other=1", "X-Realtime-Session-ID": "sess_other"]
            body = Data("v=0\r\n".utf8)
        case ("POST", "Bearer fixture-key", "/v1/realtime/calls/rtc_fixture/hangup"):
            status = 204
            headers = [:]
            body = Data()
        default:
            status = 400
            headers = [:]
            body = Data()
        }
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !body.isEmpty {
            client?.urlProtocol(self, didLoad: body)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
