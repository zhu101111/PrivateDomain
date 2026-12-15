import Foundation
import SwiftUI
import WebKit

struct LocalPlugin: Identifiable, Codable, Equatable {
    var id = UUID()
    let name: String
    let code: String
    var enabled = false
    enum Hook: String { case tool, beforeSend, status }

    static let sample = """
    function tool({ text }) { return "（" + text + "）"; }
    function beforeSend({ text }) { return text.trim(); }
    function status({ speaker, text, state }) {
      return speaker + " · " + Array.from(text).length + " 字";
    }
    """
}

@MainActor
final class LocalPlugins: ObservableObject {
    static let shared = LocalPlugins()
    private let key = "localPlugins.v1"
    @Published var items: [LocalPlugin] = [] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(items), forKey: key) }
    }
    var active: [LocalPlugin] { items.filter(\.enabled) }
    private init() {
        if let data = UserDefaults.standard.data(forKey: key) {
            items = (try? JSONDecoder().decode([LocalPlugin].self, from: data)) ?? []
        }
    }
    func install(_ url: URL) throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard url.pathExtension.lowercased() == "js",
              let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 262144,
              let code = try? String(contentsOf: url, encoding: .utf8),
              !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw PluginFailure("请选择不超过 256 KB 的 UTF-8 .js 文件")
        }
        guard !items.contains(where: { $0.code == code || $0.name == url.lastPathComponent }) else {
            throw PluginFailure("插件同名或内容重复，请先移除旧版")
        }
        items.append(LocalPlugin(name: url.lastPathComponent, code: code))
    }
}

struct PluginFailure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// One disposable worker per invocation. Only the host page has the native message bridge.
@MainActor
final class PluginRunner: NSObject, WKScriptMessageHandler {
    private static var idle: WKWebView?
    private var web: WKWebView?
    private var pending: CheckedContinuation<String?, Error>?
    private var timeout: Task<Void,Never>?

    func run(_ plugin: LocalPlugin, hook: LocalPlugin.Hook, text: String,
             speaker: String = "", state: String = "{}") async throws -> String? {
        guard plugin.enabled else { return nil }
        guard pending == nil else { throw PluginFailure("插件忙") }
        let input: [String:Any] = ["text":text,"speaker":speaker,"state":MVUEngine.deserializeStatData(state)]
        let data = try JSONSerialization.data(withJSONObject: input)
        let program = """
        "use strict";
        self.onmessage = async function(event) {
          try {
            \(plugin.code)
            if (typeof \(hook.rawValue) !== "function") return postMessage({skip:true});
            const value = await \(hook.rawValue)(event.data);
            if (typeof value !== "string") throw Error("插件应返回字符串");
            postMessage({value});
          } catch(e) { postMessage({error:String(e).slice(0,180)}); }
        };
        """
        let channel = "result" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let html = """
        <!doctype html><meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; worker-src blob:; connect-src 'none'">
        <script>
        const decode = str => new TextDecoder().decode(Uint8Array.from(atob(str), c=>c.charCodeAt(0)));
        let worker, done = false;
        function finish(result) {
          if(done) return;
          done = true;
          if(worker) worker.terminate();
          window.webkit.messageHandlers.\(channel).postMessage(result);
        }
        try {
          const source = decode('\(Data(program.utf8).base64EncodedString())');
          worker = new Worker(URL.createObjectURL(new Blob([source],{type:'text/javascript'})));
          worker.onerror = () => finish({error:'脚本加载失败，请检查语法'});
          worker.onmessage = e => {
            const r = e.data || {};
            if (r.skip === true) finish({skip:true});
            else if (typeof r.value === 'string' && r.value.length <= 65536) finish({value:r.value});
            else finish({error:typeof r.error === 'string' ? r.error.slice(0,180) : '插件输出无效或过长'});
          };
          window.webkit.messageHandlers.\(channel).postMessage({started:true});
          worker.postMessage(JSON.parse(decode('\(data.base64EncodedString())')));
          setTimeout(()=>finish({error:'插件执行超时'}), 3000);
        } catch(e) { finish({error:String(e)}); }
        </script>
        """
        if let cached = Self.idle {
            Self.idle = nil
            web = cached
        } else {
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .nonPersistent()
            web = WKWebView(frame: .zero, configuration: config)
        }
        web?.configuration.userContentController.add(self, name: channel)
        return try await withCheckedThrowingContinuation { continuation in
            pending = continuation
            timeout = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 25_000_000_000)
                if !Task.isCancelled { self?.finish(.failure(PluginFailure("插件启动超时"))) }
            }
            web?.loadHTMLString(html, baseURL: nil)
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let result = message.body as? [String:Any] else { return }
        if result["started"] as? Bool == true {
            timeout?.cancel()
            timeout = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 3_500_000_000)
                guard !Task.isCancelled else { return }
                self?.finish(.failure(PluginFailure("插件执行超时")))
            }
            return
        }
        if let error = result["error"] as? String { finish(.failure(PluginFailure(error))) }
        else { finish(.success(result["value"] as? String)) }
    }
    private func finish(_ result: Result<String?,Error>) {
        timeout?.cancel()
        web?.configuration.userContentController.removeAllScriptMessageHandlers()
        web?.stopLoading()
        web?.loadHTMLString("<!doctype html>", baseURL: nil)
        if case .success = result, Self.idle == nil {
            Self.idle = web
        }
        web = nil
        let continuation = pending
        pending = nil
        continuation?.resume(with: result)
    }
}
