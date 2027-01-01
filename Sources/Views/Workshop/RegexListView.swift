import SwiftUI

private struct RegexGroupSummary: Identifiable {
    var id: String { key }
    let key: String
    let ownerCharacterId: UUID?
    let scripts: [RegexScript]

    var enabledCount: Int {
        scripts.filter { !$0.disabled }.count
    }
}

struct RegexListView: View {
    @EnvironmentObject private var store: TavernStore
    @State private var showingCreateGroupAlert: Bool = false
    @State private var newGroupName: String = ""
    @State private var showingImporter: Bool = false
    @State private var exportURL: IdentifiableExportURL?

    private var regexGroups: [RegexGroupSummary] {
        var bucket: [String: [RegexScript]] = [:]
        var orderedKeys: [String] = []
        for script in store.workspace.regexScripts {
            let key = store.resolvedRegexGroupKey(for: script)
            if bucket[key] == nil {
                orderedKeys.append(key)
            }
            bucket[key, default: []].append(script)
        }
        return orderedKeys.map { key in
            let list = bucket[key] ?? []
            let owner = list.compactMap(\.ownerCharacterId).first
            return RegexGroupSummary(key: key, ownerCharacterId: owner, scripts: list)
        }
    }

    var body: some View {
        List {
            if regexGroups.isEmpty {
                EmptyStateCard(
                    icon: "chevron.left.forwardslash.chevron.right",
                    title: "暂无正则合集",
                    subtitle: "像世界书一样创建一个总正则合集（或在内部随时增添新条目），也支持导入 SillyTavern / Tavo 正则 JSON 与角色卡自带正则。"
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(regexGroups) { group in
                    NavigationLink {
                        RegexGroupDetailView(groupKey: group.key, defaultOwnerId: group.ownerCharacterId)
                    } label: {
                        HStack(spacing: 10) {
                            Toggle("", isOn: Binding(
                                get: { group.enabledCount > 0 },
                                set: { enabled in
                                    store.setRegexGroupEnabled(groupKey: group.key, enabled: enabled)
                                }
                            ))
                            .labelsHidden()

                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(group.key)
                                        .font(.headline)
                                        .foregroundColor(group.enabledCount == 0 ? .secondary : .primary)
                                    if let oid = group.ownerCharacterId {
                                        Text("专属 · \(store.ownerLabel(for: oid))")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundColor(TavoPalette.champagne)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(TavoPalette.champagne.opacity(0.14))
                                            .clipShape(Capsule())
                                    } else {
                                        Text("全局合集")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundColor(Color.accentColor)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.accentColor.opacity(0.16))
                                            .clipShape(Capsule())
                                    }
                                }
                                Text("共 \(group.scripts.count) 条正则条目 · 已启用 \(group.enabledCount) 条（点此进入增添或管理条目）")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            store.deleteRegexGroup(groupKey: group.key)
                        } label: {
                            Label("删除整组", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .navigationTitle("正则合集")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        newGroupName = ""
                        showingCreateGroupAlert = true
                    } label: {
                        Label("新建总正则合集", systemImage: "folder.badge.plus")
                    }
                    Button {
                        showingImporter = true
                    } label: {
                        Label("导入正则 JSON", systemImage: "square.and.arrow.down")
                    }
                    if !store.workspace.regexScripts.isEmpty {
                        Button {
                            do {
                                let data = try TavernFormatParser.exportRegexJSON(store.workspace.regexScripts)
                                let url = try store.storage.writeTemporaryExportFile(data: data, fileName: "PrivateDomain-Regex.json")
                                exportURL = IdentifiableExportURL(url: url)
                            } catch {
                                store.showToast("导出失败：\(error.localizedDescription)", isError: true)
                            }
                        } label: {
                            Label("导出全部正则 JSON", systemImage: "square.and.arrow.up")
                        }
                    }
                } label: {
                    Image(systemName: "plus.circle.fill")
                }
            }
        }
        .alert("新建总正则合集", isPresented: $showingCreateGroupAlert) {
            TextField("合集名称（如：全局美化正则组）", text: $newGroupName)
            Button("取消", role: .cancel) {}
            Button("创建") {
                let name = newGroupName.trimmingCharacters(in: .whitespacesAndNewlines)
                store.createRegexGroup(name: name.isEmpty ? "新建正则合集" : name)
            }
        } message: {
            Text("创建后可点击进入该合集，像世界书一样随时增添、编辑或批量开关正则条目。")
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
        .sheet(item: $exportURL) { item in
            ShareFileSheet(url: item.url)
        }
    }
}

struct RegexGroupDetailView: View {
    @EnvironmentObject private var store: TavernStore
    let groupKey: String
    let defaultOwnerId: UUID?

    @State private var editingScript: RegexScript?
    @State private var exportURL: IdentifiableExportURL?

    private var groupScripts: [RegexScript] {
        store.workspace.regexScripts.filter { store.resolvedRegexGroupKey(for: $0) == groupKey }
    }

    var body: some View {
        List {
            Section {
                Button {
                    editingScript = RegexScript(
                        scriptName: "新正则条目",
                        findRegex: "",
                        replaceString: "",
                        placement: [.aiOutput],
                        markdownOnly: true,
                        ownerCharacterId: defaultOwnerId,
                        groupName: groupKey
                    )
                } label: {
                    Label("在此合集中增添新正则条目", systemImage: "plus.circle.fill")
                        .foregroundColor(TavoPalette.champagne)
                }
            }

            Section("合集条目（\(groupScripts.count) 条）") {
                ForEach(groupScripts) { script in
                    HStack {
                        Toggle("", isOn: Binding(
                            get: { !script.disabled },
                            set: { enabled in
                                var copy = script
                                copy.disabled = !enabled
                                store.upsertRegex(copy)
                            }
                        ))
                        .labelsHidden()

                        Button {
                            editingScript = script
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(script.scriptName)
                                    .font(.headline)
                                    .foregroundColor(script.disabled ? .secondary : .primary)
                                Text(script.findRegex.isEmpty ? "（未填写匹配正则，点击编辑）" : script.findRegex)
                                    .font(.caption.monospaced())
                                    .foregroundColor(.accentColor)
                                    .lineLimit(1)
                                HStack(spacing: 6) {
                                    Text("作用域：\(script.placement.map { $0.displayTitle }.joined(separator: " / "))")
                                    if script.markdownOnly {
                                        Text("· 仅显示")
                                    } else if script.promptOnly {
                                        Text("· 仅提示词")
                                    }
                                }
                                .font(.caption2)
                                .foregroundColor(.secondary)
                            }
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            store.deleteRegex(id: script.id)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .navigationTitle(groupKey)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                HStack(spacing: 12) {
                    Button {
                        editingScript = RegexScript(
                            scriptName: "新正则条目",
                            findRegex: "",
                            replaceString: "",
                            placement: [.aiOutput],
                            markdownOnly: true,
                            ownerCharacterId: defaultOwnerId,
                            groupName: groupKey
                        )
                    } label: {
                        Image(systemName: "plus")
                    }
                    if !groupScripts.isEmpty {
                        Button {
                            do {
                                let data = try TavernFormatParser.exportRegexJSON(groupScripts)
                                let url = try store.storage.writeTemporaryExportFile(data: data, fileName: "\(groupKey).json")
                                exportURL = IdentifiableExportURL(url: url)
                            } catch {
                                store.showToast("导出失败：\(error.localizedDescription)", isError: true)
                            }
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                }
            }
        }
        .sheet(item: $editingScript) { script in
            RegexEditorSheet(script: script) { saved in
                var updated = saved
                if updated.groupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    updated.groupName = groupKey
                }
                store.upsertRegex(updated)
                if let oid = updated.ownerCharacterId,
                   let cIdx = store.workspace.characters.firstIndex(where: { $0.id == oid }),
                   !store.workspace.characters[cIdx].embeddedRegexIds.contains(updated.id) {
                    store.workspace.characters[cIdx].embeddedRegexIds.append(updated.id)
                    store.scheduleSave()
                }
            }
        }
        .sheet(item: $exportURL) { item in
            ShareFileSheet(url: item.url)
        }
    }
}

private struct RegexEditorSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    @State var script: RegexScript
    @State private var sampleInput: String = ""
    let onSave: (RegexScript) -> Void

    private var previewOutput: String {
        var ctx = MacroContext(charName: "角色", userName: "旅人")
        return RegexEngine.apply([script], to: sampleInput, placement: script.placement.first ?? .aiOutput, forPrompt: false, macroContext: &ctx)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本规则") {
                    TextField("规则名称", text: $script.scriptName)
                    TextField("所属合集名称", text: $script.groupName)
                    TextField("匹配正则（支持 /pattern/gis 或标准正则）", text: $script.findRegex)
                        .font(.body.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("替换为（支持 {{match}}、$1、$2 与 HTML/JS）", text: $script.replaceString, axis: .vertical)
                        .lineLimit(1...6)
                    Toggle("仅影响界面显示（不修改发给模型的历史）", isOn: $script.markdownOnly)
                    Toggle("仅影响发给模型的提示词", isOn: $script.promptOnly)
                    Toggle("禁用此脚本", isOn: $script.disabled)
                    Picker("归属范围", selection: $script.ownerCharacterId) {
                        Text("全局通用").tag(UUID?.none)
                        ForEach(store.workspace.characters) { card in
                            ForEach(card.slotIDs, id: \.self) { slot in
                                    Text("仅限：\(store.ownerLabel(for: slot))").tag(Optional(slot))
                                }
                        }
                    }
                }

                Section("生效位置") {
                    ForEach([RegexPlacement.userInput, .aiOutput, .worldInfo], id: \.self) { place in
                        Toggle(place.displayTitle, isOn: Binding(
                            get: { script.placement.contains(place) },
                            set: { on in
                                if on {
                                    if !script.placement.contains(place) { script.placement.append(place) }
                                } else {
                                    script.placement.removeAll { $0 == place }
                                }
                            }
                        ))
                    }
                }

                Section("实时测试台") {
                    TextField("输入示例文本验证替换结果…", text: $sampleInput, axis: .vertical)
                        .lineLimit(2...4)
                    if !sampleInput.isEmpty {
                        Text(previewOutput)
                            .font(.subheadline)
                            .foregroundColor(.accentColor)
                    }
                }
            }
            .navigationTitle("编辑正则条目")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        onSave(script)
                        dismiss()
                    }
                    .disabled(script.findRegex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
