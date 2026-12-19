import SwiftUI

struct StudioHistory: View {
    @EnvironmentObject private var store: TavernStore
    var current: UUID
    var open: (StudioConversation) -> Void
    var create: (StudioMode) -> Void
    var close: () -> Void
    var remove: (StudioConversation) -> Void
    var rename: (UUID, String) -> Void
    @State private var query = ""
    @State private var editing: StudioConversation?
    @State private var title = ""
    @State private var deleting: StudioConversation?

    private var groups: [(String, [StudioConversation])] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = store.workspace.studio.conversations.filter { $0.contains(term) }
            .sorted { $0.updatedAt > $1.updatedAt }
        let calendar = Calendar.current
        let week = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: Date())) ?? Date()
        let rows = Dictionary(grouping: filtered) { chat -> String in
            if calendar.isDateInToday(chat.updatedAt) { return "今天" }
            if calendar.isDateInYesterday(chat.updatedAt) { return "昨天" }
            return chat.updatedAt >= week ? "过去 7 天" : "更早"
        }
        return ["今天", "昨天", "过去 7 天", "更早"].compactMap { key in
            rows[key].map { (key, $0) }
        }
    }

    var body: some View {
        let sections = groups
        VStack(spacing: 0) {
            HStack {
                Text("历史对话").font(.title2.bold())
                Spacer()
                Button(action: close) {
                    Image(systemName: "sidebar.left").frame(width: 44, height: 44)
                }.accessibilityLabel("关闭历史对话")
            }.padding(.leading, 20).padding(.trailing, 8).padding(.vertical, 6)
            HStack {
                Image(systemName: "magnifyingglass")
                TextField("搜索标题和对话内容", text: $query).autocorrectionDisabled()
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .accessibilityLabel("清除搜索")
                }
            }.padding(11).background(Color.secondary.opacity(0.12), in: Capsule()).padding(.horizontal, 14)
            HStack(spacing: 10) {
                ForEach(StudioMode.allCases, id: \.self) { mode in
                    Button { create(mode) } label: {
                        Label(mode == .card ? "新制卡" : "新搜索", systemImage: mode.icon)
                            .font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, minHeight: 44)
                            .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 13))
                    }
                }
            }.padding(14)
            if sections.isEmpty {
                Spacer()
                Text(query.isEmpty ? "发送第一条消息后，对话会保存在这里" : "没有找到相关对话")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center).padding()
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(sections.indices, id: \.self) { index in
                            Text(sections[index].0).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                .padding(.horizontal, 12).padding(.vertical, 8)
                            ForEach(sections[index].1) { chat in row(chat) }
                        }
                    }.padding(.horizontal, 10)
                }.scrollDismissesKeyboard(.interactively)
                    .liquidScrollFade(axis: .vertical, leading: 6, trailing: 14)
            }
        }
        .background(TavoPalette.drawerDark.ignoresSafeArea())
        .alert("重命名对话", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            TextField("对话标题", text: $title)
            Button("取消", role: .cancel) {}
            Button("保存") { if let editing { rename(editing.id, title) } }
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .alert("删除这段对话？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
               presenting: deleting) { item in
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) { remove(item) }
        } message: { item in Text("将删除「\(item.title)」的问答和来源。已保存的角色卡会保留。") }
    }

    private func row(_ chat: StudioConversation) -> some View {
        HStack(spacing: 0) {
            Button { open(chat) } label: {
                HStack(spacing: 12) {
                    Image(systemName: chat.mode.icon).frame(width: 20)
                        .foregroundColor(chat.id == current ? TavoPalette.champagne : TavoPalette.textSecondary)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: chat.title).lineLimit(1).font(.body.weight(.medium))
                        HStack(spacing: 6) {
                            Text(chat.mode.title)
                            Text(chat.draft.isEmpty ? "\(chat.turns.count) 轮" : "草稿")
                            Text(chat.updatedAt, style: .time)
                        }.font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(.leading, 12).frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
                    .contentShape(Rectangle())
            }.buttonStyle(ScalePressButtonStyle(scale: 0.986))
            Menu {
                Button { title = chat.title; editing = chat } label: { Label("重命名", systemImage: "pencil") }
                Button(role: .destructive) { deleting = chat } label: { Label("删除", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis").foregroundStyle(.secondary).frame(width: 44, height: 44)
            }.accessibilityLabel("管理对话")
        }.background(TavoPalette.champagne.opacity(chat.id == current ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 14))
    }
}

struct StudioPresets: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: UUID?
    @State private var editing: StudioPreset?
    @State private var deleting: StudioPreset?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { editing = StudioPreset() } label: {
                        Label("添加预设", systemImage: "plus.circle")
                    }
                    if !store.workspace.presets.isEmpty {
                        Menu {
                            ForEach(store.workspace.presets) { preset in
                                Button(preset.name) { editing = StudioPreset.copyText(from: preset) }
                            }
                        } label: { Label("从聊天预设复制", systemImage: "doc.on.doc") }
                    }
                } footer: {
                    Text("只复制已启用的静态提示词，不读取角色、世界书或聊天记录。可在保存前修改。")
                }
                Section("当前对话") {
                    choice(nil)
                    ForEach(store.workspace.studio.presets) { preset in
                        HStack {
                            choice(preset)
                            Menu {
                                Button { editing = preset } label: { Label("编辑", systemImage: "pencil") }
                                Button(role: .destructive) { deleting = preset } label: { Label("删除", systemImage: "trash") }
                            } label: {
                                Image(systemName: "ellipsis").frame(width: 40, height: 44)
                            }.accessibilityLabel("管理预设")
                        }
                    }
                }
            }
            .navigationTitle("对话预设").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
            .sheet(item: $editing) { item in
                StudioPresetEditor(preset: item) { preset in
                    store.workspace.studio.upsert(preset)
                    selection = preset.id
                    store.scheduleSave()
                    editing = nil
                }
            }
            .alert("删除预设？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                   presenting: deleting) { preset in
                Button("取消", role: .cancel) {}
                Button("删除", role: .destructive) {
                    store.workspace.studio.removePreset(preset.id)
                    if selection == preset.id { selection = nil }
                    store.scheduleSave()
                }
            } message: { item in Text("使用「\(item.name)」的对话将恢复默认提示词，已有回答会保留。") }
        }
    }

    private func choice(_ preset: StudioPreset?) -> some View {
        Button {
            selection = preset?.id
            Haptics.selection()
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: selection == preset?.id ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(selection == preset?.id ? .accentColor : .secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: preset?.name ?? "不使用额外预设").font(.body.weight(.medium))
                    if let preset {
                        Text(verbatim: preset.instructions).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }.frame(minHeight: 38).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

private struct StudioPresetEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var preset: StudioPreset
    let save: (StudioPreset) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("名称") { TextField("例如，原作考据", text: $preset.name) }
                Section {
                    TextEditor(text: $preset.instructions).frame(minHeight: 180)
                } header: { Text("提示词") } footer: {
                    Text("作为系统指令随每次提问发送。修改后，所有使用此预设的联网对话从下一轮开始生效。")
                }
            }
            .navigationTitle("编辑预设").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存并使用") {
                        preset.name = preset.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        preset.instructions = preset.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
                        save(preset)
                    }.disabled(preset.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                               preset.instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
