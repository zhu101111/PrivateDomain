import PhotosUI
import SwiftUI
import UIKit

struct PersonaListView: View {
    @EnvironmentObject private var store: TavernStore
    @State private var editingPersona: UserPersona?

    var body: some View {
        List {
            ForEach(store.workspace.personas) { persona in
                let isActive = store.workspace.activePersonaId == persona.id
                Button {
                    editingPersona = persona
                } label: {
                    HStack(spacing: 12) {
                        AvatarView(fileName: persona.avatarFileName, fallbackTitle: persona.name, size: 44, shape: .circle)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(persona.name)
                                    .font(.headline)
                                    .foregroundColor(.primary)
                                if isActive {
                                    Text("当前默认")
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.accentColor.opacity(0.18))
                                        .foregroundColor(.accentColor)
                                        .clipShape(Capsule())
                                }
                            }
                            Text(persona.description.isEmpty ? "暂无人设描述" : persona.description)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(2)
                        }
                    }
                }
                .swipeActions(edge: .leading) {
                    Button {
                        store.workspace.activePersonaId = persona.id
                        store.scheduleSave()
                        Haptics.selection()
                    } label: {
                        Label("设为默认", systemImage: "checkmark.circle")
                    }
                    .tint(.accentColor)
                }
                .swipeActions(edge: .trailing) {
                    if store.workspace.personas.count > 1 {
                        Button(role: .destructive) {
                            store.deletePersona(id: persona.id)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .navigationTitle("用户身份 (Persona)")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    editingPersona = UserPersona(name: "")
                } label: {
                    Image(systemName: "plus.circle.fill")
                }
            }
        }
        .sheet(item: $editingPersona) { persona in
            PersonaEditorSheet(persona: persona)
        }
    }
}

private struct PersonaEditorSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss

    @State var persona: UserPersona
    @State private var pickedItem: PhotosPickerItem?
    @State private var pickedData: Data?

    var body: some View {
        NavigationStack {
            Form {
                Section("身份信息") {
                    HStack(spacing: 12) {
                        if let data = pickedData, let img = UIImage(data: data) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 56, height: 56)
                                .clipShape(Circle())
                        } else {
                            AvatarView(fileName: persona.avatarFileName, fallbackTitle: persona.name.isEmpty ? "我" : persona.name, size: 56, shape: .circle)
                        }
                        PhotosPicker(selection: $pickedItem, matching: .images) {
                            Text("选择头像")
                                .font(.subheadline.weight(.medium))
                        }
                    }
                    TextField("你的称呼（对应 {{user}} 宏）", text: $persona.name)
                    Toggle("设为全局默认身份", isOn: $persona.isDefault)
                }

                Section("外貌、背景与性格设定（注入给模型）") {
                    TextEditor(text: $persona.description)
                        .frame(minHeight: 160)
                }
            }
            .navigationTitle("编辑用户身份")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        var copy = persona
                        copy.name = copy.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        store.upsertPersona(copy, avatarData: pickedData)
                        dismiss()
                    }
                    .disabled(persona.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onChange(of: pickedItem) { item in
                guard let item = item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        pickedData = data
                    }
                }
            }
        }
    }
}

struct QuickPhrasesEditorView: View {
    @EnvironmentObject private var store: TavernStore
    @State private var showingAddSheet: Bool = false
    @State private var draftTitle: String = ""
    @State private var draftContent: String = ""

    var body: some View {
        List {
            ForEach(store.workspace.quickPhrases) { phrase in
                VStack(alignment: .leading, spacing: 4) {
                    Text(phrase.title)
                        .font(.headline)
                    Text(phrase.content)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .onDelete { offsets in
                store.workspace.quickPhrases.remove(atOffsets: offsets)
                store.scheduleSave()
            }
        }
        .navigationTitle("快捷输入短语")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    draftTitle = ""
                    draftContent = ""
                    showingAddSheet = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                }
            }
        }
        .sheet(isPresented: $showingAddSheet) {
            NavigationStack {
                Form {
                    TextField("按钮标题（如：继续描写）", text: $draftTitle)
                    TextField("点击后插入的文本", text: $draftContent, axis: .vertical)
                        .lineLimit(2...5)
                }
                .navigationTitle("新增快捷短语")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("取消") { showingAddSheet = false }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("添加") {
                            let phrase = QuickPhrase(
                                title: draftTitle.trimmingCharacters(in: .whitespacesAndNewlines),
                                content: draftContent
                            )
                            store.workspace.quickPhrases.append(phrase)
                            store.scheduleSave()
                            showingAddSheet = false
                        }
                        .disabled(draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draftContent.isEmpty)
                    }
                }
            }
        }
    }
}
