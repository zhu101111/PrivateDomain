import PhotosUI
import SwiftUI
import UIKit

struct CharacterEditorView: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss

    let existingCard: CharacterCard?

    @State private var name: String = ""
    @State private var nickname: String = ""
    @State private var descriptionText: String = ""
    @State private var personality: String = ""
    @State private var scenario: String = ""
    @State private var firstMessage: String = ""
    @State private var alternateGreetings: [String] = []
    @State private var messageExample: String = ""
    @State private var systemPrompt: String = ""
    @State private var postHistoryInstructions: String = ""
    @State private var creator: String = ""
    @State private var creatorNotes: String = ""
    @State private var tagsText: String = ""
    @State private var embeddedLorebookId: UUID?
    @State private var pickedAvatarItem: PhotosPickerItem?
    @State private var pickedAvatarData: Data?

    var body: some View {
        NavigationStack {
            Form {
                Section("角色头像与名称") {
                    HStack(spacing: 14) {
                        if let data = pickedAvatarData, let img = UIImage(data: data) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 68, height: 68)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        } else {
                            AvatarView(fileName: existingCard?.avatarFileName, fallbackTitle: name.isEmpty ? "新" : name, size: 68, shape: .rounded)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            PhotosPicker(selection: $pickedAvatarItem, matching: .images) {
                                Text("从相册选择头像")
                                    .font(.subheadline.weight(.semibold))
                            }
                            Text("支持导出为带 CCv2/CCv3 元数据的 PNG 角色卡")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }

                    TextField("角色名称（必填）", text: $name)
                    TextField("显示昵称（选填）", text: $nickname)
                    TextField("标签（用逗号分隔，例如：奇幻,温柔）", text: $tagsText)
                    TextField("作者署名（选填）", text: $creator)
                }

                Section("角色设定 (Description)") {
                    TextEditor(text: $descriptionText)
                        .frame(minHeight: 110)
                }

                Section("性格与背景") {
                    TextField("性格概要 (Personality)", text: $personality, axis: .vertical)
                        .lineLimit(2...5)
                    TextField("初始情景 (Scenario)", text: $scenario, axis: .vertical)
                        .lineLimit(2...5)
                }

                Section("第一开场白 (First Message)") {
                    TextEditor(text: $firstMessage)
                        .frame(minHeight: 100)
                }

                Section("备选开场白（\(alternateGreetings.count)）") {
                    ForEach(Array(alternateGreetings.enumerated()), id: \.offset) { idx, _ in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("备选 #\(idx + 1)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.secondary)
                                Spacer()
                                Button(role: .destructive) {
                                    alternateGreetings.remove(at: idx)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                }
                            }
                            TextEditor(text: Binding(
                                get: { alternateGreetings[idx] },
                                set: { alternateGreetings[idx] = $0 }
                            ))
                            .frame(minHeight: 72)
                        }
                    }
                    Button {
                        alternateGreetings.append("")
                    } label: {
                        Label("添加备选开场白", systemImage: "plus.circle")
                    }
                }

                Section("高级字段（兼容 CCv2 / CCv3）") {
                    TextField("对话示例 (mes_example)", text: $messageExample, axis: .vertical)
                        .lineLimit(2...6)
                    TextField("角色专属系统提示词 (system_prompt)", text: $systemPrompt, axis: .vertical)
                        .lineLimit(2...5)
                    TextField("历史后指令 (post_history_instructions)", text: $postHistoryInstructions, axis: .vertical)
                        .lineLimit(2...5)
                    TextField("创作者备注", text: $creatorNotes, axis: .vertical)
                        .lineLimit(2...4)

                    Picker("绑定专属世界书", selection: $embeddedLorebookId) {
                        Text("无").tag(UUID?.none)
                        ForEach(store.workspace.lorebooks) { book in
                            Text(book.name).tag(Optional(book.id))
                        }
                    }
                }
            }
            .navigationTitle(existingCard == nil ? "新建角色卡" : "编辑角色卡")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        saveCard()
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                if let c = existingCard {
                    name = c.name
                    nickname = c.nickname
                    descriptionText = c.description
                    personality = c.personality
                    scenario = c.scenario
                    firstMessage = c.firstMessage
                    alternateGreetings = c.alternateGreetings
                    messageExample = c.messageExample
                    systemPrompt = c.systemPrompt
                    postHistoryInstructions = c.postHistoryInstructions
                    creator = c.creator
                    creatorNotes = c.creatorNotes
                    tagsText = c.tags.joined(separator: ", ")
                    embeddedLorebookId = c.embeddedLorebookId
                }
            }
            .onChange(of: pickedAvatarItem) { item in
                guard let item = item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        pickedAvatarData = data
                    }
                }
            }
        }
    }

    private func saveCard() {
        let tags = tagsText
            .replacingOccurrences(of: "，", with: ",")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var card = existingCard ?? CharacterCard(name: name, sourceSpec: .v3, sourceFormat: "custom")
        card.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        card.nickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        card.description = descriptionText
        card.personality = personality
        card.scenario = scenario
        card.firstMessage = firstMessage
        card.alternateGreetings = alternateGreetings.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        card.messageExample = messageExample
        card.systemPrompt = systemPrompt
        card.postHistoryInstructions = postHistoryInstructions
        card.creator = creator
        card.creatorNotes = creatorNotes
        card.tags = tags
        card.embeddedLorebookId = embeddedLorebookId
        store.upsertCharacter(card, avatarData: pickedAvatarData)
        store.showToast("已保存角色「\(card.displayName)」")
    }
}
