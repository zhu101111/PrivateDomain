import XCTest
@testable import PrivateDomain

final class StoryPreviewTests: XCTestCase {
    private func frame(_ raw: String) async -> StoryFrame {
        await StoryFrame.parse(raw, reasoning: "思考", prefix: "", priorReasoning: "", priorThought: "", progress: nil)
    }

    @MainActor func testStopSavesEntireBurstAndCancelsPlayback() async throws {
        let preview = StoryPreview()
        let first = await frame("开始")
        preview.present(first)
        let next = await frame("开始🌊一段完整的剧情文字")
        preview.present(next)
        XCTAssertNotEqual(preview.text, next.display)
        var message = ChatMessage(role: .assistant, senderName: "甲", content: "")
        preview.commit(to: &message)
        XCTAssertEqual(message.content, next.content)
        XCTAssertEqual(message.reasoning, "思考")
        preview.finish()
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(preview.text, "")
        XCTAssertNil(preview.latest)
    }

    @MainActor func testLatestFrameWinsWithoutChangingOtherBubbles() async throws {
        let one = StoryPreview(), two = StoryPreview()
        let initial = await frame("第一行")
        let partial = await frame("第一行文字继续")
        let final = await frame("第一行文字继续\n第二行🌙")
        one.present(initial)
        two.present(initial)
        one.present(partial)
        one.present(final)
        try await Task.sleep(nanoseconds: 250_000_000)
        XCTAssertEqual(one.text, final.display)
        XCTAssertEqual(two.text, initial.display)
    }

    func testLongTextAndStatus() async {
        let prefix = String(repeating: "一段文字和表情🌷\n\n", count: 500)
        let frame = await StoryFrame.parse("正文<update>隐藏更新</update>", reasoning: "", prefix: prefix,
            priorReasoning: "", priorThought: "", progress: AutoContinueProgress(currentRound: 2,
            maxRounds: 4, currentCharacters: 100, targetCharacters: 500))
        XCTAssertFalse(frame.paragraphs.isEmpty)
        XCTAssertEqual((frame.paragraphs + [frame.tail]).joined(separator: "\n"), frame.display)
        XCTAssertFalse(frame.display.contains("隐藏更新"))
        XCTAssertTrue(frame.content.contains("隐藏更新"))
        XCTAssertEqual(frame.progress?.currentCharacters, 102)
    }
}
