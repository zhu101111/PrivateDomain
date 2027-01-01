import SwiftUI

struct LorebookListView: View {
    @EnvironmentObject private var store: TavernStore
    @State private var showingImporter: Bool = false
    @State private var showingCreateAlert: Bool = false
    @State private var newBookName: String = ""

    var body: some View {
        List {
            if store.workspace.lorebooks.isEmpty {
                EmptyStateCard(
                    icon: "book.closed.fill",
                    title: "暂无世界书",
                    subtitle: "支持导入 SillyTavern 世界书 JSON，或新建一本属于你的世界设定集。"
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(store.workspace.lorebooks) { book in
                    NavigationLink {
                        LorebookDetailView(lorebookId: book.id)
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(book.name)
                                        .font(.headline)
                                    if book.isGlobalActive {
                                        Text("全局生效")
                                            .font(.caption2.weight(.semibold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.accentColor.opacity(0.18))
                                            .foregroundColor(.accentColor)
                                            .clipShape(Capsule())
                                    }
                                    if let owner = store.workspace.characters.first(where: { $0.allVersions.contains { $0.allBoundLorebookIds.contains(book.id) } }) {
                                        Text("专属 · \(owner.displayName)")
                                            .font(.caption2.weight(.semibold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(TavoPalette.champagne.opacity(0.14))
                                            .foregroundColor(TavoPalette.champagne)
                                            .clipShape(Capsule())
                                    }
                                }
                                Text("\(book.entries.count) 条条目 · 扫描深度 \(book.scanDepth) · 预算 \(book.tokenBudget) tok")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            store.deleteLorebook(id: book.id)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .navigationTitle("世界书")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        newBookName = ""
                        showingCreateAlert = true
                    } label: {
                        Label("新建世界书", systemImage: "plus")
                    }
                    Button {
                        showingImporter = true
                    } label: {
                        Label("导入世界书 JSON", systemImage: "square.and.arrow.down")
                    }
                } label: {
                    Image(systemName: "plus.circle.fill")
                }
            }
        }
        .alert("新建世界书", isPresented: $showingCreateAlert) {
            TextField("世界书名称", text: $newBookName)
            Button("取消", role: .cancel) {}
            Button("创建") {
                let name = newBookName.trimmingCharacters(in: .whitespacesAndNewlines)
                let book = Lorebook(name: name.isEmpty ? "新建世界书" : name)
                store.upsertLorebook(book)
            }
        }
        .sheet(isPresented: $showingImporter) {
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

struct LorebookDetailView: View {
    @EnvironmentObject private var store: TavernStore
    let lorebookId: UUID

    @State private var editingEntry: LorebookEntry?
    @State private var isCreatingEntry: Bool = false
    @State private var testQueryText: String = ""
    @State private var exportURL: IdentifiableExportURL?

    private var bookIndex: Int? {
        store.workspace.lorebooks.firstIndex(where: { $0.id == lorebookId })
    }

    var body: some View {
        Group {
            if let idx = bookIndex {
                let book = store.workspace.lorebooks[idx]
                Form {
                    Section("基础配置") {
                        TextField("世界书名称", text: $store.workspace.lorebooks[idx].name)
                        Toggle("全局生效（所有对话自动启用）", isOn: $store.workspace.lorebooks[idx].isGlobalActive)
                        Toggle("启用递归扫描", isOn: $store.workspace.lorebooks[idx].recursiveScanning)
                        Stepper("扫描近期消息深度：\(book.scanDepth) 条", value: $store.workspace.lorebooks[idx].scanDepth, in: 1...30)
                        Stepper("Token 预算：\(book.tokenBudget)", value: $store.workspace.lorebooks[idx].tokenBudget, in: 200...8000, step: 100)
                    }

                    Section("关键词触发测试台") {
                        TextField("输入一段对话测试会触发哪些条目…", text: $testQueryText)
                        if !testQueryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            let matched = LorebookMatcher.match(lorebooks: [book], recentMessages: [testQueryText])
                            Text("命中 \(matched.totalCount) 条：\((matched.beforeChar + matched.afterChar + matched.atDepth).map { $0.displayTitle }.joined(separator: "、"))")
                                .font(.caption)
                                .foregroundColor(.accentColor)
                        }
                    }

                    Section("条目列表（\(book.entries.count)）") {
                        Button {
                            isCreatingEntry = true
                            editingEntry = LorebookEntry()
                        } label: {
                            Label("新增设定条目", systemImage: "plus.circle")
                        }

                        ForEach(book.entries) { entry in
                            Button {
                                isCreatingEntry = false
                                editingEntry = entry
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(entry.displayTitle)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundColor(entry.isEnabled ? .primary : .secondary)
                                        Spacer()
                                        if entry.isConstant {
                                            Text("常驻")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundColor(.orange)
                                        }
                                        Text(entry.position.displayTitle)
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    }
                                    if !entry.keys.isEmpty {
                                        Text("关键词：\(entry.keys.joined(separator: ", "))")
                                            .font(.caption)
                                            .foregroundColor(.accentColor)
                                            .lineLimit(1)
                                    }
                                    Text(entry.content)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .lineLimit(2)
                                }
                            }
                            .swipeActions {
                                Button(role: .destructive) {
                                    store.workspace.lorebooks[idx].entries.removeAll { $0.id == entry.id }
                                    store.scheduleSave()
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
                .navigationTitle(book.name)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            do {
                                let data = try TavernFormatParser.exportLorebookJSON(book)
                                let url = try store.storage.writeTemporaryExportFile(data: data, fileName: "\(book.name).json")
                                exportURL = IdentifiableExportURL(url: url)
                            } catch {
                                store.showToast("导出失败：\(error.localizedDescription)", isError: true)
                            }
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                }
                .onDisappear {
                    store.scheduleSave()
                }
                .sheet(item: $editingEntry) { entry in
                    LorebookEntryEditorSheet(entry: entry) { saved in
                        if isCreatingEntry {
                            store.workspace.lorebooks[idx].entries.append(saved)
                        } else if let eIdx = store.workspace.lorebooks[idx].entries.firstIndex(where: { $0.id == saved.id }) {
                            store.workspace.lorebooks[idx].entries[eIdx] = saved
                        }
                        store.scheduleSave()
                    }
                }
                .sheet(item: $exportURL) { item in
                    ShareFileSheet(url: item.url)
                }
            }
        }
    }
}

private struct LorebookEntryEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var entry: LorebookEntry
    @State private var keysText: String = ""
    @State private var secondaryKeysText: String = ""
    let onSave: (LorebookEntry) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("触发条件") {
                    TextField("条目备注名", text: $entry.comment)
                    TextField("主关键词（逗号分隔）", text: $keysText)
                    Toggle("常驻注入（无需关键词即可触发）", isOn: $entry.isConstant)
                    Toggle("启用此条目", isOn: $entry.isEnabled)
                    Toggle("使用正则匹配关键词", isOn: $entry.useRegex)
                    Toggle("区分大小写", isOn: $entry.caseSensitive)
                    Toggle("需同时命中次关键词", isOn: $entry.isSelective)
                    if entry.isSelective {
                        TextField("次关键词（逗号分隔）", text: $secondaryKeysText)
                    }
                }

                Section("插入位置与排序") {
                    Picker("注入位置", selection: $entry.position) {
                        ForEach(LorebookPosition.allCases, id: \.self) { pos in
                            Text(pos.displayTitle).tag(pos)
                        }
                    }
                    if entry.position == .atDepth {
                        Stepper("距聊天末尾深度：\(entry.depth)", value: $entry.depth, in: 0...20)
                    }
                    Stepper("排序权重 (Order)：\(entry.insertionOrder)", value: $entry.insertionOrder, in: 0...999, step: 10)
                }

                Section("条目设定内容（支持 {{char}} / {{user}} 宏）") {
                    TextEditor(text: $entry.content)
                        .frame(minHeight: 150)
                }
            }
            .navigationTitle("编辑世界书条目")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        var copy = entry
                        copy.keys = splitKeys(keysText)
                        copy.secondaryKeys = splitKeys(secondaryKeysText)
                        onSave(copy)
                        dismiss()
                    }
                }
            }
            .onAppear {
                keysText = entry.keys.joined(separator: ", ")
                secondaryKeysText = entry.secondaryKeys.joined(separator: ", ")
            }
        }
    }

    private func splitKeys(_ raw: String) -> [String] {
        raw.replacingOccurrences(of: "，", with: ",")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
