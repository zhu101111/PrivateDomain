import XCTest
@testable import PrivateDomain

final class ChatHistoryTests: XCTestCase {
    func testSearchUsesCurrentBranchAndSwipeAndHidesInternalContent() async throws {
        let root = ChatMessage(role: .user, senderName: "旅人", content: "去旧港")
        let other = ChatMessage(parentId: root.id, role: .assistant, senderName: "A", content: "另一条路")
        let text = "<think>思考秘密</think>灯塔<thought>内心秘密</thought><UpdateVariable>变量秘密</UpdateVariable>"
        var here = ChatMessage(parentId: root.id, role: .assistant, senderName: "晚晴", content: "",
                               swipes: ["候选秘密", text], currentSwipeIndex: 1, reasoning: "推理秘密")
        here.isBookmarked = true
        let room = ChatSession(title: "测试", characterIds: [], messages: [root, other, here], activeLeafMessageId: here.id)
        XCTAssertEqual(room.activeBranchIndices(), [0, 2])
        let all = try await HistorySearch(query: "", scope: .all).results(in: room)
        XCTAssertEqual(all.hits.map(\.id), [here.id, root.id])
        let hidden = try await HistorySearch(query: "秘密", scope: .all).results(in: room)
        XCTAssertEqual(hidden.count, 0)
        let byName = try await HistorySearch(query: " 晚晴 ", scope: .characters).results(in: room)
        XCTAssertEqual(byName.hits.first?.floor, 2)
        let starred = try await HistorySearch(query: "塔", scope: .saved).results(in: room)
        XCTAssertEqual(starred.hits.map(\.id), [here.id])
        let player = try await HistorySearch(query: "", scope: .player).results(in: room)
        XCTAssertEqual(player.hits.map(\.id), [root.id])
    }

    func testLongTextSnippetAndResultLimit() async throws {
        var room = ChatSession(title: "测试", characterIds: [])
        for _ in 0..<56 {
            room.appendTreeMessage(ChatMessage(role: .assistant, senderName: "A",
                content: String(repeating: "🌧️", count: 100) + "Café 码头"))
        }
        let results = try await HistorySearch(query: "CAFE", scope: .all, limit: 5).results(in: room)
        XCTAssertEqual(results.count, 56)
        XCTAssertEqual(results.hits.count, 5)
        let first = try XCTUnwrap(results.hits.first)
        XCTAssertEqual(first.match, "Café")
        XCTAssertEqual(first.before.count, 19)
        XCTAssertEqual(first.after, " 码头")
        XCTAssertEqual(first.floor, 56)
    }

    func testTenThousandMessageWindowWithOverlapAndBothEdges() {
        var window = ChatWindow()
        XCTAssertEqual(window.range(count: 0), 0..<0)
        XCTAssertEqual(window.range(count: 10_000), 9970..<10_000)
        window.focus(3)
        XCTAssertEqual(window.range(count: 10_000), 0..<30)
        XCTAssertNil(window.page(earlier: true, count: 10_000))
        for _ in 0..<420 {
            let before = window.range(count: 10_000)
            if let anchor = window.page(earlier: false, count: 10_000) {
                let after = window.range(count: 10_000)
                XCTAssertTrue(before.contains(anchor) && after.contains(anchor))
                XCTAssertEqual(after.count, 30)
            }
        }
        XCTAssertEqual(window.range(count: 10_000).upperBound, 10_000)
        XCTAssertEqual(window.page(earlier: true, count: 10_000), 9970)
        XCTAssertEqual(window.range(count: 12), 0..<12)
    }

    func testBookmarksFollowMessageAndRewindWithoutChangingContent() throws {
        let old = try JSONDecoder().decode(ChatMessage.self, from: Data("{}".utf8))
        XCTAssertFalse(old.isBookmarked)
        var room = ChatSession(title: "测试", characterIds: [])
        var saved = ChatMessage(role: .assistant, senderName: "A", content: "灯塔")
        saved.isBookmarked = true
        room.appendTreeMessage(saved)
        let copy = try JSONDecoder().decode(ChatSession.self, from: JSONEncoder().encode(room))
        XCTAssertTrue(try XCTUnwrap(copy.messages.first).isBookmarked)
        XCTAssertEqual(copy.messages.first?.content, "灯塔")
        room.rewindToMessage(targetMessageId: saved.id)
        XCTAssertTrue(room.messages.isEmpty)
    }
}
