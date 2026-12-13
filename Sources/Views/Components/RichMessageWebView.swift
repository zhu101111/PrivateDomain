import SwiftUI
import WebKit

/// Persistent in-memory height cache for rendered HTML bubbles so scrolling or switching from streaming text to WebView
/// never collapses a bubble back to 44pt and causes SwiftUI ScrollView to snap to the top.
final class WebViewHeightCache: @unchecked Sendable {
    static let shared = WebViewHeightCache()
    private let lock = NSLock()
    private var heights: [String: CGFloat] = [:]

    func height(forKey key: String) -> CGFloat? {
        lock.lock()
        defer { lock.unlock() }
        return heights[key]
    }

    func setHeight(_ height: CGFloat, forKey key: String) {
        lock.lock()
        if heights.count > 400 {
            heights.removeAll(keepingCapacity: true)
        }
        heights[key] = height
        lock.unlock()
    }

    /// Estimates a realistic initial height from visible text & HTML structure so newly mounted WebViews don't collapse to 44pt.
    static func estimatedInitialHeight(for raw: String, fontSize: CGFloat, lineSpacing: CGFloat) -> CGFloat {
        let stripped = AutoContinueMerger.stripHTMLForStoryContext(raw)
        let lines = stripped.components(separatedBy: .newlines)
        let charsPerLine = max(14, Int(280.0 / max(11.0, fontSize)))
        var visualLines = 0
        for line in lines {
            let count = line.trimmingCharacters(in: .whitespaces).count
            if count == 0 {
                visualLines += 1
            } else {
                visualLines += max(1, (count + charsPerLine - 1) / charsPerLine)
            }
        }
        let lineHeight = max(18, fontSize + lineSpacing + 4)
        var est = CGFloat(max(2, visualLines)) * lineHeight + 24
        if raw.localizedCaseInsensitiveContains("<style") || raw.localizedCaseInsensitiveContains("<table") || raw.localizedCaseInsensitiveContains("<details") {
            est += 180
        }
        return max(88, min(est, 2400))
    }
}

/// Lightweight ring buffer capturing recent WebView status-bar JS runtime diagnostics for the Right Drawer inspector.
final class WebViewScriptDiagStore: @unchecked Sendable {
    static let shared = WebViewScriptDiagStore()
    private let lock = NSLock()
    private var logs: [String] = []

    func record(_ message: String) {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        lock.lock()
        if logs.last != trimmed {
            logs.append(String(trimmed.prefix(240)))
            if logs.count > 12 {
                logs.removeFirst(logs.count - 12)
            }
        }
        lock.unlock()
    }

    func recentLogs() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return logs
    }

    func clear() {
        lock.lock()
        logs.removeAll(keepingCapacity: true)
        lock.unlock()
    }
}

/// Adaptive-height WKWebView renderer implementing the open-source SillyTavern / JS-Slash-Runner (`TavernHelper`)
/// & MagVarUpdate (`MVU`) sandbox architecture:
/// - Full HTML documents (`<!DOCTYPE html>...</html>`, `<html>...</html>`, or fenced ```html cards) render inside
///   isolated auto-sizing same-origin `<iframe srcdoc>` sandboxes (preventing CSS/#id collisions and nested-div mangling).
/// - Injects complete `TavernHelper`, `Mvu`, `_` (Lodash), `$` (jQuery), `iframe_events`, `tavern_events`, `YAML`,
///   and bidirectional `variableWrite` bridge into both host and every sandboxed iframe.
struct RichMessageWebView: UIViewRepresentable {
    let content: String
    let textHex: String
    let accentHex: String
    let fontSize: CGFloat
    let lineSpacing: CGFloat
    let customCSS: String
    var chatVariables: [String: String] = [:]
    var messageFloorIndex: Int = 0
    var lastMessageFloorIndex: Int = 0
    var messageSenderName: String = ""
    var heightCacheKey: String = ""
    var onStatDataWrite: ((String) -> Void)? = nil
    @Binding var measuredHeight: CGFloat

    private static let sharedProcessPool = WKProcessPool()
    /// Keep `nil` (`about:blank`) so BOTH `http://` and `https://` card images load with zero Mixed Content blocking,
    /// while our bridge's in-memory storage shim ensures `localStorage` never throws `SecurityError`.
    private static let sandboxBaseURL: URL? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(measuredHeight: $measuredHeight, cacheKey: heightCacheKey, onStatDataWrite: onStatDataWrite)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.processPool = Self.sharedProcessPool
        config.dataDetectorTypes = []
        let controller = WKUserContentController()
        controller.add(context.coordinator, name: "heightUpdate")
        controller.add(context.coordinator, name: "variableWrite")
        controller.add(context.coordinator, name: "scriptDiag")
        config.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.scrollView.scrollsToTop = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.navigationDelegate = context.coordinator
        return webView
    }

    // Only last-floor-aware cards need to re-run their startup scripts on a new message.
    static func dependsOnLastFloor(_ content: String) -> Bool {
        content.contains("getLastMessageId") || content.contains("pdLastFloorId")
            || content.contains("lastFloorId") || content.localizedCaseInsensitiveContains("<script src")
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.cacheKey = heightCacheKey
        context.coordinator.onStatDataWrite = onStatDataWrite
        let signature = "\(content.hashValue)#\(textHex)#\(accentHex)#\(fontSize)#\(lineSpacing)#\(customCSS.hashValue)#\(chatVariables.hashValue)#\(messageFloorIndex)#\(messageSenderName)"
        let coordinator = context.coordinator
        if coordinator.lastSignature == signature {
            guard coordinator.lastFloor != lastMessageFloorIndex else { return }
            coordinator.lastFloor = lastMessageFloorIndex
            guard Self.dependsOnLastFloor(content) else { return }
        }
        coordinator.lastSignature = signature
        coordinator.lastFloor = lastMessageFloorIndex

        let html = Self.buildHTMLDocument(
            rawContent: content,
            textHex: textHex,
            accentHex: accentHex,
            fontSize: fontSize,
            lineSpacing: lineSpacing,
            customCSS: customCSS,
            chatVariables: chatVariables,
            messageFloorIndex: messageFloorIndex,
            lastMessageFloorIndex: lastMessageFloorIndex,
            messageSenderName: messageSenderName
        )
        webView.loadHTMLString(html, baseURL: Self.sandboxBaseURL)
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        let ucc = uiView.configuration.userContentController
        ucc.removeScriptMessageHandler(forName: "heightUpdate")
        ucc.removeScriptMessageHandler(forName: "variableWrite")
        ucc.removeScriptMessageHandler(forName: "scriptDiag")
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        @Binding var measuredHeight: CGFloat
        var cacheKey: String
        var onStatDataWrite: ((String) -> Void)?
        var lastSignature: String = ""
        var lastFloor = -1

        init(measuredHeight: Binding<CGFloat>, cacheKey: String, onStatDataWrite: ((String) -> Void)?) {
            self._measuredHeight = measuredHeight
            self.cacheKey = cacheKey
            self.onStatDataWrite = onStatDataWrite
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "heightUpdate" {
                let val: CGFloat
                if let num = message.body as? NSNumber {
                    val = CGFloat(num.doubleValue)
                } else if let d = message.body as? Double {
                    val = CGFloat(d)
                } else {
                    return
                }
                // Long stories with embedded status cards routinely exceed 14,000 points.
                guard val.isFinite else { return }
                let clamped = max(24, min(val, 500000))
                if !cacheKey.isEmpty {
                    WebViewHeightCache.shared.setHeight(clamped, forKey: cacheKey)
                }
                if abs(clamped - measuredHeight) > 2.0 {
                    DispatchQueue.main.async {
                        var tx = Transaction()
                        tx.disablesAnimations = true
                        withTransaction(tx) {
                            self.measuredHeight = clamped
                        }
                    }
                }
            } else if message.name == "variableWrite", let jsonStr = message.body as? String, !jsonStr.isEmpty {
                DispatchQueue.main.async {
                    self.onStatDataWrite?(jsonStr)
                }
            } else if message.name == "scriptDiag", let diagText = message.body as? String {
                WebViewScriptDiagStore.shared.record(diagText)
                AppLogStore.shared.log(.webview, level: .warning, "状态栏脚本诊断", detail: diagText)
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url {
                if url.host != "privatedomain.local" {
                    UIApplication.shared.open(url)
                    decisionHandler(.cancel)
                    return
                }
            }
            decisionHandler(.allow)
        }
    }

    /// Generates the complete JS-Slash-Runner (`TavernHelper`) + MagVarUpdate (`Mvu`) + Lodash `_` + jQuery `$` + `YAML`
    /// bridge source injected into BOTH the host WebView and every isolated `<iframe srcdoc>` status-bar sandbox.
    static func buildTavernBridgeSource() -> String {
        return """
        (function initPrivateDomainTavernBridge(ctx) {
          if (window.__pdBridgeReady) return;
          window.__pdBridgeReady = true;

          const pdVars = ctx.vars || {};
          const rawText = ctx.raw || '';
          const msgFloorId = Number.isFinite(ctx.floorId) ? ctx.floorId : 0;
          const lastFloorId = Number.isFinite(ctx.lastFloorId) ? ctx.lastFloorId : msgFloorId;
          const senderName = ctx.senderName || '';
          const iframeId = ctx.iframeId || null;

          function sendDiag(msg) {
            try {
              const s = String(msg || '');
              if (!s) return;
              if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.scriptDiag) {
                window.webkit.messageHandlers.scriptDiag.postMessage(s);
              } else if (window.parent && window.parent !== window) {
                window.parent.postMessage({ type: 'pd-script-diag', message: s }, '*');
              }
            } catch (e) {}
          }

          window.addEventListener('error', (ev) => {
            sendDiag('JS错误: ' + (ev.message || 'unknown') + (ev.lineno ? ' (L' + ev.lineno + ')' : ''));
          });
          window.addEventListener('unhandledrejection', (ev) => {
            sendDiag('异步错误: ' + String(ev.reason || 'unknown'));
          });

          // Safe storage guard so status bars using localStorage/sessionStorage never throw SecurityError
          try {
            const _t = '__pd_test__';
            window.localStorage.setItem(_t, '1');
            window.localStorage.removeItem(_t);
          } catch (e) {
            const mem = {};
            const shim = {
              getItem: (k) => (k in mem ? mem[k] : null),
              setItem: (k, v) => { mem[k] = String(v); },
              removeItem: (k) => { delete mem[k]; },
              clear: () => { for (const k of Object.keys(mem)) delete mem[k]; },
              key: (i) => Object.keys(mem)[i] || null,
              get length() { return Object.keys(mem).length; }
            };
            try { Object.defineProperty(window, 'localStorage', { value: shim, configurable: true }); } catch (_) {}
            try { Object.defineProperty(window, 'sessionStorage', { value: shim, configurable: true }); } catch (_) {}
          }

          // Parse stat_data envelope
          const statData = {};
          for (const k of Object.keys(pdVars)) {
            if (k !== 'stat_data') statData[k] = pdVars[k];
          }
          if (typeof pdVars.stat_data === 'string' && pdVars.stat_data.trim()) {
            try {
              const parsed = JSON.parse(pdVars.stat_data);
              if (parsed && typeof parsed === 'object') Object.assign(statData, parsed);
            } catch (e) {
              sendDiag('stat_data JSON解析失败: ' + e.message);
            }
          } else if (pdVars.stat_data && typeof pdVars.stat_data === 'object') {
            Object.assign(statData, pdVars.stat_data);
          }

          let varEnvelope = Object.assign({ stat_data: statData, initialized_lorebooks: {} }, statData);
          const chatMessageRecord = {
            message_id: msgFloorId,
            name: senderName,
            role: 'assistant',
            is_hidden: false,
            message: rawText,
            data: varEnvelope,
            swipe_id: 0,
            swipes: [rawText],
            swipes_data: [varEnvelope],
            swipes_info: [{}]
          };

          // Lodash `_` shim
          function toPathParts(path) {
            if (Array.isArray(path)) return path.map(String);
            if (typeof path !== 'string') return [];
            const parts = [];
            path.replace(/[^.\\[\\]]+|\\[([^\\[\\]]+)\\]/g, (m, bracketed) => {
              const token = (bracketed !== undefined ? bracketed : m).replace(/^['"]|['"]$/g, '');
              if (token !== '') parts.push(token);
            });
            return parts;
          }
          function lodashGet(obj, path, defaultValue) {
            if (obj == null) return defaultValue;
            const parts = toPathParts(path);
            let cur = obj;
            for (const p of parts) {
              if (cur == null || typeof cur !== 'object' || !(p in cur)) return defaultValue;
              cur = cur[p];
            }
            return cur === undefined ? defaultValue : cur;
          }
          function lodashSet(obj, path, val) {
            if (obj == null || typeof obj !== 'object') return obj;
            const parts = toPathParts(path);
            let cur = obj;
            for (let i = 0; i < parts.length - 1; i++) {
              const k = parts[i];
              if (cur[k] == null || typeof cur[k] !== 'object') {
                cur[k] = /^\\d+$/.test(parts[i + 1]) ? [] : {};
              }
              cur = cur[k];
            }
            if (parts.length > 0) cur[parts[parts.length - 1]] = val;
            return obj;
          }
          function lodashUnset(obj, path) {
            if (obj == null || typeof obj !== 'object') return false;
            const parts = toPathParts(path);
            let cur = obj;
            for (let i = 0; i < parts.length - 1; i++) {
              if (cur == null || typeof cur !== 'object') return false;
              cur = cur[parts[i]];
            }
            if (cur && typeof cur === 'object' && parts.length > 0) {
              delete cur[parts[parts.length - 1]];
              return true;
            }
            return false;
          }
          function deepMerge(target, source) {
            if (!source || typeof source !== 'object') return target;
            if (!target || typeof target !== 'object') target = {};
            for (const k of Object.keys(source)) {
              const sv = source[k];
              if (sv && typeof sv === 'object' && !Array.isArray(sv) && target[k] && typeof target[k] === 'object' && !Array.isArray(target[k])) {
                target[k] = deepMerge(target[k], sv);
              } else {
                target[k] = sv;
              }
            }
            return target;
          }
          if (!window._) {
            window._ = {
              get: lodashGet,
              set: lodashSet,
              unset: lodashUnset,
              has: (obj, path) => lodashGet(obj, path, Symbol.for('__missing__')) !== Symbol.for('__missing__'),
              cloneDeep: (v) => { try { return JSON.parse(JSON.stringify(v)); } catch (e) { return v; } },
              merge: (target, ...srcs) => srcs.reduce((acc, s) => deepMerge(acc, s), target || {}),
              defaultsDeep: (target, ...srcs) => {
                const res = window._.cloneDeep(target || {});
                for (const s of srcs) {
                  if (s && typeof s === 'object') {
                    for (const k of Object.keys(s)) {
                      if (res[k] === undefined) res[k] = window._.cloneDeep(s[k]);
                    }
                  }
                }
                return res;
              },
              isEmpty: (v) => v == null || (typeof v === 'string' && v.length === 0) || (Array.isArray(v) && v.length === 0) || (typeof v === 'object' && Object.keys(v).length === 0),
              isPlainObject: (v) => v != null && typeof v === 'object' && !Array.isArray(v),
              isEqual: (a, b) => { try { return JSON.stringify(a) === JSON.stringify(b); } catch (e) { return a === b; } },
              clamp: (n, lo, hi) => Math.min(Math.max(Number(n) || 0, lo), hi),
              keys: (o) => o && typeof o === 'object' ? Object.keys(o) : [],
              values: (o) => o && typeof o === 'object' ? Object.values(o) : [],
              entries: (o) => o && typeof o === 'object' ? Object.entries(o) : [],
              map: (col, fn) => Array.isArray(col) ? col.map(fn) : Object.keys(col || {}).map((k) => fn(col[k], k)),
              filter: (col, fn) => Array.isArray(col) ? col.filter(fn) : Object.values(col || {}).filter(fn),
              find: (col, fn) => Array.isArray(col) ? col.find(fn) : Object.values(col || {}).find(fn),
              forEach: (col, fn) => { if (Array.isArray(col)) col.forEach(fn); else Object.keys(col || {}).forEach((k) => fn(col[k], k)); },
              uniq: (arr) => Array.from(new Set(arr || [])),
              debounce: (fn, ms) => { let t; return (...a) => { clearTimeout(t); t = setTimeout(() => fn(...a), ms || 0); }; },
              throttle: (fn) => fn
            };
          }

          // Event bus & callback scheduler
          const eventListeners = {};
          function emitLocalEvent(evName, payload) {
            const list = eventListeners[evName] || [];
            for (const fn of list) {
              try { fn(payload); } catch (e) { sendDiag('事件回调错误: ' + e.message); }
            }
          }

          function persistStatData(nextEnvelope) {
            try {
              const nextStat = (nextEnvelope && typeof nextEnvelope.stat_data === 'object') ? nextEnvelope.stat_data : (nextEnvelope || {});
              const serialized = JSON.stringify(nextStat);
              varEnvelope = Object.assign({ stat_data: nextStat, initialized_lorebooks: {} }, nextStat);
              chatMessageRecord.data = varEnvelope;
              chatMessageRecord.swipes_data = [varEnvelope];
              if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.variableWrite) {
                window.webkit.messageHandlers.variableWrite.postMessage(serialized);
              } else if (window.parent && window.parent !== window) {
                window.parent.postMessage({ type: 'pd-variable-write', statDataJSON: serialized }, '*');
              }
              emitLocalEvent(mvuEvents.VARIABLE_UPDATE_ENDED, varEnvelope);
            } catch (e) {}
          }

          const mvuEvents = {
            VARIABLE_UPDATE_ENDED: 'mag_variable_update_ended',
            VARIABLE_INITIALIZED: 'mag_variable_initialized',
            BEFORE_VARIABLE_UPDATE: 'mag_before_variable_update',
            SINGLE_VARIABLE_UPDATED: 'mag_single_variable_updated'
          };
          window.tavern_events = window.tavern_events || {
            MESSAGE_RECEIVED: 'message_received',
            MESSAGE_SENT: 'message_sent',
            MESSAGE_UPDATED: 'message_updated',
            MESSAGE_EDITED: 'message_edited',
            MESSAGE_SWIPED: 'message_swiped',
            CHAT_CHANGED: 'chat_changed',
            GENERATION_STARTED: 'generation_started',
            GENERATION_ENDED: 'generation_ended',
            CHARACTER_MESSAGE_RENDERED: 'character_message_rendered'
          };
          window.iframe_events = window.iframe_events || {
            MESSAGE_IFRAME_RENDER_STARTED: 'message_iframe_render_started',
            MESSAGE_IFRAME_RENDER_ENDED: 'message_iframe_render_ended',
            GENERATION_STARTED: 'generation_started',
            GENERATION_ENDED: 'generation_ended',
            STREAM_TOKEN_RECEIVED_FULLY: 'stream_token_received_fully',
            STREAM_TOKEN_RECEIVED_INCREMENTALLY: 'stream_token_received_incrementally',
            MESSAGE_UPDATED: 'message_updated',
            MESSAGE_RECEIVED: 'message_received',
            CHAT_CHANGED: 'chat_changed'
          };

          const registerEvent = (ev, cb) => {
            if (typeof cb !== 'function') return;
            const key = String(ev || '');
            if (!eventListeners[key]) eventListeners[key] = [];
            eventListeners[key].push(cb);
            const lower = key.toLowerCase();
            if (lower.includes('variable') || lower.includes('update') || lower.includes('message') || lower.includes('chat') || lower.includes('init') || lower.includes('render')) {
              setTimeout(() => { try { cb(varEnvelope); } catch (e) { sendDiag('监听器错误: ' + e.message); } }, 0);
            }
          };

          window.Mvu = {
            events: mvuEvents,
            isMvuInitialized: () => true,
            getMvuData: () => varEnvelope,
            getRecordFromMvuData: (data, path, fallback) => lodashGet((data && data.stat_data) ? data.stat_data : varEnvelope.stat_data, path, fallback),
            parseMessage: () => varEnvelope,
            replaceMvuData: (next) => { persistStatData(next); return Promise.resolve(varEnvelope); },
            setMvuVariable: (data, path, val) => {
              const target = (data && data.stat_data) ? data.stat_data : varEnvelope.stat_data;
              lodashSet(target, path, val);
              persistStatData({ stat_data: target });
              return Promise.resolve(varEnvelope);
            }
          };
          window.getMvuData = () => varEnvelope;
          window.waitGlobalInitialized = (name) => Promise.resolve(name && window[name] ? window[name] : window.Mvu);

          window.errorCatched = function(fn) {
            if (typeof fn !== 'function') return fn;
            return function(...args) {
              try {
                const res = fn.apply(this, args);
                if (res && typeof res.catch === 'function') {
                  return res.catch((err) => {
                    sendDiag('errorCatched异步错误: ' + String(err && err.message ? err.message : err));
                  });
                }
                return res;
              } catch (err) {
                sendDiag('errorCatched错误: ' + String(err && err.message ? err.message : err));
              }
            };
          };
          window.initializeGlobal = (name, val) => { window[name] = val; return val; };
          window.getScriptId = () => 'pd_script';
          window.getIframeName = () => 'pd_iframe_' + (iframeId !== null ? iframeId : 'host');
          window.getChatId = () => 'pd_chat';
          window.getButtonEvent = (name) => 'button_' + String(name || '');
          window.getLorebookSettings = () => ({});
          window.getCharWorldbookNames = () => ({ primary: null, additional: [] });
          window.getCharData = () => ({ name: senderName });
          window.getCurrentCharacter = () => ({ name: senderName });
          window.formatAsTavernRegexedString = (s) => String(s || '');
          window.triggerSlashWithResult = () => Promise.resolve('');

          window.getCurrentMessageId = () => msgFloorId;
          window.getLastMessageId = () => lastFloorId;
          window.getMessageId = () => msgFloorId;
          window.getVariables = () => varEnvelope;
          window.getAllVariables = () => varEnvelope;
          window.setVariables = (v) => { persistStatData(v); return Promise.resolve(varEnvelope); };
          window.replaceVariables = (v) => { persistStatData(v); return Promise.resolve(varEnvelope); };
          window.insertOrAssignVariables = (patch) => {
            const nextStat = deepMerge(window._.cloneDeep(varEnvelope.stat_data), (patch && patch.stat_data) ? patch.stat_data : patch);
            persistStatData({ stat_data: nextStat });
            return Promise.resolve(varEnvelope);
          };
          window.updateVariablesWith = (updater) => {
            const clone = window._.cloneDeep(varEnvelope);
            const res = typeof updater === 'function' ? updater(clone) : clone;
            persistStatData(res || clone);
            return Promise.resolve(varEnvelope);
          };
          window.deleteVariable = (path) => {
            const nextStat = window._.cloneDeep(varEnvelope.stat_data);
            lodashUnset(nextStat, path);
            persistStatData({ stat_data: nextStat });
            return Promise.resolve(varEnvelope);
          };
          window.getChatMessages = () => [chatMessageRecord];
          window.substitudeMacros = (s) => String(s || '');
          window.substituteParams = (s) => String(s || '');
          window.triggerSlash = () => Promise.resolve('');
          window.registerMacroLike = () => {};
          window.eventOn = registerEvent;
          window.eventOnce = registerEvent;
          window.eventMakeLast = registerEvent;
          window.eventMakeFirst = registerEvent;
          window.eventRemoveListener = () => {};
          window.eventClearEvent = () => {};
          window.eventClearListener = () => {};
          window.eventClearAll = () => {};
          window.eventEmit = (ev, payload) => emitLocalEvent(ev, payload);
          window.toastr = window.toastr || { info: () => {}, success: () => {}, warning: () => {}, error: () => {} };
          window.YAML = window.jsyaml = window.YAML || {
            parse: (s) => { try { return JSON.parse(s); } catch (e) { return {}; } },
            load: (s) => { try { return JSON.parse(s); } catch (e) { return {}; } },
            stringify: (o) => { try { return JSON.stringify(o, null, 2); } catch (e) { return ''; } },
            dump: (o) => { try { return JSON.stringify(o, null, 2); } catch (e) { return ''; } }
          };

          window.TavernHelper = {
            errorCatched: window.errorCatched,
            initializeGlobal: window.initializeGlobal,
            waitGlobalInitialized: window.waitGlobalInitialized,
            getScriptId: window.getScriptId,
            getIframeName: window.getIframeName,
            getChatId: window.getChatId,
            getButtonEvent: window.getButtonEvent,
            getLorebookSettings: window.getLorebookSettings,
            getCharWorldbookNames: window.getCharWorldbookNames,
            getCharData: window.getCharData,
            getCurrentCharacter: window.getCurrentCharacter,
            formatAsTavernRegexedString: window.formatAsTavernRegexedString,
            getVariables: window.getVariables,
            getAllVariables: window.getAllVariables,
            setVariables: window.setVariables,
            replaceVariables: window.replaceVariables,
            insertOrAssignVariables: window.insertOrAssignVariables,
            updateVariablesWith: window.updateVariablesWith,
            deleteVariable: window.deleteVariable,
            getChatMessages: window.getChatMessages,
            getCurrentMessageId: window.getCurrentMessageId,
            getLastMessageId: window.getLastMessageId,
            substitudeMacros: window.substitudeMacros,
            substituteParams: window.substituteParams,
            triggerSlash: window.triggerSlash,
            triggerSlashWithResult: window.triggerSlashWithResult,
            getMvuData: window.getMvuData,
            eventOn: window.eventOn,
            eventOnce: window.eventOnce,
            eventMakeLast: window.eventMakeLast,
            eventMakeFirst: window.eventMakeFirst,
            eventRemoveListener: window.eventRemoveListener,
            eventClearEvent: window.eventClearEvent,
            eventClearListener: window.eventClearListener,
            eventClearAll: window.eventClearAll,
            eventEmit: window.eventEmit,
            registerMacroLike: window.registerMacroLike
          };
          window.SillyTavern = {
            getContext: () => ({
              chat: [{ mes: rawText, variables: [varEnvelope], swipes: [rawText], swipe_id: 0 }],
              chatMetadata: { variables: varEnvelope },
              name2: senderName
            })
          };

          // Minimal jQuery shim (only if real jQuery is not loaded)
          if (!window.$) {
            function wrapEls(els) {
              const list = Array.from(els || []).filter(Boolean);
              const api = {
                length: list.length,
                get: (i) => (i === undefined ? list : list[i]),
                each: (fn) => { list.forEach((el, idx) => fn.call(el, idx, el)); return api; },
                find: (sel) => wrapEls(list.flatMap((el) => Array.from(el.querySelectorAll ? el.querySelectorAll(sel) : []))),
                children: () => wrapEls(list.flatMap((el) => Array.from(el.children || []))),
                parent: () => wrapEls(list.map((el) => el.parentElement)),
                closest: (sel) => wrapEls(list.map((el) => el.closest ? el.closest(sel) : null)),
                text: (v) => v === undefined ? (list[0] ? list[0].textContent : '') : (list.forEach((el) => { el.textContent = v; }), api),
                html: (v) => v === undefined ? (list[0] ? list[0].innerHTML : '') : (list.forEach((el) => { el.innerHTML = v; }), api),
                val: (v) => v === undefined ? (list[0] ? list[0].value : '') : (list.forEach((el) => { el.value = v; }), api),
                attr: (k, v) => v === undefined ? (list[0] ? list[0].getAttribute(k) : null) : (list.forEach((el) => el.setAttribute(k, v)), api),
                prop: (k, v) => v === undefined ? (list[0] ? list[0][k] : undefined) : (list.forEach((el) => { el[k] = v; }), api),
                data: (k, v) => v === undefined ? (list[0] && list[0].dataset ? list[0].dataset[k] : undefined) : (list.forEach((el) => { if (el.dataset) el.dataset[k] = v; }), api),
                css: (k, v) => {
                  if (typeof k === 'object') { list.forEach((el) => Object.assign(el.style, k)); }
                  else if (v !== undefined) { list.forEach((el) => { el.style[k] = v; }); }
                  return api;
                },
                addClass: (c) => { list.forEach((el) => el.classList && el.classList.add(...String(c).split(/\\s+/).filter(Boolean))); return api; },
                removeClass: (c) => { list.forEach((el) => el.classList && el.classList.remove(...String(c).split(/\\s+/).filter(Boolean))); return api; },
                toggleClass: (c) => { list.forEach((el) => el.classList && el.classList.toggle(c)); return api; },
                hasClass: (c) => list.some((el) => el.classList && el.classList.contains(c)),
                show: () => { list.forEach((el) => { el.style.display = ''; }); return api; },
                hide: () => { list.forEach((el) => { el.style.display = 'none'; }); return api; },
                empty: () => { list.forEach((el) => { el.innerHTML = ''; }); return api; },
                remove: () => { list.forEach((el) => el.remove && el.remove()); return api; },
                append: (c) => { list.forEach((el) => { if (typeof c === 'string') el.insertAdjacentHTML('beforeend', c); else if (c instanceof Node) el.appendChild(c); }); return api; },
                prepend: (c) => { list.forEach((el) => { if (typeof c === 'string') el.insertAdjacentHTML('afterbegin', c); else if (c instanceof Node) el.prepend(c); }); return api; },
                on: (ev, fn) => { list.forEach((el) => el.addEventListener(ev, fn)); return api; },
                off: (ev, fn) => { list.forEach((el) => el.removeEventListener(ev, fn)); return api; },
                click: (fn) => { if (fn) list.forEach((el) => el.addEventListener('click', fn)); else list.forEach((el) => el.click && el.click()); return api; },
                ready: (fn) => {
                  if (typeof fn === 'function') {
                    if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', fn);
                    else setTimeout(fn, 0);
                  }
                  return api;
                }
              };
              return api;
            }
            window.$ = window.jQuery = function(sel) {
              if (typeof sel === 'function') {
                if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', sel);
                else setTimeout(sel, 0);
                return wrapEls([document]);
              }
              if (typeof sel === 'string') {
                if (sel.trim().startsWith('<')) {
                  const tmp = document.createElement('div');
                  tmp.innerHTML = sel;
                  return wrapEls(tmp.children);
                }
                try { return wrapEls(document.querySelectorAll(sel)); } catch (e) { return wrapEls([]); }
              }
              if (sel instanceof Node || sel === document || sel === window) return wrapEls([sel]);
              return wrapEls(sel);
            };
          }

          // Auto-height publisher when running inside a sandboxed <iframe srcdoc>
          // Uses visible child bounding rects so height BOTH expands AND shrinks cleanly on collapse/toggle!
          if (iframeId !== null && window.parent && window.parent !== window) {
            let lastPostedH = -1;
            function postFrameHeight() {
              try {
                const body = document.body;
                if (!body) return;
                let h = 0;
                const children = Array.from(body.children).filter((el) => {
                  const tag = (el.tagName || '').toLowerCase();
                  if (tag === 'script' || tag === 'style' || tag === 'link') return false;
                  const cs = window.getComputedStyle(el);
                  return cs.display !== 'none' && cs.visibility !== 'hidden';
                });
                if (children.length > 0) {
                  let maxBottom = 0;
                  for (const el of children) {
                    const rect = el.getBoundingClientRect();
                    const cs = window.getComputedStyle(el);
                    const mb = parseFloat(cs.marginBottom) || 0;
                    // Include el.scrollHeight so internal scroll/max-height cards (like Detective Conan) NEVER clip at 220px,
                    // while collapsed containers still shrink cleanly!
                    const naturalBottom = Math.max(rect.bottom, rect.top + (el.scrollHeight || 0));
                    maxBottom = Math.max(maxBottom, naturalBottom + mb);
                  }
                  const bcs = window.getComputedStyle(body);
                  const pb = parseFloat(bcs.paddingBottom) || 0;
                  h = Math.ceil(maxBottom + pb);
                } else {
                  h = Math.ceil(Math.max(body.getBoundingClientRect().height, body.scrollHeight || 0));
                }
                if (h > 0 && Math.abs(h - lastPostedH) > 1) {
                  lastPostedH = h;
                  window.parent.postMessage({ type: 'pd-iframe-height', id: iframeId, height: h }, '*');
                }
              } catch (e) {}
            }
            function scheduleHeightBursts() {
              postFrameHeight();
              setTimeout(postFrameHeight, 50);
              setTimeout(postFrameHeight, 180);
              setTimeout(postFrameHeight, 380);
            }
            window.addEventListener('DOMContentLoaded', () => {
              // Ensure external CDN images never get blocked by hotlink Referer checks and trigger height updates on load
              Array.from(document.querySelectorAll('img')).forEach((img) => {
                if (!img.getAttribute('referrerpolicy')) img.setAttribute('referrerpolicy', 'no-referrer');
                img.addEventListener('load', scheduleHeightBursts);
              });
              scheduleHeightBursts();
              setTimeout(postFrameHeight, 750);
              if (typeof ResizeObserver !== 'undefined' && document.body) {
                new ResizeObserver(postFrameHeight).observe(document.body);
              }
              if (typeof MutationObserver !== 'undefined' && document.body) {
                new MutationObserver(() => {
                  Array.from(document.querySelectorAll('img:not([referrerpolicy])')).forEach((img) => {
                    img.setAttribute('referrerpolicy', 'no-referrer');
                    img.addEventListener('load', scheduleHeightBursts);
                  });
                  postFrameHeight();
                }).observe(document.body, { childList: true, subtree: true, characterData: true, attributes: true });
              }
            });
            window.addEventListener('load', scheduleHeightBursts);
            document.addEventListener('toggle', scheduleHeightBursts, true);
            document.addEventListener('transitionend', postFrameHeight, true);
            document.addEventListener('animationend', postFrameHeight, true);
            document.addEventListener('click', scheduleHeightBursts, true);
          }
        })
        """
    }

    /// Converts mixed Markdown + inline HTML + isolated full HTML status-bar documents into a clean host HTML page.
    static func buildHTMLDocument(
        rawContent: String,
        textHex: String,
        accentHex: String,
        fontSize: CGFloat,
        lineSpacing: CGFloat,
        customCSS: String,
        chatVariables: [String: String] = [:],
        messageFloorIndex: Int = 0,
        lastMessageFloorIndex: Int = 0,
        messageSenderName: String = ""
    ) -> String {
        let jsonEncodedRaw = encodeJSONString(rawContent)
        let jsonEncodedSender = encodeJSONString(messageSenderName)
        let jsonEncodedVars: String = {
            if let vData = try? JSONSerialization.data(withJSONObject: chatVariables),
               let vStr = String(data: vData, encoding: .utf8) {
                return vStr
            }
            return "{}"
        }()
        let bridgeSource = buildTavernBridgeSource()
        let lineHeight = max(1.35, (fontSize + lineSpacing) / max(10, fontSize))

        return """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="referrer" content="no-referrer">
        <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
        <style>
          :root {
            --text: \(textHex);
            --accent: \(accentHex);
            --card-bg: rgba(255, 255, 255, 0.05);
            --border: rgba(255, 255, 255, 0.12);
          }
          * { box-sizing: border-box; }
          html, body {
            margin: 0;
            padding: 0;
            background: transparent;
            color: var(--text);
            font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", "Helvetica Neue", sans-serif;
            font-size: \(String(format: "%.1f", fontSize))px;
            line-height: \(String(format: "%.2f", lineHeight));
            word-wrap: break-word;
            overflow-wrap: break-word;
            -webkit-text-size-adjust: 100%;
          }
          #root { width: 100%; display: flow-root; }
          #root > :where(div, section, article, details) {
            width: 100%; max-width: 100% !important; margin-inline: 0 !important;
            min-width: 0; box-sizing: border-box;
          }
          #root :where(summary, button, label) { word-break: normal; overflow-wrap: normal; }
          #root > :first-child { margin-top: 0; }
          #root > :last-child { margin-bottom: 0; }
          p { margin: 0 0 0.65em 0; }
          em { opacity: 0.84; font-style: italic; }
          strong { font-weight: 650; color: #fff; }
          h1, h2, h3, h4 {
            margin: 0.7em 0 0.4em 0;
            color: var(--accent);
            font-weight: 650;
            line-height: 1.3;
          }
          h1 { font-size: 1.28em; }
          h2 { font-size: 1.15em; }
          h3 { font-size: 1.05em; }
          blockquote {
            margin: 0.55em 0;
            padding: 0.45em 0.85em;
            border-left: 2.5px solid var(--accent);
            background: var(--card-bg);
            border-radius: 0 10px 10px 0;
            opacity: 0.92;
          }
          hr {
            border: none;
            height: 1px;
            background: var(--border);
            margin: 0.8em 0;
          }
          code {
            font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
            font-size: 0.88em;
            background: rgba(255,255,255,0.09);
            padding: 0.12em 0.36em;
            border-radius: 5px;
          }
          pre {
            margin: 0.6em 0;
            padding: 10px 12px;
            background: rgba(0, 0, 0, 0.36);
            border: 1px solid var(--border);
            border-radius: 12px;
            overflow-x: auto;
          }
          pre code { background: none; padding: 0; font-size: 0.85em; }
          table {
            width: 100%;
            border-collapse: collapse;
            margin: 0.6em 0;
            font-size: 0.92em;
            background: var(--card-bg);
            border-radius: 10px;
            overflow: hidden;
          }
          th, td {
            border: 1px solid var(--border);
            padding: 6px 8px;
            text-align: left;
          }
          th {
            background: rgba(255,255,255,0.07);
            color: var(--accent);
            font-weight: 600;
          }
          details {
            margin: 0.55em 0;
            padding: 8px 11px;
            background: var(--card-bg);
            border: 1px solid var(--border);
            border-radius: 12px;
          }
          summary {
            cursor: pointer;
            font-weight: 600;
            color: var(--accent);
            outline: none;
          }
          progress {
            width: 100%;
            height: 8px;
            accent-color: var(--accent);
          }
          img, svg { max-width: 100%; height: auto; border-radius: 10px; }
          ul, ol { margin: 0.45em 0; padding-left: 1.35em; }
          a { color: var(--accent); }
          .pd-frame-shell {
            margin: 8px 0;
            border-radius: 12px;
            border: 1px solid rgba(255, 255, 255, 0.08);
            background: rgba(255, 255, 255, 0.03);
            overflow: hidden;
          }
          .pd-frame-bar {
            display: flex;
            align-items: center;
            justify-content: space-between;
            padding: 5px 10px;
            font-size: 11px;
            color: var(--accent);
            background: rgba(255, 255, 255, 0.04);
            cursor: pointer;
            user-select: none;
            -webkit-tap-highlight-color: transparent;
          }
          .pd-frame-shell.pd-collapsed iframe.pd-sandbox-frame {
            display: none !important;
          }
          iframe.pd-sandbox-frame {
            width: 100%;
            border: 0;
            background: transparent;
            display: block;
            margin: 0;
            overflow: hidden;
          }
          \(customCSS)
        </style>
        </head>
        <body>
        <div id="root"></div>
        <script>
          const raw = \(jsonEncodedRaw);
          const pdChatVariables = \(jsonEncodedVars);
          const pdFloorId = \(messageFloorIndex);
          const pdLastFloorId = \(lastMessageFloorIndex);
          const pdSenderName = \(jsonEncodedSender);
          const pdInstallBridge = \(bridgeSource);
          const pdBridgeSource = '(' + pdInstallBridge.toString() + ')';

          // Reuse the parsed bridge for the host and serialize it only once for children.
          pdInstallBridge({
            vars: pdChatVariables,
            raw: raw,
            floorId: pdFloorId,
            lastFloorId: pdLastFloorId,
            senderName: pdSenderName,
            iframeId: null
          });

          function escapeHtml(s) {
            return s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
          }

          function renderInlineMarkdown(text) {
            let out = text;
            out = out.replace(/`([^`]+)`/g, (_, c) => '<code>' + escapeHtml(c) + '</code>');
            out = out.replace(/\\*\\*([^\\*]+)\\*\\*/g, '<strong>$1</strong>');
            out = out.replace(/~~([^~]+)~~/g, '<del>$1</del>');
            out = out.replace(/(^|[^\\*])\\*([^\\*\\n]+)\\*(?!\\*)/g, '$1<em>$2</em>');
            return out;
          }

          // Builds a self-contained sandboxed srcdoc for each complete HTML status-bar document
          function buildIframeSrcdoc(docHTML, frameId) {
            const payloadObj = {
              vars: pdChatVariables,
              raw: raw,
              floorId: pdFloorId,
              lastFloorId: pdLastFloorId,
              senderName: pdSenderName,
              iframeId: frameId
            };
            const safePayload = JSON.stringify(payloadObj).replace(/<\\//g, '<\\\\/');
            const safeBridge = pdBridgeSource.replace(/<\\//g, '<\\\\/');
            const headInject = '<meta name="referrer" content="no-referrer"><style>html,body{box-sizing:border-box;width:100% !important;max-width:none !important;margin:0;padding:0;background:transparent;height:auto !important;min-height:0 !important;max-height:none !important;overflow:visible !important;}</style><script>' + safeBridge + '(' + safePayload + ');<\\/script>';

            if (/<head[^>]*>/i.test(docHTML)) {
              return docHTML.replace(/<head[^>]*>/i, (m) => m + headInject);
            }
            if (/<html[^>]*>/i.test(docHTML)) {
              return docHTML.replace(/<html[^>]*>/i, (m) => m + '<head>' + headInject + '</head>');
            }
            return '<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1.0">' + headInject + '</head><body>' + docHTML + '</body></html>';
          }

          // Balanced outer HTML block extractor so nested <div> trees are NEVER sliced by non-greedy regexes
          function extractBalancedBlocks(input, tagNames, tokens) {
            let output = '';
            let i = 0;
            const len = input.length;
            const tagSet = new Set(tagNames);
            const openRe = /<([a-zA-Z][a-zA-Z0-9]*)(?:\\s[^>]*)?>/y;

            while (i < len) {
              if (input[i] === '<') {
                openRe.lastIndex = i;
                const m = openRe.exec(input);
                if (m && tagSet.has(m[1].toLowerCase()) && !m[0].endsWith('/>')) {
                  const tag = m[1].toLowerCase();
                  let depth = 1;
                  let cursor = openRe.lastIndex;
                  const scanRe = new RegExp('<(\\/?)' + tag + '(?:\\\\s[^>]*)?>', 'gi');
                  scanRe.lastIndex = cursor;
                  let matchEnd = -1;
                  let innerMatch;
                  while ((innerMatch = scanRe.exec(input)) !== null) {
                    if (innerMatch[1] === '/') {
                      depth -= 1;
                      if (depth === 0) {
                        matchEnd = scanRe.lastIndex;
                        break;
                      }
                    } else if (!innerMatch[0].endsWith('/>')) {
                      depth += 1;
                    }
                  }
                  if (matchEnd !== -1) {
                    const token = '%%HTML_BLOCK_' + tokens.length + '%%';
                    tokens.push(input.slice(i, matchEnd));
                    output += '\\n' + token + '\\n';
                    i = matchEnd;
                    continue;
                  }
                }
              }
              output += input[i];
              i += 1;
            }
            return output;
          }

          const sandboxDocs = [];

          function renderMixed(input) {
            let processed = input;

            // 1. Extract fenced ```html / ```htm blocks containing full HTML/CSS/JS widgets into isolated sandboxed iframes
            processed = processed.replace(/```(?:html|htm)\\s*\\n([\\s\\S]*?)```/gi, (_, inner) => {
              const trimmedInner = inner.trim();
              if (/<(?:!doctype|html|script|style)/i.test(trimmedInner)) {
                const idx = sandboxDocs.length;
                sandboxDocs.push(trimmedInner);
                return '\\n%%SANDBOX_FRAME_' + idx + '%%\\n';
              }
              return '\\n<div class="pd-html-block">' + inner + '</div>\\n';
            });

            // Unwrap fenced ```svg directly
            processed = processed.replace(/```svg\\s*\\n([\\s\\S]*?)```/gi, (_, inner) => {
              return '\\n<div class="pd-html-block">' + inner + '</div>\\n';
            });

            // 2. Extract standalone full HTML documents (`<!DOCTYPE html>...</html>` or `<html...>...</html>`) into isolated iframes
            processed = processed.replace(/(?:<!DOCTYPE[^>]*>\\s*)?<html[^>]*>[\\s\\S]*?<\\/html>/gi, (match) => {
              const idx = sandboxDocs.length;
              sandboxDocs.push(match);
              return '\\n%%SANDBOX_FRAME_' + idx + '%%\\n';
            });

            // 3. Preserve regular fenced code blocks
            const codeTokens = [];
            processed = processed.replace(/```([a-zA-Z0-9_-]*)\\s*\\n([\\s\\S]*?)```/g, (_, lang, code) => {
              const token = '%%CODE_BLOCK_' + codeTokens.length + '%%';
              codeTokens.push('<pre><code>' + escapeHtml(code.trimEnd()) + '</code></pre>');
              return '\\n' + token + '\\n';
            });

            // 4. Protect balanced inline HTML blocks (never slicing nested <div>s!)
            const htmlTokens = [];
            processed = extractBalancedBlocks(
              processed,
              ['script', 'style', 'div', 'table', 'details', 'section', 'article', 'svg', 'blockquote', 'header', 'footer', 'iframe', 'main', 'nav', 'form'],
              htmlTokens
            );

            // 5. Convert Markdown tables
            processed = processed.replace(/((?:^\\|.+\\|\\s*$\\n?)+)/gm, (block) => {
              const rows = block.trim().split(/\\n/).map(r => r.trim()).filter(Boolean);
              if (rows.length < 2 || !/^\\|[\\s:\\-|]+\\|$/.test(rows[1])) return block;
              const parseCells = row => row.replace(/^\\||\\|$/g, '').split('|').map(c => renderInlineMarkdown(c.trim()));
              const headers = parseCells(rows[0]);
              let tbl = '<table><thead><tr>' + headers.map(h => '<th>' + h + '</th>').join('') + '</tr></thead><tbody>';
              for (let i = 2; i < rows.length; i++) {
                const cells = parseCells(rows[i]);
                tbl += '<tr>' + cells.map(c => '<td>' + c + '</td>').join('') + '</tr>';
              }
              tbl += '</tbody></table>';
              return '\\n' + tbl + '\\n';
            });

            // 6. Line-by-line Markdown blocks
            const lines = processed.split(/\\n/);
            let html = '';
            let inList = false;
            for (let i = 0; i < lines.length; i++) {
              const line = lines[i];
              const trimmed = line.trim();
              if (!trimmed) {
                if (inList) { html += '</ul>'; inList = false; }
                continue;
              }
              if (/^%%(HTML|CODE)_BLOCK_\\d+%%$/.test(trimmed) || /^%%SANDBOX_FRAME_\\d+%%$/.test(trimmed) || trimmed.startsWith('<table>')) {
                if (inList) { html += '</ul>'; inList = false; }
                html += trimmed;
                continue;
              }
              if (/^---+$|^\\*\\*\\*+$/.test(trimmed)) {
                if (inList) { html += '</ul>'; inList = false; }
                html += '<hr/>';
                continue;
              }
              const hMatch = trimmed.match(/^(#{1,4})\\s+(.+)$/);
              if (hMatch) {
                if (inList) { html += '</ul>'; inList = false; }
                const lvl = hMatch[1].length;
                html += '<h' + lvl + '>' + renderInlineMarkdown(hMatch[2]) + '</h' + lvl + '>';
                continue;
              }
              if (trimmed.startsWith('> ')) {
                if (inList) { html += '</ul>'; inList = false; }
                html += '<blockquote>' + renderInlineMarkdown(trimmed.slice(2)) + '</blockquote>';
                continue;
              }
              if (/^[-*]\\s+/.test(trimmed)) {
                if (!inList) { html += '<ul>'; inList = true; }
                html += '<li>' + renderInlineMarkdown(trimmed.replace(/^[-*]\\s+/, '')) + '</li>';
                continue;
              }
              if (inList) { html += '</ul>'; inList = false; }
              html += '<p>' + renderInlineMarkdown(line) + '</p>';
            }
            if (inList) html += '</ul>';

            // 7. Restore tokens & mount iframe slots
            for (let pass = 0; pass < 12; pass++) {
              const before = html;
              html = html.replace(/%%HTML_BLOCK_(\\d+)%%/g, (_, idx) => htmlTokens[Number(idx)] || '');
              html = html.replace(/%%CODE_BLOCK_(\\d+)%%/g, (_, idx) => codeTokens[Number(idx)] || '');
              if (html === before) break;
            }
            html = html.replace(/%%SANDBOX_FRAME_(\\d+)%%/g, (_, idx) => {
              return '<div class="pd-frame-shell" data-shell-id="' + idx + '">'
                + '<div class="pd-frame-bar" data-toggle-shell="' + idx + '"><span>✦ 状态栏 / 界面卡片</span><span class="pd-toggle-label">收起 ▲</span></div>'
                + '<iframe class="pd-sandbox-frame" data-frame-id="' + idx + '" frameborder="0"></iframe>'
                + '</div>';
            });
            return html;
          }

          let lastReportedHeight = 0;
          function reportHeight() {
            const root = document.getElementById('root');
            if (!root) return;
            // Measure #root directly (NOT document.body.scrollHeight) so collapsing panels/iframes shrink cleanly!
            const h = Math.ceil(Math.max(root.getBoundingClientRect().height, root.offsetHeight));
            if (h === lastReportedHeight) return;
            if (h > 0 && window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.heightUpdate) {
              lastReportedHeight = h;
              window.webkit.messageHandlers.heightUpdate.postMessage(h);
            }
          }

          // Receive height updates, variable writes & diagnostics from sandboxed child iframes
          window.addEventListener('message', (ev) => {
            const msg = ev.data;
            if (!msg || typeof msg !== 'object') return;
            if (msg.type === 'pd-iframe-height') {
              const frame = document.querySelector('iframe.pd-sandbox-frame[data-frame-id="' + msg.id + '"]');
              if (frame && ev.source === frame.contentWindow) fitFrame(frame);
            } else if (msg.type === 'pd-variable-write' && msg.statDataJSON) {
              if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.variableWrite) {
                window.webkit.messageHandlers.variableWrite.postMessage(msg.statDataJSON);
              }
            } else if (msg.type === 'pd-script-diag' && msg.message) {
              if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.scriptDiag) {
                window.webkit.messageHandlers.scriptDiag.postMessage(msg.message);
              }
            }
          });

          const rootEl = document.getElementById('root');
          rootEl.innerHTML = renderMixed(raw);

          // Wire native 1-tap collapse/expand bar on every sandboxed status-bar frame
          Array.from(rootEl.querySelectorAll('.pd-frame-bar[data-toggle-shell]')).forEach((bar) => {
            bar.addEventListener('click', () => {
              const shell = bar.closest('.pd-frame-shell');
              if (!shell) return;
              const collapsed = shell.classList.toggle('pd-collapsed');
              const lbl = bar.querySelector('.pd-toggle-label');
              const child = shell.querySelector('iframe.pd-sandbox-frame');
              if (!collapsed && child) requestAnimationFrame(() => fitFrame(child));
              if (lbl) lbl.textContent = collapsed ? '展开 ▼' : '收起 ▲';
              reportHeight();
              setTimeout(reportHeight, 50);
            });
          });

          // Measure independently of card scripts. Body geometry can shrink below the viewport.
          function fitFrame(frame) {
            const doc = frame.contentDocument;
            if (!doc || !doc.body || !frame.clientWidth) return;
            const body = doc.body;
            let bottom = body.getBoundingClientRect().bottom;
            for (const el of body.children) {
              if (!el.getClientRects().length) continue;
              const rect = el.getBoundingClientRect();
              bottom = Math.max(bottom, rect.bottom, rect.top + el.scrollHeight);
            }
            const height = Math.ceil(bottom);
            if (height > 0 && Math.abs(frame.clientHeight - height) > 1) {
              frame.style.height = height + 'px';
              reportHeight();
            }
          }

          // Populate sandboxed iframes via srcdoc (isolated CSS, isolated IDs, native script/DOMContentLoaded execution)
          const frames = Array.from(rootEl.querySelectorAll('iframe.pd-sandbox-frame'));
          for (const frame of frames) {
            const fid = Number(frame.getAttribute('data-frame-id'));
            if (!Number.isNaN(fid) && sandboxDocs[fid] !== undefined) {
              frame.addEventListener('load', () => {
                const doc = frame.contentDocument;
                if (!doc || !doc.body) return;
                let pending = false;
                const schedule = () => {
                  if (pending) return;
                  pending = true;
                  requestAnimationFrame(() => { pending = false; fitFrame(frame); });
                };
                new ResizeObserver(schedule).observe(doc.body);
                new MutationObserver(schedule).observe(doc.body, {childList:true, subtree:true, attributes:true, characterData:true});
                doc.addEventListener('load', schedule, true);
                doc.addEventListener('transitionend', schedule, true);
                schedule();
              });
              frame.srcdoc = buildIframeSrcdoc(sandboxDocs[fid], fid);
            }
          }

          // Execute any inline <script> tags that belong to non-iframe fragments
          const inlineScripts = Array.from(rootEl.querySelectorAll('script'));
          for (const oldScript of inlineScripts) {
            try {
              const newScript = document.createElement('script');
              const hasSrc = oldScript.hasAttribute('src');
              for (const attr of oldScript.attributes) {
                if (!hasSrc && attr.name.toLowerCase() === 'type' && attr.value.toLowerCase() === 'module') {
                  continue;
                }
                newScript.setAttribute(attr.name, attr.value);
              }
              if (!hasSrc && oldScript.textContent) {
                let code = oldScript.textContent;
                code = code.replace(/^\\s*import\\s+[^;\\n]+;?\\s*$/gm, '');
                code = code.replace(/^\\s*export\\s+(?:default\\s+)?/gm, '');
                newScript.textContent = '(async function() { try {\\n' + code + '\\n} catch(e) { if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.scriptDiag) window.webkit.messageHandlers.scriptDiag.postMessage("内联脚本错误: " + e.message); } })();';
              }
              oldScript.parentNode.replaceChild(newScript, oldScript);
            } catch (e) {}
          }

          reportHeight();
          if (typeof ResizeObserver !== 'undefined') {
            new ResizeObserver(reportHeight).observe(rootEl);
          } else {
            new MutationObserver(reportHeight).observe(rootEl, { childList: true, subtree: true, characterData: true });
            window.addEventListener('load', reportHeight);
          }
          document.addEventListener('toggle', reportHeight, true);
          document.addEventListener('transitionend', reportHeight, true);
          document.addEventListener('click', () => setTimeout(reportHeight, 60), true);
        </script>
        </body>
        </html>
        """
    }

    private static func encodeJSONString(_ raw: String) -> String {
        if let data = try? JSONSerialization.data(withJSONObject: [raw]),
           let str = String(data: data, encoding: .utf8),
           str.count >= 2 {
            return String(str.dropFirst().dropLast())
        }
        return "\"\""
    }
}
