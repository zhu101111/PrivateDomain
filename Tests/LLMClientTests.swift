import XCTest
@testable import PrivateDomain

final class LLMClientTests: XCTestCase {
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
        let parsed = try XCTUnwrap(LLMClient.parseSingleJSONResponse(Data(#""直接文本""#.utf8), provider: .openAICompatible))
        XCTAssertEqual(parsed.contentDelta, "直接文本")
    }

    func testModelListAcceptsCommonRelayFieldNames() {
        let raw = Data(#"{"result":{"items":[{"name":"alpha"},{"model_name":" beta "},"alpha",{"title":"gamma"}]}}"#.utf8)
        XCTAssertEqual(LLMClient.parseModelIDs(raw), ["alpha", "beta", "gamma"])
    }
}
