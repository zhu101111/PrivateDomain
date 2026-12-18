import XCTest
@testable import PrivateDomain

final class DeviceTimeContextTests: XCTestCase {
    private let marker = "[设备当前时间]"

    func testMidnightChangesDayWeekdayAndYearAndRespectsOffset() throws {
        let midnight = Date(timeIntervalSince1970: 1_704_067_200) // 2024-01-01 00:00 UTC
        let utc = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let previous = DeviceTimeContext.prompt(at: midnight.addingTimeInterval(-1), timeZone: utc)
        XCTAssertTrue(previous.contains("2023-12-31 星期日 23:59:59 UTC+00:00"), previous)
        let next = DeviceTimeContext.prompt(at: midnight, timeZone: utc)
        XCTAssertTrue(next.contains("2024-01-01 星期一 00:00:00 UTC+00:00"), next)
        let east = try XCTUnwrap(TimeZone(secondsFromGMT: 20_700))
        XCTAssertTrue(DeviceTimeContext.prompt(at: midnight, timeZone: east).contains("2024-01-01 星期一 05:45:00 UTC+05:45"))
        let west = try XCTUnwrap(TimeZone(secondsFromGMT: -28_800))
        XCTAssertTrue(DeviceTimeContext.prompt(at: midnight, timeZone: west).contains("2023-12-31 星期日 16:00:00 UTC-08:00"))
    }

    func testStudioSendsOneCurrentClockWithOrWithoutToolsAndPreset() throws {
        let api = APIConnection(name: "test", baseURL: "https://example.org/v1")
        let history = [SearchTurn(question: "昨天", answer: "上一轮资料", complete: true)]
        for mode in StudioMode.allCases {
            for tools in [false, true] {
                for preset in ["", "自行核对年份"] {
                    let request = try StudioResearch.request(api, model: "test", prompt: "现在几点？",
                                                             deepSeekTools: tools, mode: mode,
                                                             instructions: preset, after: history)
                    let data = try XCTUnwrap(request.httpBody)
                    let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
                    let messages = try XCTUnwrap(json["messages"] as? [[String: String]])
                    XCTAssertEqual(messages.compactMap { $0["role"] }, ["system", "user", "assistant", "user"])
                    let system = try XCTUnwrap(messages.first?["content"])
                    XCTAssertEqual(system.components(separatedBy: marker).count, 2)
                    if !preset.isEmpty { XCTAssertTrue(system.contains(preset)) }
                    XCTAssertFalse(messages.dropFirst().contains { $0["content"]?.contains(marker) == true })
                    XCTAssertEqual(messages[1]["content"], history[0].question)
                    XCTAssertEqual(messages[2]["content"], history[0].answer)
                    if mode == .card && !tools && preset.isEmpty {
                        print("Studio request time:", system.components(separatedBy: marker).last?.split(separator: "\n").first ?? "")
                    }
                }
            }
        }
    }

    func testOldChatsDefaultOffAndSelectionOnlyFollowsOneConversation() throws {
        let old = Data(#"[{"title":"单聊"},{"title":"群聊","isGroupChat":true}]"#.utf8)
        var sessions = try JSONDecoder().decode([ChatSession].self, from: old)
        XCTAssertEqual(sessions.map(\.deviceTimeEnabled), [false, false])
        sessions[1].deviceTimeEnabled = true
        let workspace = TavernWorkspaceData(sessions: sessions)
        let saved = try JSONEncoder().encode(workspace)
        let restored = try JSONDecoder().decode(TavernWorkspaceData.self, from: saved)
        XCTAssertEqual(restored.sessions.map(\.deviceTimeEnabled), [false, true])
        XCTAssertFalse(ChatSession(title: "新群聊", characterIds: [UUID(), UUID()]).deviceTimeEnabled)
    }

    func testRoleTimeIsOptInForEveryProviderAndDoesNotChangeStoredMessages() throws {
        let hero = CharacterCard(name: "星澜", scenario: "故事发生在1901年")
        let preset = ChatPreset(name: "无时间宏", promptBlocks: [])
        let question = ChatMessage(role: .user, senderName: "旅人", content: "现在几点？")
        for group in [false, true] {
            let cast = group ? [hero, CharacterCard(name: "青禾")] : [hero]
            var session = ChatSession(title: "钟楼", characterIds: cast.map(\.id), isGroupChat: group, messages: [question])
            XCTAssertFalse(session.deviceTimeEnabled)
            for enabled in [false, true, false] {
                session.deviceTimeEnabled = enabled
                let projection = ContextProjector.project(session: session, targetCharacter: hero, groupCharacters: cast,
                                                          persona: UserPersona(name: "旅人"), preset: preset, lorebooks: [],
                                                          regexScripts: [], globalVariables: [:], isContinueMode: group)
                XCTAssertFalse(projection.messages.contains { $0.role == .system && $0.content.contains(marker) })
                XCTAssertEqual(session.messages.first?.content, "现在几点？")
                for provider in APIProviderType.allCases {
                    let connection = APIConnection(name: "demo", provider: provider, apiKey: "fixture")
                    let request = try LLMClient.buildRequest(connection: connection, preset: preset,
                                                             messages: projection.messages, stream: true,
                                                             imageBase64Lookup: { _ in nil })
                    let body = String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self)
                    XCTAssertEqual(body.components(separatedBy: marker).count, enabled ? 2 : 1)
                    XCTAssertEqual(body.contains("沿用剧情时间"), enabled)
                }
            }
        }
    }
}
