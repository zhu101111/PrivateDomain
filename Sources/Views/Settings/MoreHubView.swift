import SwiftUI

struct MoreHubView: View {
    @EnvironmentObject private var store: TavernStore
    let onDismiss: () -> Void
    let onStartSession: (ChatSession) -> Void

    @State private var showingUniversalImporter: Bool = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        APIConnectionListView()
                    } label: {
                        moreRow(title: "模型与服务", detail: store.resolvedAPIDisplayLabel())
                    }
                }

                Section {
                    NavigationLink {
                        CharacterLibraryView(onStartSession: onStartSession)
                    } label: {
                        moreRow(title: "角色", detail: "\(store.workspace.characters.count)")
                    }
                    NavigationLink {
                        PersonaListView()
                    } label: {
                        moreRow(title: "用户身份", detail: store.resolvedPersona().name)
                    }
                    NavigationLink {
                        ThemeListView()
                    } label: {
                        moreRow(title: "主题", detail: store.resolvedTheme().name)
                    }
                }

                Section {
                    NavigationLink {
                        PresetListView()
                    } label: {
                        moreRow(title: "预设", detail: store.resolvedPreset().name)
                    }
                    NavigationLink {
                        LorebookListView()
                    } label: {
                        moreRow(title: "世界书", detail: "\(store.workspace.lorebooks.count)")
                    }
                    NavigationLink {
                        RegexListView()
                    } label: {
                        moreRow(title: "正则", detail: "\(store.workspace.regexScripts.count)")
                    }
                    NavigationLink {
                        QuickPhrasesEditorView()
                    } label: {
                        moreRow(title: "快捷输入短语", detail: "\(store.workspace.quickPhrases.count)")
                    }
                }

                Section {
                    Button {
                        showingUniversalImporter = true
                    } label: {
                        HStack {
                            Label("万能导入酒馆文件", systemImage: "tray.and.arrow.down.fill")
                                .foregroundColor(Color(hex: "#F59E0B"))
                            Spacer()
                            Text("PNG / JSON / CHARX / JSONL / THM")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }

                    NavigationLink {
                        AppSettingsSubView()
                    } label: {
                        moreRow(title: "设置", detail: "")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("更多")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(action: onDismiss) {
                        Image(systemName: "chevron.left")
                    }
                }
            }
            .sheet(isPresented: $showingUniversalImporter) {
                TavernFilePicker(allowsMultipleSelection: true) { urls in
                    Task {
                        for u in urls {
                            await store.handleIncomingFileURL(u)
                        }
                    }
                }
            }
        }
    }

    private func moreRow(title: String, detail: String) -> some View {
        HStack {
            Text(title)
                .font(.body)
            Spacer()
            if !detail.isEmpty {
                Text(detail)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 3)
    }
}

struct AppSettingsSubView: View {
    @EnvironmentObject private var store: TavernStore

    private var appVersionText: String {
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "2"
        return "v\(ver) (Build \(build))"
    }

    var body: some View {
        List {
            Section("通用") {
                Toggle("自动折叠 <think> 思考过程", isOn: $store.workspace.autoCollapseThinking)
                    .onChange(of: store.workspace.autoCollapseThinking) { _ in store.scheduleSave() }
                Toggle("聊天顶部显示模型与 Token 估算", isOn: $store.workspace.showTokenCounter)
                    .onChange(of: store.workspace.showTokenCounter) { _ in store.scheduleSave() }
            }

            Section("数据与统计") {
                NavigationLink {
                    GlobalUsageStatsView()
                } label: {
                    Text("使用统计")
                }
                NavigationLink {
                    BackupStorageView()
                } label: {
                    HStack {
                        Text("存储空间与备份恢复")
                        Spacer()
                        Text(store.storageStats.formattedTotal)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                NavigationLink {
                    TrashBinView()
                } label: {
                    HStack {
                        Text("最近删除")
                        Spacer()
                        let trashCount = store.workspace.deletedSessions.count + store.workspace.deletedCharacters.count
                        if trashCount > 0 {
                            Text("\(trashCount)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }

            Section("支持导入的酒馆文件格式") {
                formatLine("PNG / JSON / CHARX / ZIP", "CCv1 / CCv2 / CCv3 角色卡（含内嵌世界书与多开场白）")
                formatLine("JSON（世界书）", "SillyTavern World Info 关键词 / 正则 / 递归触发")
                formatLine("JSON（预设）", "SillyTavern / Tavo 采样参数与 Prompt 块排序")
                formatLine("JSON（正则）", "用户输入 / AI 输出 / 提示词实时正则清洗脚本")
                formatLine("JSONL（聊天记录）", "SillyTavern 聊天存档与多候选 Swipes 双向导入导出")
                formatLine("THM（主题）", "背景、配色、字号、圆角与 CSS 主题文件")
                formatLine("URL 直链", "Chub.ai 角色页及公开 PNG / JSON / CHARX 链接")
            }

            Section("关于私人邻域") {
                HStack {
                    Text("版本号")
                    Spacer()
                    Text(appVersionText)
                        .foregroundColor(.secondary)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func formatLine(_ tag: String, _ desc: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(tag)
                .font(.caption.weight(.bold))
                .foregroundColor(Color(hex: "#C084FC"))
            Text(desc)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 2)
    }
}

private struct GlobalUsageStatsView: View {
    @EnvironmentObject private var store: TavernStore

    var body: some View {
        let totalMessages = store.workspace.sessions.reduce(0) { $0 + $1.messages.count }
        let totalChars = store.workspace.sessions.reduce(0) { acc, s in
            acc + s.messages.reduce(0) { $0 + $1.content.count }
        }

        List {
            Section("总览") {
                statRow("角色总数", "\(store.workspace.characters.count)")
                statRow("活跃对话", "\(store.workspace.sessions.count)")
                statRow("累计消息数", "\(totalMessages) 条")
                statRow("累计互动字数", "\(totalChars) 字")
                statRow("世界书 / 预设 / 正则", "\(store.workspace.lorebooks.count) / \(store.workspace.presets.count) / \(store.workspace.regexScripts.count)")
                statRow("聊天 API / 智能路由", "\(store.workspace.apiConnections.count) / \(store.workspace.apiRoutes.count)")
            }
        }
        .navigationTitle("使用统计")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func statRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundColor(.secondary)
                .monospacedDigit()
        }
    }
}

private struct TrashBinView: View {
    @EnvironmentObject private var store: TavernStore
    @State private var confirmEmpty: Bool = false

    var body: some View {
        List {
            if store.workspace.deletedSessions.isEmpty && store.workspace.deletedCharacters.isEmpty {
                EmptyStateCard(
                    icon: "trash.slash",
                    title: "最近删除为空",
                    subtitle: "删除的会话与角色会暂时保留在这里，方便随时误删找回。"
                )
                .listRowBackground(Color.clear)
            } else {
                if !store.workspace.deletedSessions.isEmpty {
                    Section("已删除的对话（\(store.workspace.deletedSessions.count)）") {
                        ForEach(store.workspace.deletedSessions) { session in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(session.title).font(.subheadline.weight(.semibold))
                                    Text("\(session.messages.count) 条消息").font(.caption2).foregroundColor(.secondary)
                                }
                                Spacer()
                                Button("还原") {
                                    store.restoreDeletedSession(id: session.id)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                }

                if !store.workspace.deletedCharacters.isEmpty {
                    Section("已删除的角色（\(store.workspace.deletedCharacters.count)）") {
                        ForEach(store.workspace.deletedCharacters) { card in
                            HStack {
                                AvatarView(fileName: card.avatarFileName, fallbackTitle: card.displayName, size: 36, shape: .circle)
                                Text(card.displayName).font(.subheadline.weight(.semibold))
                                Spacer()
                                Button("还原") {
                                    store.restoreDeletedCharacter(id: card.id)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("最近删除")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !store.workspace.deletedSessions.isEmpty || !store.workspace.deletedCharacters.isEmpty {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("清空", role: .destructive) {
                        confirmEmpty = true
                    }
                }
            }
        }
        .alert("确认永久清空最近删除？", isPresented: $confirmEmpty) {
            Button("取消", role: .cancel) {}
            Button("永久清空", role: .destructive) {
                store.emptyTrash()
            }
        }
    }
}
