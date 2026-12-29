import XCTest
@testable import PrivateDomain

final class StudioResearchTests: XCTestCase {
    private let connection = APIConnection(name: "test", baseURL: "https://api.deepseek.com", apiKey: "fixture")

    func testLiveSearchEvents() throws {
        var stream = StudioStream()
        let call: [String:Any] = ["action":["queries":["a query"]],"kind":"search","sources":[["url":"https://example.org/hero","title":"Hero"]]]
        let started: [String:Any] = ["type":"call_started","call":call]
        let done: [String:Any] = ["type":"call_completed","call":call]
        XCTAssertTrue(try stream.accept(["choices":[["server_tool_event":started]]])?.contains("a query") == true)
        XCTAssertTrue(try stream.accept(["choices":[["server_tool_event":done]]])?.contains("example.org") == true)
        XCTAssertThrowsError(try stream.finish())
        _ = try stream.accept(["choices":[["delta":["content":"result"],"finish_reason":"stop"]]])
        let decoded = try StudioResearch.unpack(stream.finish())
        XCTAssertEqual(decoded.0,"result")
        XCTAssertTrue(decoded.1.searched)
        XCTAssertEqual(decoded.2.count,1)
    }

    func testLiveStreamAcceptsContentPartsFromRelay() throws {
        var stream = StudioStream()
        _ = try stream.accept(["choices":[["delta":["content":[["type":"text","text":"中转"],["type":"text","text":"回复"]]]]]])
        _ = try stream.accept(["choices":[["delta":["content":"","reasoning_content":"","role":"assistant"],"finish_reason":"stop"]]])
        let decoded = try StudioResearch.unpack(stream.finish())
        XCTAssertEqual(decoded.0, "中转回复")
    }

    func testStandaloneQuery() throws {
        let request = try StudioResearch.request(connection, model: "test", prompt: "今天的天气")
        let body = try XCTUnwrap(request.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual((json["tools"] as? [[String: String]])?.first?["type"], "deepseek_web_search")
        let messages = try XCTUnwrap(json["messages"] as? [[String: String]])
        XCTAssertEqual(messages.count, 2)
        XCTAssertEqual(messages.first?["role"], "system")
        XCTAssertTrue(messages.first?["content"]?.contains("[设备当前时间]") == true)
        XCTAssertEqual(messages.last?["content"], "请联网搜索，直接回答。\n今天的天气")
        XCTAssertNil(StudioItem.web("file:///private"))
    }

    func testStudioResponsesStreamAndStandaloneString() throws {
        var stream = StudioStream()
        _ = try stream.accept(["type": "response.output_text.delta", "delta": "正文"])
        _ = try stream.accept(["type": "response.output_text.done", "text": "正文"])
        _ = try stream.accept(["type": "response.completed", "response": ["output_text": "正文"]])
        XCTAssertEqual(try StudioResearch.unpack(stream.finish()).0, "正文")
        XCTAssertEqual(try StudioResearch.unpack(JSONEncoder().encode("直接回答")).0, "直接回答")
    }

    func testOfficialLegacyModelsAndMode() throws {
        for (name, mode) in [("deepseek-chat", "disabled"), ("deepseek-reasoner", "enabled")] {
            var c = connection
            c.modelName = name
            let req = try LLMClient.buildRequest(connection: c, preset: ChatPreset(name: "fixture"), messages: [], stream: false, imageBase64Lookup: { _ in nil })
            XCTAssertEqual(req.url?.absoluteString, "https://api.deepseek.com/chat/completions")
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(req.httpBody)) as? [String: Any])
            XCTAssertEqual(json["model"] as? String, "deepseek-flash")
            XCTAssertEqual((json["thinking"] as? [String:String])?["type"], mode)
            XCTAssertEqual(c.modelName, name)
            XCTAssertEqual(c.resolvedModel("deepseek-v4-pro"), "deepseek-v4-pro")
        }
    }

    func testCustomEndpointAndGenericReply() throws {
        var c = APIConnection(name: "proxy", baseURL: "https://proxy.example.org/run/?version=2", modelName: "deepseek-chat")
        c.exactChatEndpoint = true
        let saved = try JSONDecoder().decode(APIConnection.self, from: JSONEncoder().encode(c))
        XCTAssertTrue(saved.exactChatEndpoint)
        let req = try StudioResearch.request(saved, model: saved.modelName, prompt: "天气")
        XCTAssertEqual(req.url?.absoluteString, c.baseURL)
        XCTAssertThrowsError(try saved.chatURL(models: true))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(req.httpBody)) as? [String: Any])
        XCTAssertEqual(json["model"] as? String, "deepseek-chat")
        XCTAssertNil(json["tools"])
        XCTAssertNil(json["thinking"])
        let reply = try StudioResearch.unpack(Data(#"{"choices":[{"message":{"content":"普通回答"}}]}"#.utf8))
        XCTAssertFalse(reply.1.searched)
        let optIn = try StudioResearch.request(saved, model: "custom", prompt: "天气", deepSeekTools: true)
        XCTAssertTrue(String(decoding: try XCTUnwrap(optIn.httpBody), as: UTF8.self).contains("deepseek_web_search"))
    }

    func testLegacyConnectionAndEndpointRules() throws {
        var c = try JSONDecoder().decode(APIConnection.self, from: Data(#"{"baseURL":"https://example.org/v1/chat/completions/?version=2"}"#.utf8))
        XCTAssertFalse(c.exactChatEndpoint)
        XCTAssertEqual(try c.chatURL().absoluteString, "https://example.org/v1/chat/completions?version=2")
        XCTAssertEqual(try c.chatURL(models: true).absoluteString, "https://example.org/v1/models?version=2")
        for bad in ["file:///tmp/a","https://me:secret@example.org","https://example.org/#frag","http://api.deepseek.com"] {
            c.baseURL = bad
            XCTAssertThrowsError(try c.chatURL())
        }
    }

    func testSearchUsageAndCitations() throws {
        let reply = try StudioResearch.unpack(Data(#"{"choices":[{"message":{"content":"result","annotations":[{"url_citation":{"url":"https://example.org/article"}}]}}],"usage":{"server_tool_use":{"tool_fetch":1}}}"#.utf8))
        XCTAssertTrue(reply.1.searched)
        XCTAssertEqual(reply.1.pages.first?.host, "example.org")
    }
}

final class SearchTurnTests: XCTestCase {
    func testSearchContextOmitsUnfinishedAndOlderTurns() {
        let turns = (1...5).map { SearchTurn(id: UUID(), question: "问题\($0)", answer: "回答\($0)", complete: $0 != 5) }
        let messages = StudioResearch.messages("追问", mode: .search, instructions: "", after: turns)
        XCTAssertEqual(messages.compactMap { $0["role"] }, ["system", "user", "assistant", "user", "assistant", "user", "assistant", "user"])
        let text = messages.compactMap { $0["content"] }.joined(separator: "\n")
        XCTAssertFalse(text.contains("问题1"))
        XCTAssertFalse(text.contains("问题5"))
        XCTAssertTrue(text.contains("回答2"))
        XCTAssertTrue(text.contains("回答4"))
        XCTAssertTrue(text.hasSuffix("追问"))
    }
}
