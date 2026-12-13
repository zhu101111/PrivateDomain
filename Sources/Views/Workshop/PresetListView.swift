import SwiftUI

struct PresetListView: View {
    @EnvironmentObject private var store: TavernStore
    @State private var showingImporter: Bool = false

    var body: some View {
        List {
            ForEach(store.workspace.presets) { preset in
                let isActive = store.workspace.activePresetId == preset.id
                NavigationLink {
                    PresetDetailView(presetId: preset.id)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(preset.name)
                                    .font(.headline)
                                if isActive {
                                    Text("默认")
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.accentColor.opacity(0.18))
                                        .foregroundColor(.accentColor)
                                        .clipShape(Capsule())
                                }
                            }
                            Text(String(format: "温度 %.2f · Top-P %.2f · 回复上限 %d · 上下文 %d", preset.temperature, preset.topP, preset.maxResponseTokens, preset.maxContextTokens))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .swipeActions(edge: .leading) {
                    Button {
                        store.workspace.activePresetId = preset.id
                        store.scheduleSave()
                        Haptics.selection()
                    } label: {
                        Label("设为默认", systemImage: "checkmark.circle")
                    }
                    .tint(.accentColor)
                }
                .swipeActions(edge: .trailing) {
                    if store.workspace.presets.count > 1 {
                        Button(role: .destructive) {
                            store.deletePreset(id: preset.id)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .navigationTitle("聊天预设")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        let newPreset = ChatPreset(name: "新建预设 \(store.workspace.presets.count + 1)")
                        store.upsertPreset(newPreset)
                    } label: {
                        Label("新建预设", systemImage: "plus")
                    }
                    Button {
                        showingImporter = true
                    } label: {
                        Label("导入 SillyTavern / Tavo 预设 JSON", systemImage: "square.and.arrow.down")
                    }
                } label: {
                    Image(systemName: "plus.circle.fill")
                }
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

struct PresetDetailView: View {
    @EnvironmentObject private var store: TavernStore
    let presetId: UUID

    @State private var editingBlock: PromptBlock?
    @State private var exportURL: IdentifiableExportURL?

    private var presetIndex: Int? {
        store.workspace.presets.firstIndex(where: { $0.id == presetId })
    }

    var body: some View {
        Group {
            if let idx = presetIndex {
                let preset = store.workspace.presets[idx]
                Form {
                    Section("基础信息") {
                        TextField("预设名称", text: $store.workspace.presets[idx].name)
                        TextField("备注说明", text: $store.workspace.presets[idx].note)
                        Toggle("启用流式打字机输出 (SSE)", isOn: $store.workspace.presets[idx].streamResponse)
                        Button {
                            store.workspace.activePresetId = preset.id
                            store.scheduleSave()
                            store.showToast("已将「\(preset.name)」设为全局默认预设")
                        } label: {
                            Label(
                                store.workspace.activePresetId == preset.id ? "当前为全局默认预设" : "设为全局默认预设",
                                systemImage: store.workspace.activePresetId == preset.id ? "checkmark.seal.fill" : "checkmark.circle"
                            )
                        }
                    }

                    Section("模型采样参数") {
                        VStack(alignment: .leading) {
                            HStack {
                                Text("Temperature（创意度）")
                                Spacer()
                                Text(String(format: "%.2f", preset.temperature)).monospacedDigit()
                            }
                            Slider(value: $store.workspace.presets[idx].temperature, in: 0...2.0, step: 0.05)
                        }
                        VStack(alignment: .leading) {
                            HStack {
                                Text("Top-P（核采样）")
                                Spacer()
                                Text(String(format: "%.2f", preset.topP)).monospacedDigit()
                            }
                            Slider(value: $store.workspace.presets[idx].topP, in: 0.05...1.0, step: 0.01)
                        }
                        VStack(alignment: .leading) {
                            HStack {
                                Text("频率惩罚 (Frequency Penalty)")
                                Spacer()
                                Text(String(format: "%.2f", preset.frequencyPenalty)).monospacedDigit()
                            }
                            Slider(value: $store.workspace.presets[idx].frequencyPenalty, in: -2.0...2.0, step: 0.05)
                        }
                        VStack(alignment: .leading) {
                            HStack {
                                Text("存在惩罚 (Presence Penalty)")
                                Spacer()
                                Text(String(format: "%.2f", preset.presencePenalty)).monospacedDigit()
                            }
                            Slider(value: $store.workspace.presets[idx].presencePenalty, in: -2.0...2.0, step: 0.05)
                        }
                        Stepper("最大回复 Token：\(preset.maxResponseTokens)", value: $store.workspace.presets[idx].maxResponseTokens, in: 256...32768, step: 256)
                        Stepper("最大上下文窗口：\(preset.maxContextTokens)", value: $store.workspace.presets[idx].maxContextTokens, in: 2048...max(ChatPreset.defaultContextTokens, preset.maxContextTokens), step: 1024)
                    }

                    Section {
                        Toggle("启用 Agent 目标字数自动多次续写", isOn: $store.workspace.presets[idx].autoContinueEnabled)
                        if preset.autoContinueEnabled {
                            Stepper("目标最少输出字数：\(preset.targetMinWordCount) 字", value: $store.workspace.presets[idx].targetMinWordCount, in: 500...100000, step: 500)
                            Stepper("最大连续请求轮数：\(preset.maxAutoContinueRounds) 轮", value: $store.workspace.presets[idx].maxAutoContinueRounds, in: 1...100)
                        }
                    } header: {
                        Text("长文多次请求（Agent 续写循环）")
                    } footer: {
                        Text("当单次输出未达到目标字数时，自动连续发送下一轮请求并去重无缝拼接，直到满足字数或到达最大轮数。")
                    }

                    Section("提示词拼装顺序（拖动或点选编辑）") {
                        ForEach(store.workspace.presets[idx].promptBlocks) { block in
                            HStack {
                                Toggle("", isOn: Binding(
                                    get: { block.isEnabled },
                                    set: { enabled in
                                        if let bIdx = store.workspace.presets[idx].promptBlocks.firstIndex(where: { $0.id == block.id }) {
                                            store.workspace.presets[idx].promptBlocks[bIdx].isEnabled = enabled
                                            store.scheduleSave()
                                        }
                                    }
                                ))
                                .labelsHidden()

                                Button {
                                    editingBlock = block
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(block.name)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundColor(block.isEnabled ? .primary : .secondary)
                                        Text(block.kind.isDynamicMarker ? "动态占位符 · 自动注入内容" : (block.content.isEmpty ? "空白文本块" : block.content))
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }
                        .onMove { from, to in
                            store.workspace.presets[idx].promptBlocks.move(fromOffsets: from, toOffset: to)
                            store.scheduleSave()
                        }

                        Button {
                            let custom = PromptBlock(name: "自定义提示词块", kind: .custom, role: .system, content: "")
                            store.workspace.presets[idx].promptBlocks.append(custom)
                            editingBlock = custom
                            store.scheduleSave()
                        } label: {
                            Label("添加自定义提示词块", systemImage: "plus.circle")
                        }
                    }
                }
                .navigationTitle(preset.name)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        HStack {
                            EditButton()
                            Button {
                                do {
                                    let data = try TavernFormatParser.exportPresetJSON(preset)
                                    let url = try store.storage.writeTemporaryExportFile(data: data, fileName: "\(preset.name).json")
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
                .onDisappear { store.scheduleSave() }
                .sheet(item: $editingBlock) { block in
                    PromptBlockEditorSheet(block: block) { saved in
                        if let bIdx = store.workspace.presets[idx].promptBlocks.firstIndex(where: { $0.id == saved.id }) {
                            store.workspace.presets[idx].promptBlocks[bIdx] = saved
                            store.scheduleSave()
                        }
                    }
                }
                .sheet(item: $exportURL) { item in
                    ShareFileSheet(url: item.url)
                }
            }
        }
    }
}

private struct PromptBlockEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var block: PromptBlock
    let onSave: (PromptBlock) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("块配置") {
                    TextField("名称", text: $block.name)
                    Picker("消息角色", selection: $block.role) {
                        ForEach(PromptBlockRole.allCases, id: \.self) { role in
                            Text(role.displayLabel).tag(role)
                        }
                    }
                    Toggle("启用", isOn: $block.isEnabled)
                }
                if !block.kind.isDynamicMarker {
                    Section("提示词内容（支持 {{char}}、{{user}} 等宏）") {
                        TextEditor(text: $block.content)
                            .frame(minHeight: 200)
                    }
                } else {
                    Section {
                        Text("此块为酒馆动态占位标记（\(block.kind.defaultTitle)），发送请求时会自动从角色卡、世界书或历史记录填充。")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("编辑提示词块")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        onSave(block)
                        dismiss()
                    }
                }
            }
        }
    }
}
