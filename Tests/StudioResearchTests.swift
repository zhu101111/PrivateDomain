import XCTest
@testable import PrivateDomain

final class StudioResearchTests: XCTestCase {
    private let connection = APIConnection(name: "test", baseURL: "https://example.org", apiKey: "fixture")

    private func answer(_ text: String, host: String? = nil) throws -> Data {
        var message: [String:Any] = ["content":text]
        if let host {
            let source = ["url":"https://\(host)/hero", "title":"Hero", "snippet":"hero in book"]
            let call: [String:Any] = ["kind":"deep_search","status":"completed","sources":[source]]
            message["server_tool_calls"] = [["calls":[call]]]
        }
        return try JSONSerialization.data(withJSONObject: ["choices":[["message":message]]])
    }

    func testNoToolCannotWrite() async throws {
        let fake = try answer(#"{"name":"guess","description":"not verified"}"#)
        let report = try await StudioInvestigator.research(StudioNotebook(query:"hero"), config: connection,
            model:"test", images:[], send:{ _ in fake }, update:{ _,_ in })
        XCTAssertEqual(report.rounds,5)
        XCTAssertTrue(report.sources.isEmpty)
        XCTAssertFalse(report.ready)
        do {
            _ = try await StudioInvestigator.compose(report, config:connection, model:"test", send:{ _ in XCTFail(); return fake })
            XCTFail()
        } catch StudioResearch.Failure.format {}
    }

    func testFollowupUsesEvidenceAndAsksBeforeWriting() async throws {
        var count = 0
        let summary = #"{"name":"hero","work":"book","facts":"origins [1][2]","doubts":"version","confirmed":false,"references":[1,2],"question":"Which edition?","options":["A","B"],"next":"edition"}"#
        let report = try await StudioInvestigator.research(StudioNotebook(query:"hero"), config: connection,
            model:"test", images:[], send:{ req in
                count += 1
                let body = String(decoding:req.httpBody!,as:UTF8.self)
                if count == 1 { return try self.answer("origin",host:"a.example") }
                XCTAssertTrue(body.contains("origin"))
                if count == 2 { return try self.answer("second",host:"b.example") }
                XCTAssertFalse(body.contains("deepseek_web_search"))
                return try self.answer(summary)
            }, update:{ _,_ in })
        XCTAssertEqual(count,3)
        XCTAssertFalse(report.ready)
        XCTAssertEqual(report.summary?.options, ["A","B"])
        var next = report
        next.advice.append("version A")
        let finished = try await StudioInvestigator.research(next, config:connection, model:"test", images:[], send:{ req in
            let body = String(decoding:req.httpBody!,as:UTF8.self)
            XCTAssertTrue(body.contains("version A"))
            if body.contains("deepseek_web_search") { return try self.answer("version A",host:"c.example") }
            return try self.answer(#"{"name":"hero","work":"book","facts":"A [1][3]","doubts":"","confirmed":true,"references":[1,3],"question":"","options":[],"next":""}"#)
        },update:{ _,_ in })
        XCTAssertTrue(finished.ready)
        let result = try await StudioInvestigator.compose(finished, config: connection, model:"test", send:{ req in
            XCTAssertFalse(String(decoding:req.httpBody!,as:UTF8.self).contains("deepseek_web_search"))
            return try self.answer(#"{"name":"hero","description":"story"}"#)
        })
        XCTAssertEqual(result.pages.count,3)
        XCTAssertEqual(result.description,"story")
    }

    func testDuplicatePagesAndInvalidReferences() throws {
        var b = StudioNotebook()
        XCTAssertEqual(try b.add(answer("a",host:"one.example")),1)
        XCTAssertEqual(try b.add(answer("b",host:"one.example")),0)
        b.summary = .init(name:"hero",work:"work",facts:"facts",doubts:"",confirmed:true,references:[1,2],question:"",options:[],next:"")
        XCTAssertFalse(b.ready)
        _ = try b.add(answer("c",host:"www.one.example"))
        XCTAssertFalse(b.ready)
    }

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

    func testSingleRoundMultiDomainReadyAfterSecondRound() throws {
        var b = StudioNotebook(query: "hero", requireImage: true)
        let msg: [String:Any] = [
            "content": "found",
            "server_tool_calls": [["calls": [["kind": "search", "status": "completed", "sources": [
                ["url": "https://a.example/hero"],
                ["url": "https://b.example/2", "summary": "bio"]
            ]]]]]
        ]
        let first = try JSONSerialization.data(withJSONObject: ["choices": [["message": msg]]])
        XCTAssertEqual(try b.add(first), 2)
        XCTAssertEqual(try b.add(answer("dup", host: "a.example")), 0)
        b.summary = .init(name: "hero", work: "book", facts: "facts [1][2]", doubts: "", confirmed: true, references: [1, 2], question: "", options: [], next: "")
        XCTAssertTrue(b.ready)
    }

    func testForceComposeAndStreamLengthFinishReason() async throws {
        var stream = StudioStream()
        _ = try stream.accept(["choices": [["delta": ["content": #"{"name":"hero","description":"story"}"#], "finish_reason": "length"]]])
        let data = try stream.finish()
        var b = StudioNotebook(query: "hero")
        _ = try b.add(answer("partial", host: "a.example"))
        b.summary = .init(name: "hero", work: "book", facts: "partial [1]", doubts: "need more", confirmed: false, references: [1], question: "Confirm?", options: ["Yes", "No"], next: "more")
        XCTAssertFalse(b.ready)
        let card = try await StudioInvestigator.compose(b, config: connection, model: "test", force: true, send: { _ in data })
        XCTAssertEqual(card.name, "hero")
        XCTAssertEqual(card.description, "story")
    }

    func testContextAllowsRealPersonResearch() {
        let b = StudioNotebook(query: "达芬奇")
        XCTAssertFalse(b.context.contains("不识别现实人物"))
        XCTAssertTrue(b.context.contains("支持虚构角色与现实人物"))
    }
}
