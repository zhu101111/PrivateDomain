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

/// Adaptive-height WKWebView renderer supporting full HTML/CSS/SVG/Details/Tables/Code blocks and Markdown mixing,
/// styled seamlessly with the active ChatTheme and optional theme.customCSS.
struct RichMessageWebView: UIViewRepresentable {
    let content: String
    let textHex: String
    let accentHex: String
    let fontSize: CGFloat
    let lineSpacing: CGFloat
    let customCSS: String
    var chatVariables: [String: String] = [:]
    var heightCacheKey: String = ""
    @Binding var measuredHeight: CGFloat

    private static let sharedProcessPool = WKProcessPool()

    func makeCoordinator() -> Coordinator {
        Coordinator(measuredHeight: $measuredHeight, cacheKey: heightCacheKey)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.processPool = Self.sharedProcessPool
        config.dataDetectorTypes = []
        let controller = WKUserContentController()
        controller.add(context.coordinator, name: "heightUpdate")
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

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.cacheKey = heightCacheKey
        let signature = "\(content.hashValue)#\(textHex)#\(accentHex)#\(Int(fontSize * 10))#\(customCSS.hashValue)#\(chatVariables.hashValue)"
        guard context.coordinator.lastSignature != signature else { return }
        context.coordinator.lastSignature = signature

        let html = Self.buildHTMLDocument(
            rawContent: content,
            textHex: textHex,
            accentHex: accentHex,
            fontSize: fontSize,
            lineSpacing: lineSpacing,
            customCSS: customCSS,
            chatVariables: chatVariables
        )
        webView.loadHTMLString(html, baseURL: nil)
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "heightUpdate")
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        @Binding var measuredHeight: CGFloat
        var cacheKey: String
        var lastSignature: String = ""

        init(measuredHeight: Binding<CGFloat>, cacheKey: String) {
            self._measuredHeight = measuredHeight
            self.cacheKey = cacheKey
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "heightUpdate" else { return }
            let val: CGFloat
            if let num = message.body as? NSNumber {
                val = CGFloat(num.doubleValue)
            } else if let d = message.body as? Double {
                val = CGFloat(d)
            } else {
                return
            }
            let clamped = max(24, min(val, 12000))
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
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }

    /// Converts mixed Markdown + inline HTML/CSS/SVG into a clean self-contained HTML page.
    static func buildHTMLDocument(
        rawContent: String,
        textHex: String,
        accentHex: String,
        fontSize: CGFloat,
        lineSpacing: CGFloat,
        customCSS: String,
        chatVariables: [String: String] = [:]
    ) -> String {
        let jsonEncodedRaw: String
        if let data = try? JSONSerialization.data(withJSONObject: [rawContent]),
           let str = String(data: data, encoding: .utf8),
           str.count >= 2 {
            jsonEncodedRaw = String(str.dropFirst().dropLast())
        } else {
            jsonEncodedRaw = "\"\""
        }

        let jsonEncodedVars: String
        if let vData = try? JSONSerialization.data(withJSONObject: chatVariables),
           let vStr = String(data: vData, encoding: .utf8) {
            jsonEncodedVars = vStr
        } else {
            jsonEncodedVars = "{}"
        }

        let lineHeight = max(1.35, (fontSize + lineSpacing) / max(10, fontSize))

        return """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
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
            overflow-wrap: anywhere;
            -webkit-text-size-adjust: 100%;
          }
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
          \(customCSS)
        </style>
        </head>
        <body>
        <div id="root"></div>
        <script>
          const raw = \(jsonEncodedRaw);
          const pdChatVariables = \(jsonEncodedVars);

          // Full SillyTavern / TavernHelper / MVU / Lodash / jQuery read-only JS bridge so status-bar scripts populate cleanly
          const pdDeferredCallbacks = [];
          let pdScriptsReady = false;
          (function initTavernBridge() {
            const statData = {};
            for (const k of Object.keys(pdChatVariables || {})) {
              if (k !== 'stat_data') statData[k] = pdChatVariables[k];
            }
            if (typeof pdChatVariables.stat_data === 'string' && pdChatVariables.stat_data.trim()) {
              try {
                const parsed = JSON.parse(pdChatVariables.stat_data);
                if (parsed && typeof parsed === 'object') Object.assign(statData, parsed);
              } catch (e) {}
            } else if (pdChatVariables.stat_data && typeof pdChatVariables.stat_data === 'object') {
              Object.assign(statData, pdChatVariables.stat_data);
            }
            const varEnvelope = Object.assign({ stat_data: statData, initialized_lorebooks: {} }, statData);
            const chatMessageRecord = {
              message_id: 0,
              name: '',
              role: 'assistant',
              is_hidden: false,
              message: raw,
              data: varEnvelope,
              swipe_id: 0,
              swipes: [raw],
              swipes_data: [varEnvelope],
              swipes_info: [{}]
            };

            function scheduleCallback(cb, passData) {
              if (typeof cb !== 'function') return;
              const runner = () => {
                try {
                  const res = passData ? cb(varEnvelope) : cb();
                  if (res && typeof res.then === 'function') {
                    res.then(() => { if (typeof reportHeight === 'function') reportHeight(); }).catch(() => {});
                  }
                } catch (e) {}
              };
              if (pdScriptsReady) {
                setTimeout(() => { runner(); if (typeof reportHeight === 'function') reportHeight(); }, 0);
              } else {
                pdDeferredCallbacks.push(runner);
              }
            }

            function toPathParts(path) {
              if (Array.isArray(path)) return path.map(String);
              if (typeof path !== 'string') return [];
              const parts = [];
              path.replace(/[^.\\[\\]]+|\\[([^\\[\\]]+)\\]/g, (_, bracketed, idx, full) => {
                const token = (bracketed !== undefined ? bracketed : _).replace(/^['"]|['"]$/g, '');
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
            if (!window._) {
              window._ = {
                get: lodashGet,
                set: lodashSet,
                has: (obj, path) => lodashGet(obj, path, Symbol.for('__missing__')) !== Symbol.for('__missing__'),
                cloneDeep: (v) => { try { return JSON.parse(JSON.stringify(v)); } catch (e) { return v; } },
                merge: (target, ...srcs) => Object.assign(target || {}, ...srcs),
                isEmpty: (v) => v == null || (typeof v === 'string' && v.length === 0) || (Array.isArray(v) && v.length === 0) || (typeof v === 'object' && Object.keys(v).length === 0),
                isPlainObject: (v) => v != null && typeof v === 'object' && !Array.isArray(v),
                clamp: (n, lo, hi) => Math.min(Math.max(Number(n) || 0, lo), hi)
              };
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
              GENERATION_ENDED: 'generation_ended'
            };
            window.Mvu = window.Mvu || {
              events: mvuEvents,
              getMvuData: () => varEnvelope,
              parseMessage: () => varEnvelope,
              replaceMvuData: () => {}
            };
            window.getMvuData = window.getMvuData || (() => varEnvelope);
            window.waitGlobalInitialized = window.waitGlobalInitialized || ((name) => Promise.resolve(name && window[name] ? window[name] : window.Mvu));

            window.getCurrentMessageId = () => 0;
            window.getLastMessageId = () => 0;
            window.getMessageId = () => 0;
            window.getVariables = () => varEnvelope;
            window.setVariables = () => {};
            window.getChatMessages = () => [chatMessageRecord];
            window.substitudeMacros = (s) => s;
            window.triggerSlash = () => Promise.resolve('');
            const registerEvent = (ev, cb) => {
              if (typeof cb !== 'function') return;
              const name = String(ev || '').toLowerCase();
              if (name.includes('variable') || name.includes('update') || name.includes('message') || name.includes('chat') || name.includes('init')) {
                scheduleCallback(cb, true);
              }
            };
            window.eventOn = registerEvent;
            window.eventOnce = registerEvent;
            window.eventRemoveListener = () => {};
            window.eventEmit = () => {};
            window.toastr = window.toastr || { info: () => {}, success: () => {}, warning: () => {}, error: () => {} };
            window.TavernHelper = window.TavernHelper || {
              getVariables: () => varEnvelope,
              setVariables: () => {},
              getChatMessages: () => [chatMessageRecord],
              getCurrentMessageId: () => 0,
              getLastMessageId: () => 0,
              substitudeMacros: (s) => s,
              triggerSlash: () => Promise.resolve(''),
              getMvuData: () => varEnvelope,
              eventOn: registerEvent,
              eventOnce: registerEvent,
              eventEmit: () => {}
            };
            window.SillyTavern = window.SillyTavern || {
              getContext: () => ({ chat: [{ mes: raw, variables: [varEnvelope], swipes: [raw], swipe_id: 0 }], chatMetadata: { variables: varEnvelope } })
            };

            if (!window.$) {
              function wrapEls(els) {
                const list = Array.from(els || []).filter(Boolean);
                const api = {
                  length: list.length,
                  get: (i) => (i === undefined ? list : list[i]),
                  each: (fn) => { list.forEach((el, idx) => fn.call(el, idx, el)); return api; },
                  find: (sel) => wrapEls(list.flatMap((el) => Array.from(el.querySelectorAll ? el.querySelectorAll(sel) : []))),
                  text: (v) => v === undefined ? (list[0] ? list[0].textContent : '') : (list.forEach((el) => { el.textContent = v; }), api),
                  html: (v) => v === undefined ? (list[0] ? list[0].innerHTML : '') : (list.forEach((el) => { el.innerHTML = v; }), api),
                  val: (v) => v === undefined ? (list[0] ? list[0].value : '') : (list.forEach((el) => { el.value = v; }), api),
                  attr: (k, v) => v === undefined ? (list[0] ? list[0].getAttribute(k) : null) : (list.forEach((el) => el.setAttribute(k, v)), api),
                  css: (k, v) => {
                    if (typeof k === 'object') { list.forEach((el) => Object.assign(el.style, k)); }
                    else if (v !== undefined) { list.forEach((el) => { el.style[k] = v; }); }
                    return api;
                  },
                  addClass: (c) => { list.forEach((el) => el.classList && el.classList.add(...String(c).split(/\\s+/).filter(Boolean))); return api; },
                  removeClass: (c) => { list.forEach((el) => el.classList && el.classList.remove(...String(c).split(/\\s+/).filter(Boolean))); return api; },
                  toggleClass: (c) => { list.forEach((el) => el.classList && el.classList.toggle(c)); return api; },
                  show: () => { list.forEach((el) => { el.style.display = ''; }); return api; },
                  hide: () => { list.forEach((el) => { el.style.display = 'none'; }); return api; },
                  empty: () => { list.forEach((el) => { el.innerHTML = ''; }); return api; },
                  append: (c) => { list.forEach((el) => { if (typeof c === 'string') el.insertAdjacentHTML('beforeend', c); else if (c instanceof Node) el.appendChild(c); }); return api; },
                  on: (ev, fn) => { list.forEach((el) => el.addEventListener(ev, fn)); return api; },
                  ready: (fn) => { scheduleCallback(fn, false); return api; }
                };
                return api;
              }
              window.$ = window.jQuery = function(sel) {
                if (typeof sel === 'function') { scheduleCallback(sel, false); return wrapEls([document]); }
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

            // Capture DOMContentLoaded / load listeners added by dynamically injected inline status-bar scripts
            const origDocAdd = document.addEventListener.bind(document);
            document.addEventListener = function(type, listener, options) {
              if (type === 'DOMContentLoaded' && typeof listener === 'function') {
                scheduleCallback(listener, false);
                return;
              }
              return origDocAdd(type, listener, options);
            };
            const origWinAdd = window.addEventListener.bind(window);
            window.addEventListener = function(type, listener, options) {
              if ((type === 'load' || type === 'DOMContentLoaded') && typeof listener === 'function') {
                scheduleCallback(listener, false);
                return;
              }
              return origWinAdd(type, listener, options);
            };
          })();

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

          function renderMixed(input) {
            // Unwrap fenced ```html / ```svg blocks directly as live renderable HTML/SVG
            let processed = input.replace(/```(?:html|htm|svg)\\s*\\n([\\s\\S]*?)```/gi, (_, inner) => {
              return '\\n<div class="pd-html-block">' + inner + '</div>\\n';
            });

            // Preserve regular fenced code blocks
            const codeTokens = [];
            processed = processed.replace(/```([a-zA-Z0-9_-]*)\\s*\\n([\\s\\S]*?)```/g, (_, lang, code) => {
              const token = '%%CODE_BLOCK_' + codeTokens.length + '%%';
              codeTokens.push('<pre><code>' + escapeHtml(code.trimEnd()) + '</code></pre>');
              return '\\n' + token + '\\n';
            });

            // Normalize embedded full HTML documents (from SillyTavern/Tavo status-bar regexes) into embeddable fragments
            processed = processed.replace(/<!DOCTYPE[^>]*>/gi, '');
            processed = processed.replace(/<html[^>]*>([\\s\\S]*?)<\\/html>/gi, (_, inner) => {
              return inner.replace(/<\\/?(?:head|body)[^>]*>/gi, '');
            });

            // Protect standalone HTML/style/script/svg blocks from paragraph wrapping
            const htmlBlockTags = ['script', 'style', 'div', 'table', 'details', 'section', 'article', 'svg', 'blockquote', 'header', 'footer', 'iframe', 'main', 'nav', 'form'];
            const htmlTokens = [];
            for (const tag of htmlBlockTags) {
              const re = new RegExp('<' + tag + '(?:\\\\s[^>]*)?>[\\\\s\\\\S]*?<\\\\/' + tag + '>', 'gi');
              processed = processed.replace(re, (match) => {
                const token = '%%HTML_BLOCK_' + htmlTokens.length + '%%';
                htmlTokens.push(match);
                return '\\n' + token + '\\n';
              });
            }

            // Convert Markdown tables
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

            // Line-by-line Markdown blocks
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
              if (/^%%(HTML|CODE)_BLOCK_\\d+%%$/.test(trimmed) || trimmed.startsWith('<table>')) {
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

            // Recursively expand nested HTML_BLOCK / CODE_BLOCK tokens (e.g., <style>/<script> nested inside <div>)
            for (let pass = 0; pass < 12; pass++) {
              const before = html;
              html = html.replace(/%%HTML_BLOCK_(\\d+)%%/g, (_, idx) => htmlTokens[Number(idx)] || '');
              html = html.replace(/%%CODE_BLOCK_(\\d+)%%/g, (_, idx) => codeTokens[Number(idx)] || '');
              if (html === before) break;
            }
            return html;
          }

          const rootEl = document.getElementById('root');
          rootEl.innerHTML = renderMixed(raw);

          // Safely execute inline <script> tags produced by status-bar regexes (innerHTML alone skips scripts).
          // Supports both classic scripts and <script type="module"> with top-level `await waitGlobalInitialized('Mvu')`.
          const inlineScripts = Array.from(rootEl.querySelectorAll('script'));
          for (const oldScript of inlineScripts) {
            try {
              const newScript = document.createElement('script');
              const hasSrc = oldScript.hasAttribute('src');
              for (const attr of oldScript.attributes) {
                if (!hasSrc && attr.name.toLowerCase() === 'type' && attr.value.toLowerCase() === 'module') {
                  continue; // Run inline module scripts inside an async IIFE so about:blank WKWebView never blocks them
                }
                newScript.setAttribute(attr.name, attr.value);
              }
              if (!hasSrc && oldScript.textContent) {
                let code = oldScript.textContent;
                // Strip ES module import/export statements that would fail outside an HTTP origin
                code = code.replace(/^\\s*import\\s+[^;\\n]+;?\\s*$/gm, '');
                code = code.replace(/^\\s*export\\s+(?:default\\s+)?/gm, '');
                newScript.textContent = '(async function() { try {\\n' + code + '\\n} catch(e) {} })();';
              }
              oldScript.parentNode.replaceChild(newScript, oldScript);
            } catch (e) {}
          }

          // Flush captured DOMContentLoaded / load / MVU callbacks so status-bar scripts populate fields immediately
          pdScriptsReady = true;
          while (pdDeferredCallbacks.length > 0) {
            const cb = pdDeferredCallbacks.shift();
            try { cb(); } catch (e) {}
          }

          function reportHeight() {
            const root = document.getElementById('root');
            const h = Math.ceil(Math.max(root.scrollHeight, document.body.scrollHeight));
            if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.heightUpdate) {
              window.webkit.messageHandlers.heightUpdate.postMessage(h);
            }
          }

          reportHeight();
          setTimeout(reportHeight, 80);
          setTimeout(reportHeight, 260);
          setTimeout(reportHeight, 650);
          if (typeof ResizeObserver !== 'undefined') {
            new ResizeObserver(reportHeight).observe(document.getElementById('root'));
          }
          if (typeof MutationObserver !== 'undefined') {
            new MutationObserver(reportHeight).observe(document.getElementById('root'), { childList: true, subtree: true, characterData: true });
          }
          document.addEventListener('toggle', reportHeight, true);
        </script>
        </body>
        </html>
        """
    }
}
