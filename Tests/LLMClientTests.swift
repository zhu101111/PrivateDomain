import XCTest
@testable import PrivateDomain

final class LLMClientTests: XCTestCase {
    func testExactBaseCanBeCompletedBeforeTestingAndSaving() throws {
        for address in ["https://api-cn.sfapi.de", "https://api-cn.sfapi.de/v1/"] {
            var c = APIConnection(name: "relay", baseURL: address, modelName: "deepseek-v4.1-flash-1214")
            c.exactChatEndpoint = true
            XCTAssertThrowsError(try c.modelsURL())
            let endpoint = try XCTUnwrap(c.suggestedChatEndpoint)
            XCTAssertEqual(try c.chatURL().absoluteString, address)
            XCTAssertEqual(endpoint.absoluteString, "https://api-cn.sfapi.de/v1/chat/completions")
            c.baseURL = endpoint.absoluteString
            let saved = try JSONDecoder().decode(APIConnection.self, from: JSONEncoder().encode(c))
            XCTAssertNil(saved.suggestedChatEndpoint)
            XCTAssertEqual(try saved.modelsURL().path, "/v1/models")
            for stream in [false, true] {
                let request = try LLMClient.buildRequest(
                    connection: saved, preset: ChatPreset(name: "Ping"), messages: [],
                    stream: stream, imageBase64Lookup: { _ in nil }
                )
                XCTAssertEqual(request.url, endpoint)
                let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
                XCTAssertEqual(body["model"] as? String, "deepseek-v4.1-flash-1214")
            }
            XCTAssertEqual(try StudioResearch.request(saved, model: saved.modelName, prompt: "test").url, endpoint)
        }
    }

    func testEndpointSuggestionRespectsProviderProtocolPrefixAndQuery() throws {
        var c = APIConnection(name: "relay", baseURL: "https://example.org/gateway/v1/?version=a%2Bb", openAIProtocol: .responses)
        XCTAssertNil(c.suggestedChatEndpoint)
        c.exactChatEndpoint = true
        XCTAssertEqual(c.suggestedChatEndpoint?.absoluteString, "https://example.org/gateway/v1/responses?version=a%2Bb")
        c.baseURL = "https://example.org/v1/models"
        XCTAssertEqual(c.suggestedChatEndpoint?.path, "/v1/responses")
        c.provider = .anthropicClaude
        XCTAssertNil(c.suggestedChatEndpoint)
    }

    func testNoSuggestionForCustomEndpointsOrInvalidAddresses() throws {
        var c = APIConnection(name: "custom")
        c.exactChatEndpoint = true
        for path in ["/run/?version=2", "/v1/chat/completions/", "/responses", "/v1/responses?version=1"] {
            c.baseURL = "https://example.org" + path
            XCTAssertNil(c.suggestedChatEndpoint)
            XCTAssertEqual(try c.chatURL().absoluteString, c.baseURL)
        }
        for invalid in ["file:///v1", "https://user@host/v1", "https://example.org/v1#frag"] {
            c.baseURL = invalid
            XCTAssertNil(c.suggestedChatEndpoint)
        }
    }

    func testWebPageWithSuccessfulHTTPStatusIsNotAnEmptyModelReply() throws {
        let url = try XCTUnwrap(URL(string: "https://example.org/v1"))
        let ok = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
        let missing = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil))
        for page in ["<!doctype html>", "\u{feff}  <HTML lang=\"zh-CN\">", "<!--login--><html>"] {
            let bytes = Data(page.utf8)
            XCTAssertThrowsError(try LLMClient.validateHTTP(ok, data: bytes)) { error in
                guard case LLMClientError.webPage = error else { return XCTFail("Expected website diagnostic") }
                XCTAssertTrue(error.localizedDescription.contains("网页"))
            }
            XCTAssertThrowsError(try LLMClient.checkFirstLine(page))
            XCTAssertThrowsError(try LLMClient.validateHTTP(missing, data: bytes)) { error in
                guard case LLMClientError.httpError(404, _) = error else { return XCTFail("Preserve route status") }
            }
        }
        let json = #"{"choices":[{"message":{"content":"<html>card</html>"}}]}"#
        XCTAssertNoThrow(try LLMClient.validateHTTP(ok, data: Data(json.utf8)))
        XCTAssertNoThrow(try LLMClient.checkFirstLine("data: " + json))
        XCTAssertEqual(LLMClient.parseSingleJSONResponse(Data(json.utf8), provider: .openAICompatible)?.contentDelta, "<html>card</html>")
    }

    func testOpenAIChatContentPartsAndNestedRelayEnvelope() throws {
        let parts = #"{"choices":[{"message":{"content":[{"type":"text","text":"第一段"},{"type":"text","text":"第二段"}],"reasoning_content":"分析"}}]}"#
        let parsed = try XCTUnwrap(LLMClient.parseSingleJSONResponse(Data(parts.utf8), provider: .openAICompatible))
        XCTAssertEqual(parsed.contentDelta, "第一段第二段")
        XCTAssertEqual(parsed.reasoningDelta, "分析")

        let nested = #"{"data":{"result":{"choices":[{"message":{"content":"中转回复"}}]}}}"#
        let nestedParsed = try XCTUnwrap(LLMClient.parseSingleJSONResponse(Data(nested.utf8), provider: .openAICompatible))
        XCTAssertEqual(nestedParsed.contentDelta, "中转回复")
    }

    func testOpenAIResponsesResponseAndStreamEvents() throws {
        let response = #"{"output_text":"Responses 回复","output":[{"type":"message","content":[{"type":"output_text","text":"Responses 回复"}]}]}"#
        let parsed = try XCTUnwrap(LLMClient.parseSingleJSONResponse(Data(response.utf8), provider: .openAICompatible))
        XCTAssertEqual(parsed.contentDelta, "Responses 回复")

        let delta = try XCTUnwrap(LLMClient.parseSSEPayload(#"{"type":"response.output_text.delta","delta":"流式"}"#, provider: .openAICompatible))
        XCTAssertEqual(delta.contentDelta, "流式")
        XCTAssertEqual(delta.reasoningDelta, "")

        let thought = try XCTUnwrap(LLMClient.parseSSEPayload(#"{"type":"response.reasoning_summary_text.delta","delta":"思考"}"#, provider: .openAICompatible))
        XCTAssertEqual(thought.contentDelta, "")
        XCTAssertEqual(thought.reasoningDelta, "思考")
        XCTAssertNil(LLMClient.parseSSEPayload(#"{"type":"response.output_text.done","text":"流式"}"#, provider: .openAICompatible))
    }

    func testResponsesRequestAndModelCatalogURLs() throws {
        var connection = APIConnection(
            name: "relay",
            baseURL: "https://api.sfapi.de/v1",
            openAIProtocol: .responses,
            apiKey: "fixture",
            modelName: "gpt-6.2-sol"
        )
        let request = try LLMClient.buildRequest(
            connection: connection,
            preset: ChatPreset(name: "fixture"),
            messages: [AssembledPromptMessage(role: .user, content: "你好")],
            stream: false,
            imageBase64Lookup: { _ in nil }
        )
        XCTAssertEqual(request.url?.absoluteString, "https://api.sfapi.de/v1/responses")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        XCTAssertNotNil(json["input"])
        XCTAssertNil(json["messages"])
        XCTAssertEqual(json["max_output_tokens"] as? Int, 8192)
        XCTAssertEqual(try connection.modelsURL().absoluteString, "https://api.sfapi.de/v1/models")

        connection.baseURL = "https://api.sfapi.de/v1/responses"
        connection.exactChatEndpoint = true
        XCTAssertEqual(try connection.responsesURL().absoluteString, "https://api.sfapi.de/v1/responses")
        XCTAssertEqual(try connection.modelsURL().absoluteString, "https://api.sfapi.de/v1/models")
        let saved = try JSONDecoder().decode(APIConnection.self, from: JSONEncoder().encode(connection))
        XCTAssertEqual(saved.openAIProtocol, .responses)

        connection.exactChatEndpoint = false
        connection.baseURL = "https://api.sfapi.de"
        XCTAssertEqual(connection.v1BaseURL, "https://api.sfapi.de/v1")
    }

    func testPlainJSONStringResponseIsUsable() throws {
        for text in ["直接文本", "第一行\n\"引号\"和\\路径", " token "] {
            let data = try JSONEncoder().encode(text)
            let parsed = try XCTUnwrap(LLMClient.parseSingleJSONResponse(data, provider: .openAICompatible))
            XCTAssertEqual(parsed.contentDelta, text)
            XCTAssertEqual(LLMClient.parseSSEPayload(String(decoding: data, as: UTF8.self), provider: .openAICompatible)?.contentDelta, text)
        }
        XCTAssertEqual(LLMClient.parseSingleJSONResponse(Data("未包装的文本".utf8), provider: .openAICompatible)?.contentDelta, "未包装的文本")
    }

    func testNestedRelayNullContentUsesTextAndPreservesFinishReason() throws {
        let raw = #"{"data":{"choices":[{"message":{"content":null,"text":"回答","reasoning_content":"想法"},"finish_reason":"stop"}]}}"#
        let parsed = try XCTUnwrap(LLMClient.parseSSEPayload(raw, provider: .openAICompatible))
        XCTAssertEqual(parsed.contentDelta, "回答")
        XCTAssertEqual(parsed.reasoningDelta, "想法")
        XCTAssertEqual(parsed.finishReason, "stop")
        XCTAssertEqual(LLMClient.parseSingleJSONResponse(Data(#"{"answer":"备用字段"}"#.utf8), provider: .openAICompatible)?.contentDelta, "备用字段")
    }

    func testNonStreamingRequestReceivingEventStream() throws {
        let raw = """
        event: response.output_text.delta
        data: {"type":"response.output_text.delta","delta":"你好"}
        data: {"type":"response.output_text.delta","delta":" 世界"}
        data: {"type":"response.output_text.done","text":"你好 世界"}
        data: [DONE]
        """
        XCTAssertEqual(LLMClient.parseSingleJSONResponse(Data(raw.utf8), provider: .openAICompatible)?.contentDelta, "你好 世界")
        XCTAssertNil(LLMClient.parseSSEPayload(#"{"type":"response.reasoning_summary_text.done","text":"重复"}"#, provider: .openAICompatible))
    }

    func testInvalidRelayPayloadDoesNotCountAsReply() {
        for text in ["null", "<html>login</html>", "{", "[DONE]", #"{"error":{"message":"denied"},"text":"fail"}"#] {
            XCTAssertNil(LLMClient.parseSingleJSONResponse(Data(text.utf8), provider: .openAICompatible))
        }
    }

    func testAutomaticRouteSelectionAndExplicitEndpoint() async throws {
        var connection = APIConnection(name: "relay", baseURL: "https://relay.example.org")
        var paths: [String] = []
        let path = try await LLMClient.withEndpointFallback(connection) { candidate -> String in
            let url = try candidate.inferredOpenAIProtocol == .responses ? candidate.responsesURL() : candidate.chatURL()
            paths.append(url.path)
            if url.path != "/v1/responses" { throw LLMClientError.httpError(404, "") }
            return url.path
        }
        XCTAssertEqual(path, "/v1/responses")
        XCTAssertEqual(paths, ["/chat/completions", "/v1/chat/completions", "/responses", "/v1/responses"])
        connection.baseURL = "https://relay.example.org/v1/responses/?foo=1"
        connection.exactChatEndpoint = true
        XCTAssertEqual(connection.inferredOpenAIProtocol, .responses)
        XCTAssertEqual(try connection.responsesURL().absoluteString, connection.baseURL)
    }

    func testFallbackStopsAfterAuthOrQuotaError() async throws {
        let connection = APIConnection(name: "relay", baseURL: "https://relay.example.org")
        for code in [401, 403, 429] {
            var attempts = 0
            do {
                try await LLMClient.withEndpointFallback(connection) { _ -> Void in
                    attempts += 1
                    throw LLMClientError.httpError(attempts == 1 ? 404 : code, "")
                }
                XCTFail("Expected HTTP error")
            } catch LLMClientError.httpError(let status, _) {
                XCTAssertEqual(status, code)
                XCTAssertEqual(attempts, 2)
            }
        }
    }

    func testModelListAcceptsCommonRelayFieldNames() {
        let raw = Data(#"{"result":{"items":[{"name":"alpha"},{"model_name":" beta "},"alpha",{"title":"gamma"}]}}"#.utf8)
        XCTAssertEqual(LLMClient.parseModelIDs(raw), ["alpha", "beta", "gamma"])
    }
}
