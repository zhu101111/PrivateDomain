import SwiftUI
import UIKit
import WebKit
import XCTest
@testable import PrivateDomain

final class HTMLCardTests: XCTestCase {
    @MainActor func testCachedHeightStillReachesViewAndRapidChangesStayInOrder() {
        let key = UUID().uuidString
        WebViewHeightCache.shared.setHeight(412, forKey: key)
        let coordinator = RichMessageWebView.Coordinator()
        coordinator.cacheKey = key
        var delivered: [CGFloat] = []
        coordinator.onHeightChange = { delivered.append($0) }
        for height: CGFloat in [412, 88, 412, 413, .nan, 0] {
            coordinator.publishHeight(height)
        }
        XCTAssertEqual(delivered, [412, 88, 412, 413])
        XCTAssertEqual(WebViewHeightCache.shared.height(forKey: key), 413)
        coordinator.onHeightChange = nil
        coordinator.publishHeight(25)
        XCTAssertEqual(WebViewHeightCache.shared.height(forKey: key), 413)
    }

    @MainActor private func mount(_ html: String) throws -> (UIWindow, WKWebView) {
        let message = ChatMessage(role: .assistant, senderName: "守塔人",
                                  content: "潮水退了。灯塔和码头之间，露出一条窄窄的石径。",
                                  renderedHTML: html, stateDigest: "石径已露出水面。")
        let bubble = MessageBubbleView(
            preview: .idle, message: message, avatarFileName: nil, theme: .instantPreset,
            isLastAssistant: true, isGenerating: false, isStreaming: false, autoCollapseThinking: true,
            onSwipe: { _ in }, onRegenerate: {}, onContinue: {}, canReplyToUser: false,
            allowPlayerTurn: true, onPlayerTurn: {}, onEdit: {}, onBranch: {}, onDelete: {},
            onPreviewImages: { _, _ in }
        )
        let screen = ScrollView {
            VStack(spacing: 0) {
                bubble.equatable().padding(12)
                Color.clear.frame(height: 1800)
            }
        }.background(Color.white)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = .light
        window.rootViewController = UIHostingController(rootView: screen)
        window.isHidden = false
        window.layoutIfNeeded()

        func findWebView(_ view: UIView) -> WKWebView? {
            if let web = view as? WKWebView { return web }
            for child in view.subviews {
                if let web = findWebView(child) { return web }
            }
            return nil
        }
        return (window, try XCTUnwrap(findWebView(window)))
    }

    @MainActor private func waitForHeight(_ web: WKWebView, _ range: ClosedRange<CGFloat>) async throws {
        for _ in 0..<240 {
            if !web.isLoading && range.contains(web.bounds.height) { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("Card stayed at \(web.bounds.height) pt, expected \(range)")
    }

    @MainActor private func capture(_ window: UIWindow, web: WKWebView, expanded: Bool) async throws {
        // The HTML process can still be presenting the previous frame when UIKit has
        // already resized the view. Wait for a paint after the viewport catches up.
        let height = expanded ? 412 : 324
        _ = try await web.evaluateJavaScript("""
        window.cardPainted = false;
        requestAnimationFrame(() => requestAnimationFrame(() => { window.cardPainted = true; }));
        true
        """)
        var painted = false
        for _ in 0..<100 {
            let ready = try await web.evaluateJavaScript("window.cardPainted && Math.abs(innerHeight - \(height)) <= 1")
            painted = ready as? Bool == true
            if painted { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertTrue(painted, "WebKit did not update its viewport after the native resize")
        let target = expanded ? "note" : "toggle"
        let y = expanded ? 370 : 275
        let visible = try await web.evaluateJavaScript("document.elementFromPoint(innerWidth/2, \(y))?.id || ''")
        XCTAssertEqual(visible as? String, target)
        XCTAssertEqual(web.bounds.height, CGFloat(height), accuracy: 1)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let png = UIGraphicsImageRenderer(bounds: window.bounds, format: format).pngData { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let name = expanded ? "html-card-expanded" : "html-card"
        try png.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("PrivateDomain-UI-\(name).png"))
    }

    @MainActor func testSceneCardAfterScrollingAwayDuringLoad() async throws {
        let html = """
        <div style="background:#112633;color:#ffe1a6;border-radius:12px;overflow:hidden;text-align:center">
          <div style="height:324px;padding:16px">
            <div style="letter-spacing:3px;height:32px">雾港 · 退潮时分</div>
            <svg width="100%" style="height:205px;display:block" viewBox="0 0 280 205" fill="none" stroke="#d9bc82">
              <path fill="#1c3a4b" stroke="#426372" d="M0 94 Q30 70 60 93 T120 94 T180 94 T240 94 L280 84 V205 H0Z"/>
              <path d="M35 94 H93 L82 83 H44Z M51 83 L58 39 H70 L77 83 M53 39 H75 L64 30Z M61 48 H67 V54 H61Z"/>
              <path fill="#eac984" fill-opacity=".13" stroke="none" d="M67 51 L258 5 V65Z"/>
              <path stroke-dasharray="4 5" d="M72 99 Q100 146 147 128 T208 149"/>
              <path d="M190 152 H243 V160 H190Z M197 160 V175 M235 160 V175"/>
              <g fill="#ffe1a6" stroke="none" font-size="13"><text x="28" y="119">灯塔</text><text x="201" y="140">码头</text></g>
            </svg>
            <button id="toggle" style="height:44px;width:100%;border:1px solid #947e58;border-radius:10px;background:#223844;color:#ffe1a6"
            onclick="const note=document.getElementById('note');note.hidden=!note.hidden;this.textContent=note.hidden?'查看路线':'收起路线'">查看路线</button>
          </div>
          <div id="note" hidden style="height:88px;padding:14px;color:#f1f5fa">沿着石径向东走，经过两道浅滩就能到达码头。</div>
        </div>
        """
        let (window, web) = try mount(html)
        defer { window.isHidden = true }
        var parent = web.superview
        while let view = parent, !(view is UIScrollView) { parent = view.superview }
        let scroll = try XCTUnwrap(parent as? UIScrollView)
        let start = scroll.contentOffset
        scroll.setContentOffset(CGPoint(x: 0, y: 1100), animated: false)
        XCTAssertFalse(window.bounds.intersects(web.convert(web.bounds, to: window)))
        try await Task.sleep(nanoseconds: 100_000_000)
        scroll.setContentOffset(start, animated: false)
        try await waitForHeight(web, 323...325)
        let point = web.convert(CGPoint(x: web.bounds.midX, y: 275), to: window)
        let hit = try XCTUnwrap(window.hitTest(point, with: nil))
        XCTAssertTrue(hit.isDescendant(of: web) || hit === web, "The bubble intercepted the button")
        let toggle = "document.elementFromPoint(innerWidth/2, 275).click(); document.getElementById('note').hidden"
        let hidden = try await web.evaluateJavaScript(toggle)
        XCTAssertEqual(hidden as? Bool, false)
        try await waitForHeight(web, 411...413)
        try await capture(window, web: web, expanded: true)
        let closed = try await web.evaluateJavaScript(toggle)
        XCTAssertEqual(closed as? Bool, true)
        try await waitForHeight(web, 323...325)
        try await capture(window, web: web, expanded: false)
    }

    @MainActor func testFirstFrameCanShrinkAndReopen() async throws {
        let (window, web) = try mount("<html><body><div style='height:350px'>地图</div></body></html>")
        defer { window.isHidden = true }
        try await waitForHeight(web, 350...420)
        let name = try await web.evaluateJavaScript("document.querySelector('iframe').contentWindow.getIframeName()")
        XCTAssertEqual(name as? String, "pd_iframe_0")
        let initial = web.bounds.height
        let toggle = "document.querySelector('.pd-frame-bar').click(); true"
        _ = try await web.evaluateJavaScript(toggle)
        try await waitForHeight(web, 24...70)
        _ = try await web.evaluateJavaScript(toggle)
        try await waitForHeight(web, (initial - 1)...(initial + 1))
    }
}
