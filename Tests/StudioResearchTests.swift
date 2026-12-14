import XCTest
@testable import PrivateDomain

final class StudioResearchTests: XCTestCase {
    private let connection = APIConnection(name: "test", baseURL: "https://example.org", apiKey: "fixture")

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

    func testStandaloneQuery() throws {
        let request = try StudioResearch.request(connection, model: "test", prompt: "今天的天气")
        let body = try XCTUnwrap(request.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual((json["tools"] as? [[String: String]])?.first?["type"], "deepseek_web_search")
        let messages = try XCTUnwrap(json["messages"] as? [[String: String]])
        XCTAssertEqual(messages.count, 1)
        XCTAssertTrue(messages.first?["content"]?.hasSuffix("今天的天气") == true)
        XCTAssertNil(StudioItem.web("file:///private"))
    }
}
