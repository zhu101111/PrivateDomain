import PhotosUI
import SwiftUI
import UIKit

struct CharacterEditorView: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss

    let existingCard: CharacterCard?
    var onSaved: (() -> Void)? = nil

    @State private var name: String = ""
    @State private var nickname: String = ""
    @State private var descriptionText: String = ""
    @State private var personality: String = ""
    @State private var scenario: String = ""
    @State private var greetingsCombined: String = ""
    @State private var messageExample: String = ""
    @State private var systemPrompt: String = ""
    @State private var postHistoryInstructions: String = ""
    @State private var creator: String = ""
    @State private var creatorNotes: String = ""
    @State private var tagsText: String = ""
    @State private var embeddedLorebookId: UUID?
    @State private var showAdvanced: Bool = false
    @State private var pickedAvatarItem: PhotosPickerItem?
    @State private var pickedAvatarData: Data?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Form {
                    Section {
                        HStack {
                            Spacer()
                            PhotosPicker(selection: $pickedAvatarItem, matching: .images) {
                                ZStack(alignment: .bottomTrailing) {
                                    if let data = pickedAvatarData, let img = UIImage(data: data) {
                                        Image(uiImage: img)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 84, height: 84)
                                            .clipShape(Circle())
                                    } else {
                                        AvatarView(fileName: existingCard?.avatarFileName, fallbackTitle: name.isEmpty ? "新" : name, size: 84, shape: .circle)
                                    }
                                    Image(systemName: "plus.circle.fill")
                                        .font(.title3)
                                        .foregroundColor(Color(hex: "#A855F7"))
                                        .background(Color.black.clipShape(Circle()))
                                }
                            }
                            Spacer()
                        }
                        .listRowBackground(Color.clear)

                        TextField("名字（为你的角色命名）", text: $name)
                        TextField("标签（逗号分隔，例如：奇幻,温柔）", text: $tagsText)
                    }

                    Section("角色设定 (Description)") {
                        TextEditor(text: $descriptionText)
                            .frame(minHeight: 110)
                    }

                    Section {
                        TextEditor(text: $greetingsCombined)
                            .frame(minHeight: 110)
                    } header: {
                        Text("开场白 (Greetings)")
                    } footer: {
                        Text("角色向你发送的第一条消息，支持使用 <START> 分割多条可选开场白。")
                    }

                    Section {
                        DisclosureGroup("高级定义（性格 / 情景 / 示例 / 专属世界书）", isExpanded: $showAdvanced) {
                            TextField("显示昵称", text: $nickname)
                            TextField("角色性格 (Personality)", text: $personality, axis: .vertical)
                                .lineLimit(2...5)
                            TextField("情景背景 (Scenario)", text: $scenario, axis: .vertical)
                                .lineLimit(2...5)
                            TextField("对话示例 (mes_example)", text: $messageExample, axis: .vertical)
                                .lineLimit(2...6)
                            TextField("角色系统指令 (system_prompt)", text: $systemPrompt, axis: .vertical)
                                .lineLimit(2...5)
                            TextField("历史后指令 (post_history_instructions)", text: $postHistoryInstructions, axis: .vertical)
                                .lineLimit(2...5)
                            TextField("作者署名", text: $creator)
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
                }

                Button {
                    saveCard()
                    dismiss()
                    onSaved?()
                } label: {
                    Text("保存")
                        .font(.headline)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(TavoPalette.primaryGradient)
                        .clipShape(Capsule())
                }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .buttonStyle(ScalePressButtonStyle())
                .padding(.horizontal, 24)
                .padding(.vertical, 10)
            }
            .navigationTitle(existingCard == nil ? "新建角色" : "编辑角色")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
            .onAppear {
                if let c = existingCard {
                    name = c.name
                    nickname = c.nickname
                    descriptionText = c.description
                    personality = c.personality
                    scenario = c.scenario
                    greetingsCombined = c.allGreetings.joined(separator: "\n<START>\n")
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

    static func splitGreetings(_ raw: String) -> (first: String, alternates: [String]) {
        let parts = raw
            .components(separatedBy: "<START>")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard let first = parts.first else { return ("", []) }
        return (first, Array(parts.dropFirst()))
    }

    private func saveCard() {
        let tags = tagsText
            .replacingOccurrences(of: "，", with: ",")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let split = Self.splitGreetings(greetingsCombined)

        var card = existingCard ?? CharacterCard(name: name, sourceSpec: .v3, sourceFormat: "custom")
        card.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        card.nickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        card.description = descriptionText
        card.personality = personality
        card.scenario = scenario
        card.firstMessage = split.first
        card.alternateGreetings = split.alternates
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
