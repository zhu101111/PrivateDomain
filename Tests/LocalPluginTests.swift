import XCTest
@testable import PrivateDomain

final class LocalPluginTests: XCTestCase {
    @MainActor func testPluginHooks() async throws {
        var plugin = LocalPlugin(name: "demo", code: LocalPlugin.sample)
        let off = try await PluginRunner().run(plugin, hook: .tool, text: "你好")
        XCTAssertNil(off)
        plugin.enabled = true
        let output = try await PluginRunner().run(plugin, hook: .tool, text: "你好</script>")
        XCTAssertEqual(output, "（你好</script>）")
        let sent = try await PluginRunner().run(plugin, hook: .beforeSend, text: " hello ")
        XCTAssertEqual(sent, "hello")
        let status = try await PluginRunner().run(plugin, hook: .status, text: "你好", speaker: "甲")
        XCTAssertEqual(status, "甲 · 2 字")
    }

    @MainActor func testScriptFailureAndTimeout() async {
        for body in ["throw Error('bad')", "while(true){}"] {
            let plugin = LocalPlugin(name: "test", code: "function tool(){ \(body) }", enabled: true)
            do {
                _ = try await PluginRunner().run(plugin, hook: .tool, text: "")
                XCTFail("Expected failure")
            } catch {
                XCTAssertTrue(error is PluginFailure)
                XCTAssertTrue(error.localizedDescription.contains(body.hasPrefix("throw") ? "bad" : "执行超时"))
            }
        }
    }
}
