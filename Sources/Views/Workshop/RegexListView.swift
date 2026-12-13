import SwiftUI

struct RegexListView: View {
    @EnvironmentObject private var store: TavernStore
    @State private var editingScript: RegexScript?
    @State private var showingImporter: Bool = false
    @State private var exportURL: IdentifiableExportURL?

    var body: some View {
        List {
            if store.workspace.regexScripts.isEmpty {
                EmptyStateCard(
                    icon: "chevron.left.forwardslash.chevron.right",
                    title: "暂无正则脚本",
                    subtitle: "支持导入 SillyTavern / Tavo 正则 JSON，用于自动替换输出文本、清洗标签或状态栏美化。"
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(store.workspace.regexScripts) { script in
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
                                HStack(spacing: 6) {
                                    Text(script.scriptName)
                                        .font(.headline)
                                        .foregroundColor(script.disabled ? .secondary : .primary)
                                    if let ownerId = script.ownerCharacterId,
                                       let owner = store.character(for: ownerId) {
                                        Text("专属 · \(owner.displayName)")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundColor(TavoPalette.champagne)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(TavoPalette.champagne.opacity(0.14))
                                            .clipShape(Capsule())
                                    }
                                }
                                Text(script.findRegex)
                                    .font(.caption.monospaced())
                                    .foregroundColor(.accentColor)
                                    .lineLimit(1)
                                Text("作用域：\(script.placement.map { $0.displayTitle }.joined(separator: " / "))")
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
        .navigationTitle("正则脚本")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        editingScript = RegexScript(scriptName: "新建正则", findRegex: "")
                    } label: {
                        Label("新建正则脚本", systemImage: "plus")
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
        .sheet(item: $editingScript) { script in
            RegexEditorSheet(script: script) { saved in
                store.upsertRegex(saved)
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
                    TextField("匹配正则（支持 /pattern/gi 或标准正则）", text: $script.findRegex)
                        .font(.body.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("替换为（支持 $1、$2 与宏）", text: $script.replaceString, axis: .vertical)
                        .lineLimit(1...4)
                    Toggle("仅影响界面显示（不修改发给模型的历史）", isOn: $script.markdownOnly)
                    Toggle("仅影响发给模型的提示词", isOn: $script.promptOnly)
                    Toggle("禁用此脚本", isOn: $script.disabled)
                    Picker("归属范围", selection: $script.ownerCharacterId) {
                        Text("全局通用").tag(UUID?.none)
                        ForEach(store.workspace.characters) { card in
                            Text("仅限角色：\(card.displayName)").tag(Optional(card.id))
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
            .navigationTitle("编辑正则脚本")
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
