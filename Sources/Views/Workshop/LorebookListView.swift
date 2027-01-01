import SwiftUI

private enum LorebookScopeFilter: String, CaseIterable {
    case all = "全部"
    case global = "全局"
    case shared = "共用"
    case unbound = "未关联"
}

struct LorebookListView: View {
    @EnvironmentObject private var store: TavernStore
    @State private var showingImporter: Bool = false
    @State private var showingCreateAlert: Bool = false
    @State private var newBookName: String = ""
    @State private var scopeFilter: LorebookScopeFilter = .all
    @State private var searchText: String = ""

    private var groupedBooks: [(title: String, books: [Lorebook])] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = store.workspace.lorebooks.filter { book in
            let owners = store.lorebookOwnerIds(for: book.id)
            switch scopeFilter {
            case .all: break
            case .global: if !book.isGlobalActive { return false }
            case .shared: if owners.count < 2 { return false }
            case .unbound: if book.isGlobalActive || !owners.isEmpty { return false }
            }
            guard !q.isEmpty else { return true }
            return book.name.localizedCaseInsensitiveContains(q)
                || (book.normalizedWorldLabel?.localizedCaseInsensitiveContains(q) ?? false)
        }
        var groups: [String: [Lorebook]] = [:]
        for book in filtered {
            let key: String
            if let wl = book.normalizedWorldLabel { key = wl }
            else if book.isGlobalActive { key = "通用 / 全局" }
            else { key = "未分组" }
            groups[key, default: []].append(book)
        }
        return groups.keys.sorted { a, b in
            if a == "未分组" { return false }
            if b == "未分组" { return true }
            if a == "通用 / 全局" { return true }
            if b == "通用 / 全局" { return false }
            return a < b
        }.map { ($0, groups[$0] ?? []) }
    }

    var body: some View {
        List {
            if !store.workspace.lorebooks.isEmpty {
                Picker("筛选", selection: $scopeFilter) {
                    ForEach(LorebookScopeFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
            }

            if store.workspace.lorebooks.isEmpty {
                EmptyStateCard(
                    icon: "book.closed.fill",
                    title: "暂无世界书",
                    subtitle: "支持导入 SillyTavern 世界书 JSON，或新建一本属于你的世界设定集。"
                )
                .listRowBackground(Color.clear)
            } else if groupedBooks.isEmpty {
                Text("当前筛选下没有世界书")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                ForEach(groupedBooks, id: \.title) { section in
                    Section("\(section.title)（\(section.books.count)）") {
                        ForEach(section.books) { book in
                            let owners = store.lorebookOwnerIds(for: book.id)
                            NavigationLink {
                                LorebookDetailView(lorebookId: book.id)
                            } label: {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack(spacing: 6) {
                                            Text(book.name)
                                                .font(.headline)
                                                .lineLimit(1)
                                            if book.isGlobalActive {
                                                Text("全局")
                                                    .font(.caption2.weight(.semibold))
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(Color.accentColor.opacity(0.18))
                                                    .foregroundColor(.accentColor)
                                                    .clipShape(Capsule())
                                            } else if owners.count >= 2 {
                                                Text("共用 · \(owners.count)人")
                                                    .font(.caption2.weight(.semibold))
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(TavoPalette.champagne.opacity(0.16))
                                                    .foregroundColor(TavoPalette.champagne)
                                                    .clipShape(Capsule())
                                            } else if let firstId = owners.first, let owner = store.character(for: firstId) {
                                                Text("专属 · \(owner.displayName)")
                                                    .font(.caption2.weight(.semibold))
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(TavoPalette.champagne.opacity(0.14))
                                                    .foregroundColor(TavoPalette.champagne)
                                                    .clipShape(Capsule())
                                            } else {
                                                Text("未关联")
                                                    .font(.caption2.weight(.semibold))
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(TavoPalette.lamplight.opacity(0.14))
                                                    .foregroundColor(TavoPalette.lamplight)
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
            }
        }
        .searchable(text: $searchText, prompt: "搜索世界书或世界观")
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
    @State private var showingWorldSheet: Bool = false
    @State private var showingCharBinder: Bool = false

    private var bookIndex: Int? {
        store.workspace.lorebooks.firstIndex(where: { $0.id == lorebookId })
    }

    var body: some View {
        Group {
            if let idx = bookIndex {
                let book = store.workspace.lorebooks[idx]
                let owners = store.lorebookOwnerIds(for: book.id)
                Form {
                    Section {
                        TextField("世界书名称", text: $store.workspace.lorebooks[idx].name)
                        Button {
                            showingWorldSheet = true
                            Haptics.selection()
                        } label: {
                            HStack {
                                Label("所属世界观", systemImage: "globe.asia.australia")
                                    .foregroundColor(.primary)
                                Spacer()
                                Text(book.normalizedWorldLabel ?? "未设置")
                                    .foregroundColor(book.normalizedWorldLabel == nil ? .secondary : TavoPalette.lamplight)
                            }
                        }
                        Toggle("全局生效（所有对话自动启用）", isOn: $store.workspace.lorebooks[idx].isGlobalActive)
                        if book.isGlobalActive {
                            Text("仅建议对通用文风/规则书开启全局；含具体世界设定的书请关掉全局并关联对应角色。")
                                .font(.caption)
                                .foregroundColor(TavoPalette.lamplight)
                        }
                        Toggle("启用递归扫描", isOn: $store.workspace.lorebooks[idx].recursiveScanning)
                        Stepper("扫描近期消息深度：\(book.scanDepth) 条", value: $store.workspace.lorebooks[idx].scanDepth, in: 1...30)
                        Stepper("Token 预算：\(book.tokenBudget)", value: $store.workspace.lorebooks[idx].tokenBudget, in: 200...8000, step: 100)
                    } header: {
                        Text("基础配置")
                    }

                    Section {
                        Button {
                            showingCharBinder = true
                            Haptics.selection()
                        } label: {
                            HStack {
                                Label("关联角色（多选）", systemImage: "person.2")
                                    .foregroundColor(.primary)
                                Spacer()
                                Text(owners.isEmpty ? "未关联" : "已关联 \(owners.count) 位角色")
                                    .foregroundColor(owners.isEmpty ? TavoPalette.lamplight : TavoPalette.champagne)
                            }
                        }
                    } footer: {
                        Text("多人共用同一本世界书仅保存 UUID 引用，世界书正文只存一份，零空间翻倍。")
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
                .sheet(isPresented: $showingWorldSheet) {
                    WorldLabelSheet(
                        title: "设置世界书世界观",
                        existingLabels: store.allWorldLabels(),
                        currentLabel: book.normalizedWorldLabel,
                        onSave: { store.setLorebookWorldLabel($0, for: book.id) }
                    )
                }
                .sheet(isPresented: $showingCharBinder) {
                    LorebookCharacterBinderSheet(lorebookId: book.id)
                        .presentationDetents([.medium, .large])
                }
            }
        }
    }
}

private struct LorebookCharacterBinderSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let lorebookId: UUID

    @State private var selectedIds: Set<UUID> = []
    @State private var query: String = ""
    @State private var selectedWorld: String?
    @State private var syncAllVersions: Bool = false

    private var bookWorldLabel: String? {
        store.lorebook(for: lorebookId)?.normalizedWorldLabel
    }

    private var worldFilterOptions: [String] {
        store.allWorldLabels()
    }

    private var filteredCharacters: [CharacterCard] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.workspace.characters.filter { card in
            if let sw = selectedWorld {
                if sw == "__unlabeled__" {
                    if card.normalizedWorldLabel != nil { return false }
                } else if card.normalizedWorldLabel != sw {
                    return false
                }
            }
            guard !q.isEmpty else { return true }
            return card.displayName.localizedCaseInsensitiveContains(q)
                || card.name.localizedCaseInsensitiveContains(q)
                || (card.normalizedWorldLabel?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if !worldFilterOptions.isEmpty {
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                worldChip(title: "全部", value: nil)
                                ForEach(worldFilterOptions, id: \.self) { label in
                                    worldChip(title: label, value: label)
                                }
                                worldChip(title: "未分组", value: "__unlabeled__")
                            }
                            .padding(.vertical, 2)
                        }
                        .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                    }
                }

                Section {
                    Toggle("同步到该角色所有版本卡", isOn: $syncAllVersions)
                    if let wl = bookWorldLabel {
                        Button {
                            let sameWorldIds = store.workspace.characters
                                .filter { $0.normalizedWorldLabel == wl }
                                .map(\.id)
                            selectedIds.formUnion(sameWorldIds)
                            Haptics.selection()
                        } label: {
                            Label("全选「\(wl)」角色", systemImage: "checkmark.circle")
                        }
                    }
                    HStack(spacing: 12) {
                        Button("全选当前列表") {
                            selectedIds.formUnion(filteredCharacters.map(\.id))
                            Haptics.selection()
                        }
                        .buttonStyle(.bordered)
                        .font(.caption.weight(.semibold))
                        Button("清空当前列表") {
                            selectedIds.subtract(filteredCharacters.map(\.id))
                            Haptics.selection()
                        }
                        .buttonStyle(.bordered)
                        .font(.caption.weight(.semibold))
                    }
                } footer: {
                    Text("默认仅绑定各角色当前生效的版本；打开上方开关后，将同步到选中角色的每一版快照。正文仅存一份，按 UUID 共用引用。")
                }

                Section("角色列表（已选 \(selectedIds.count) / \(store.workspace.characters.count)）") {
                    if filteredCharacters.isEmpty {
                        Text("没有匹配的角色")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(filteredCharacters) { card in
                            let isSelected = selectedIds.contains(card.id)
                            Button {
                                if isSelected { selectedIds.remove(card.id) }
                                else { selectedIds.insert(card.id) }
                                Haptics.selection()
                            } label: {
                                HStack(spacing: 10) {
                                    AvatarView(fileName: card.displayPortrait, fallbackTitle: card.displayName, size: 36, shape: .rounded)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(card.displayName)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundColor(TavoPalette.textPrimary)
                                        HStack(spacing: 6) {
                                            if let wl = card.normalizedWorldLabel {
                                                Text(wl)
                                                    .foregroundColor(TavoPalette.champagne)
                                            }
                                            if card.slotCount > 1 {
                                                Text("· \(card.slotCount) 版")
                                            }
                                        }
                                        .font(.caption2)
                                        .foregroundColor(TavoPalette.textSecondary)
                                    }
                                    Spacer()
                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                        .foregroundColor(isSelected ? TavoPalette.champagne : TavoPalette.textSecondary.opacity(0.6))
                                        .font(.title3)
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "搜索角色或世界观")
            .navigationTitle("关联角色（多选）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        store.updateLorebookBoundCharacters(
                            lorebookId: lorebookId,
                            characterIds: selectedIds,
                            syncAllVersions: syncAllVersions
                        )
                        Haptics.selection()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                selectedIds = Set(store.lorebookOwnerIds(for: lorebookId))
                if let wl = bookWorldLabel {
                    selectedWorld = wl
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(TavoPalette.champagne)
    }

    private func worldChip(title: String, value: String?) -> some View {
        let active = selectedWorld == value
        return Button {
            selectedWorld = value
            Haptics.selection()
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(active ? TavoPalette.champagne.opacity(0.24) : TavoPalette.cardDark, in: Capsule())
                .foregroundColor(active ? TavoPalette.champagne : TavoPalette.textSecondary)
                .overlay(Capsule().stroke(active ? TavoPalette.champagne.opacity(0.55) : Color.white.opacity(0.1), lineWidth: 0.6))
        }
        .buttonStyle(.plain)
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
