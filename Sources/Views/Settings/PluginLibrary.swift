import SwiftUI
import UniformTypeIdentifiers

struct PluginLibrary: View {
    @ObservedObject private var library = LocalPlugins.shared
    @State private var importing = false
    @State private var issue = ""
    var body: some View {
        List {
            Section {
                Button("导入本地 JS 文件") { importing = true }
                Button("添加示例插件") {
                    library.items.append(LocalPlugin(name: "括号工具与字数统计", code: LocalPlugin.sample))
                }.disabled(library.items.contains { $0.code == LocalPlugin.sample })
                if !issue.isEmpty { Text(verbatim: issue).foregroundStyle(.red) }
            } footer: {
                Text("仅启用可信脚本。插件对所有会话生效，可修改将要发送的普通消息。状态栏可读取最新角色正文和会话状态。不会提供密钥、导演指令或认知修改原文。插件独立保存在这台设备。")
            }
            Section("已导入 · 左滑删除") {
                ForEach($library.items) { $item in
                    VStack(alignment: .leading) {
                        Toggle(item.name, isOn: $item.enabled)
                        DisclosureGroup("查看源码") {
                            Text(verbatim: item.code).font(.system(.caption,design:.monospaced)).textSelection(.enabled)
                        }
                    }
                }.onDelete { library.items.remove(atOffsets: $0) }
            }
            Section("编写插件") {
                Text("按需实现以下函数，返回纯文本。tool 从输入框左侧的加号调用并修改草稿。beforeSend 按列表顺序处理普通消息。status 在输入框上方显示一行状态。")
                Text(verbatim: LocalPlugin.sample).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            }
        }
        .navigationTitle("本地插件")
        .fileImporter(isPresented: $importing, allowedContentTypes: [UTType(filenameExtension: "js") ?? .data]) { result in
            do { try library.install(result.get()); issue = "" }
            catch { issue = error.localizedDescription }
        }
    }
}

struct PluginStrip: View {
    let session: ChatSession
    let plugins: [LocalPlugin]
    @State private var lines: [String] = []
    private var latest: ChatMessage? {
        session.activeBranchMessages().last { $0.role == .assistant && !$0.isHiddenFromPrompt }
    }
    private var key: String {
        "\(session.id)-\(latest?.id.uuidString ?? "")-\(latest?.content.hashValue ?? 0)-\(session.chatVariables["stat_data"]?.hashValue ?? 0)-\(plugins.map(\.id))"
    }
    var body: some View {
        VStack(alignment: .leading) {
            ForEach(lines.indices, id: \.self) { i in
                Text(verbatim: lines[i]).lineLimit(2).font(.caption).foregroundStyle(.secondary)
            }
        }.task(id: key) {
            lines = []
            let msg = latest
            for plugin in plugins {
                guard !Task.isCancelled else { return }
                do {
                    let value = try await PluginRunner().run(plugin, hook: .status,
                        text: RegexEngine.storyDisplay(msg?.content ?? ""), speaker: msg?.senderName ?? "",
                        state: session.chatVariables["stat_data"] ?? "{}")
                    if !Task.isCancelled, let value, !value.isEmpty { lines.append(String(value.prefix(240))) }
                } catch {
                    if !Task.isCancelled { lines.append(plugin.name + " · " + error.localizedDescription) }
                }
            }
        }
    }
}
