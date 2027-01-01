import SwiftUI

struct ChatSessionConfigSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss

    let sessionId: UUID
    @State private var isSummarizing: Bool = false
    @State private var showingImporter: Bool = false
    @State private var exportURL: IdentifiableExportURL?

    private var sessionIndex: Int? {
        store.workspace.sessions.firstIndex(where: { $0.id == sessionId })
    }

    var body: some View {
        NavigationStack {
            if let idx = sessionIndex {
                Form {
                    Section("会话基础信息") {
                        TextField("会话标题", text: $store.workspace.sessions[idx].title)
                        Picker("API 连接", selection: $store.workspace.sessions[idx].apiConnectionId) {
                            Text("跟随全局默认").tag(UUID?.none)
                            ForEach(store.workspace.apiConnections) { conn in
                                Text("\(conn.name) (\(conn.modelName))").tag(Optional(conn.id))
                            }
                        }
                        Picker("聊天预设", selection: $store.workspace.sessions[idx].presetId) {
                            Text("跟随默认").tag(UUID?.none)
                            ForEach(store.workspace.presets) { preset in
                                Text(preset.name).tag(Optional(preset.id))
                            }
                        }
                        Picker("用户身份 (Persona)", selection: $store.workspace.sessions[idx].personaId) {
                            Text("跟随默认").tag(UUID?.none)
                            ForEach(store.workspace.personas) { persona in
                                Text(persona.name).tag(Optional(persona.id))
                            }
                        }
                        if store.workspace.sessions[idx].instantChat {
                            Label("④ 即时聊天 · 本对话已锁定", systemImage: "lock.fill")
                        } else {
                            Picker("聊天主题", selection: $store.workspace.sessions[idx].themeId) {
                                Text("跟随默认").tag(UUID?.none)
                                ForEach(store.regularThemes) { theme in
                                    Text(theme.name).tag(Optional(theme.id))
                                }
                            }
                        }
                    }

                    Section("挂载世界书（独立于全局世界书）") {
                        if store.workspace.lorebooks.isEmpty {
                            Text("暂无世界书，可在「工坊」创建或导入。")
                                .foregroundColor(.secondary)
                        } else {
                            ForEach(store.workspace.lorebooks) { book in
                                let attached = store.workspace.sessions[idx].attachedLorebookIds.contains(book.id)
                                Toggle(isOn: Binding(
                                    get: { attached },
                                    set: { enabled in
                                        if enabled {
                                            if !store.workspace.sessions[idx].attachedLorebookIds.contains(book.id) {
                                                store.workspace.sessions[idx].attachedLorebookIds.append(book.id)
                                            }
                                        } else {
                                            store.workspace.sessions[idx].attachedLorebookIds.removeAll { $0 == book.id }
                                        }
                                        store.scheduleSave()
                                    }
                                )) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(book.name)
                                        Text("\(book.entries.count) 条条目")
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    }
                                }
                            }
                        }
                    }

                    Section("长记忆与剧情摘要") {
                        TextEditor(text: Binding(
                                get: { store.workspace.sessions[idx].branchMemorySummary },
                                set: { store.saveManualMemorySummary(in: sessionId, content: $0) }
                            ))
                            .frame(minHeight: 96)
                        Button {
                            isSummarizing = true
                            Task {
                                await store.generateMemorySummary(for: sessionId)
                                isSummarizing = false
                            }
                        } label: {
                            HStack {
                                if isSummarizing {
                                    ProgressView()
                                        .padding(.trailing, 6)
                                }
                                Text(isSummarizing ? "正在总结近期剧情…" : "使用当前模型一键总结近期剧情")
                            }
                        }
                        .disabled(isSummarizing)
                    }

                    Section("作者注释（Author's Note）") {
                        TextEditor(text: $store.workspace.sessions[idx].authorNote)
                            .frame(minHeight: 72)
                        Stepper("插入深度：距末尾 \(store.workspace.sessions[idx].authorNoteDepth) 条", value: $store.workspace.sessions[idx].authorNoteDepth, in: 0...20)
                    }

                    Section("聊天记录导入 / 导出") {
                        Button {
                            exportCurrentJSONL(session: store.workspace.sessions[idx])
                        } label: {
                            Label("导出为 SillyTavern .jsonl", systemImage: "square.and.arrow.up")
                        }
                        Button {
                            showingImporter = true
                        } label: {
                            Label("导入 .jsonl 覆盖当前聊天记录", systemImage: "square.and.arrow.down")
                        }
                    }
                }
                .navigationTitle("对话高级设置")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("完成") {
                            store.scheduleSave()
                            dismiss()
                        }
                    }
                }
                .sheet(isPresented: $showingImporter) {
                    TavernFilePicker(allowsMultipleSelection: false) { urls in
                        guard let u = urls.first else { return }
                        Task {
                            let accessed = u.startAccessingSecurityScopedResource()
                            defer { if accessed { u.stopAccessingSecurityScopedResource() } }
                            if let data = try? Data(contentsOf: u) {
                                do {
                                    try store.importRawData(data, fileName: u.lastPathComponent, targetSessionId: sessionId)
                                } catch {
                                    store.showToast(error.localizedDescription, isError: true)
                                }
                            }
                        }
                    }
                }
                .sheet(item: $exportURL) { item in
                    ShareFileSheet(url: item.url)
                }
            }
        }
    }

    private func exportCurrentJSONL(session: ChatSession) {
        let charName = store.resolvedCharacter(id: session.primaryCharacterId, in: session)?.displayName ?? session.title
        let userName = store.resolvedPersona(for: session).name
        do {
            let data = try TavernFormatParser.exportChatJSONL(session: session, characterName: charName, userName: userName)
            let url = try store.storage.writeTemporaryExportFile(data: data, fileName: "\(session.title).jsonl")
            exportURL = IdentifiableExportURL(url: url)
        } catch {
            store.showToast("导出失败：\(error.localizedDescription)", isError: true)
        }
    }
}
