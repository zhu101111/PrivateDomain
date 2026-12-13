import XCTest
@testable import PrivateDomain

final class StudioTests: XCTestCase {
    func testStudioEnvelope() throws {
        let item = StudioItem(name: "角色.png", ext: "png", bytes: 1024, thumb: nil)
        XCTAssertTrue(try JSONDecoder().decode(StudioItem.self, from: JSONEncoder().encode(item)).valid)
        XCTAssertFalse(StudioItem(name: "file", ext: "../json", bytes: 64, thumb: nil).valid)
        XCTAssertFalse(StudioItem(name: "file", ext: "png", bytes: 100_663_297, thumb: nil).valid)
        let file = UUID().uuidString + ".png"
        XCTAssertEqual(StudioBridge.callback(file).flatMap(StudioBridge.incomingName), file)
        XCTAssertNil(StudioBridge.callback("../" + file))
        XCTAssertNil(StudioBridge.callback("a.json"))
        XCTAssertNil(StudioBridge.callback(UUID().uuidString + ".exe"))
        let target = URL(string: "https://i.example.com/image?id=1&token=a%2Bb#part")!
        let wire = try XCTUnwrap(StudioBridge.handoff(target))
        XCTAssertEqual(StudioBridge.target(try XCTUnwrap(URL(string: wire.absoluteString))), target)
    }
    func testSearchLinks() {
        for site in StudioSites.names {
            let url = StudioSites.search(site, "角色 A & B/图")!
            XCTAssertNotNil(StudioItem.web(url.absoluteString))
            XCTAssertFalse(url.absoluteString.contains("& B"))
        }
        XCTAssertNil(StudioItem.web("file:///test.jpg"))
        XCTAssertNil(StudioItem.web("https://127.0.0.1/private"))
        XCTAssertNil(StudioItem.web("https://name:pass@example.org"))
    }
    func testToolSourcesNotDraftURLs() throws {
        let text = #"{"name":"角色","description":"外观","notes":"https://other.example"}"#
        let hit = ["url":"https://www.example.com/work","image_url":"https://images.example.com/p.jpg"]
        let call: [String:Any] = ["kind":"deep_image_search","results":[hit,hit]]
        let message: [String:Any] = ["content":text,"server_tool_calls":[["calls":[call]]]]
        let result = try StudioResearch.decode(JSONSerialization.data(withJSONObject:["choices":[["message":message]]]))
        XCTAssertTrue(result.byImage)
        XCTAssertEqual(result.pages.count,1)
        XCTAssertEqual(result.images.count,1)
        XCTAssertEqual(result.name,"角色")
    }
    func testSameDeviceSnapshot() throws {
        var draft = StudioResearch()
        draft.name = "草稿"
        let value = StudioSnapshot(draft: draft, query: "test", avatar: nil, connection: UUID(), media: [])
        let bytes = try JSONEncoder().encode(value)
        XCTAssertEqual(try JSONDecoder().decode(StudioSnapshot.self, from: bytes).draft.name, draft.name)
        XCTAssertNil(Bundle.main.object(forInfoDictionaryKey: "NSBonjourServices"))
        XCTAssertNil(StudioBridge.incomingName(URL(string: "privatedomain://studio/other/abc.png")!))
    }
    func testMissingIdentityRejected() {
        XCTAssertThrowsError(try StudioResearch.decode(Data("{}".utf8)))
    }
}
