import SwiftUI

struct CharacterDetailView: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss

    let characterId: UUID
    let onStartSession: (ChatSession) -> Void

    @State private var selectedGreetingIndex: Int = 0
    @State private var showingEditor: Bool = false
    @State private var showingAvatarPreview: Bool = false
    @State private var exportURL: IdentifiableExportURL?
    @State private var confirmDelete: Bool = false

    private var card: CharacterCard? {
        store.character(for: characterId)
    }

    var body: some View {
        Group {
            if let card = card {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        headerSection(card: card)
                        greetingSection(card: card)
                        infoBlock(title: "角色设定 (Description)", content: card.description)
                        infoBlock(title: "角色性格 (Personality)", content: card.personality)
                        infoBlock(title: "情景背景 (Scenario)", content: card.scenario)
                        infoBlock(title: "对话示例 (Examples)", content: card.messageExample)
                        infoBlock(title: "创作者备注", content: card.creatorNotes)

                        if let loreId = card.embeddedLorebookId,
                           let book = store.workspace.lorebooks.first(where: { $0.id == loreId }) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("关联专属世界书")
                                    .font(.headline)
                                HStack {
                                    GradientIconBadge(systemName: "book.closed.fill", colors: [Color(hex: "#6C5CE7"), Color(hex: "#A29BFE")], size: 32)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(book.name)
                                            .font(.subheadline.weight(.semibold))
                                        Text("\(book.entries.count) 条条目 · 会在该角色对话中自动生效")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                }
                                .padding(12)
                                .background(Color(UIColor.secondarySystemGroupedBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                        }

                        if !card.assets.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("CHARX 内嵌资源（\(card.assets.count) 项）")
                                    .font(.headline)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 10) {
                                        ForEach(card.assets) { asset in
                                            AvatarView(fileName: asset.localFileName, fallbackTitle: asset.name, size: 72, shape: .rounded)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(16)
                }
                .background(Color(UIColor.systemGroupedBackground))
                .navigationTitle(card.displayName)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Menu {
                            Button {
                                showingEditor = true
                            } label: {
                                Label("编辑角色卡", systemImage: "pencil")
                            }
                            Button {
                                var updated = card
                                updated.isFavorite.toggle()
                                store.upsertCharacter(updated)
                                Haptics.selection()
                            } label: {
                                Label(card.isFavorite ? "取消收藏" : "收藏角色", systemImage: card.isFavorite ? "star.slash" : "star.fill")
                            }
                            Divider()
                            Button {
                                exportCard(card, format: "png")
                            } label: {
                                Label("导出为角色卡 PNG（含元数据）", systemImage: "photo")
                            }
                            Button {
                                exportCard(card, format: "json")
                            } label: {
                                Label("导出为 CCv3 JSON", systemImage: "doc.text")
                            }
                            Button {
                                exportCard(card, format: "charx")
                            } label: {
                                Label("导出为 .charx 资源包", systemImage: "archivebox")
                            }
                            Divider()
                            Button(role: .destructive) {
                                confirmDelete = true
                            } label: {
                                Label("删除角色", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
                .sheet(isPresented: $showingEditor) {
                    CharacterEditorView(existingCard: card)
                }
                .sheet(item: $exportURL) { item in
                    ShareFileSheet(url: item.url)
                }
                .fullScreenCover(isPresented: $showingAvatarPreview) {
                    if let avatar = card.avatarFileName {
                        FullscreenImageGalleryView(fileNames: [avatar], initialIndex: 0)
                    }
                }
                .alert("确认删除角色「\(card.displayName)」？", isPresented: $confirmDelete) {
                    Button("取消", role: .cancel) {}
                    Button("删除", role: .destructive) {
                        store.deleteCharacter(id: card.id)
                        dismiss()
                    }
                } message: {
                    Text("删除后已有的历史聊天记录不会被清空，但角色设定将从角色库移除。")
                }
            } else {
                EmptyStateCard(icon: "person.slash", title: "角色不存在", subtitle: "该角色卡已被移除。")
            }
        }
    }

    private func headerSection(card: CharacterCard) -> some View {
        VStack(spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                AvatarView(fileName: card.avatarFileName, fallbackTitle: card.displayName, size: 96, shape: .rounded)
                    .onTapGesture {
                        if card.avatarFileName != nil {
                            showingAvatarPreview = true
                        }
                    }

                VStack(alignment: .leading, spacing: 6) {
                    Text(card.displayName)
                        .font(.title2.bold())
                    HStack(spacing: 6) {
                        Text(card.sourceSpec.displayLabel)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.accentColor.opacity(0.18))
                            .foregroundColor(.accentColor)
                            .clipShape(Capsule())
                        if !card.creator.isEmpty {
                            Text("作者：\(card.creator)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    if !card.tags.isEmpty {
                        Text(card.tags.joined(separator: " · "))
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer()
            }

            Button {
                let session = store.createSession(for: card, greetingIndex: selectedGreetingIndex)
                onStartSession(session)
            } label: {
                HStack {
                    Image(systemName: "bubble.left.and.bubble.right.fill")
                    Text("以当前开场白开始新对话")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(LinearGradient(colors: [Color(hex: "#6C5CE7"), Color(hex: "#8E6BF5")], startPoint: .leading, endPoint: .trailing))
                .foregroundColor(.white)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(ScalePressButtonStyle())
        }
        .padding(14)
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    @ViewBuilder
    private func greetingSection(card: CharacterCard) -> some View {
        let greetings = card.allGreetings
        if !greetings.isEmpty {
            let safeIdx = min(selectedGreetingIndex, greetings.count - 1)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("开场白（\(safeIdx + 1)/\(greetings.count)）")
                        .font(.headline)
                    Spacer()
                    if greetings.count > 1 {
                        Button {
                            selectedGreetingIndex = (safeIdx - 1 + greetings.count) % greetings.count
                            Haptics.selection()
                        } label: {
                            Image(systemName: "chevron.left.circle")
                        }
                        Button {
                            selectedGreetingIndex = (safeIdx + 1) % greetings.count
                            Haptics.selection()
                        } label: {
                            Image(systemName: "chevron.right.circle")
                        }
                    }
                }

                Text(greetings[safeIdx])
                    .font(.subheadline)
                    .foregroundColor(.primary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(UIColor.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    @ViewBuilder
    private func infoBlock(title: String, content: String) -> some View {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.headline)
                Text(trimmed)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .textSelection(.enabled)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(UIColor.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    private func exportCard(_ card: CharacterCard, format: String) {
        let lorebook = card.embeddedLorebookId.flatMap { id in
            store.workspace.lorebooks.first(where: { $0.id == id })
        }
        let avatarData = store.storage.loadMediaData(fileName: card.avatarFileName)
        do {
            let data: Data
            let fileName: String
            switch format {
            case "png":
                data = try TavernFormatParser.exportCharacterPNG(card, avatarPNGData: avatarData, embeddedLorebook: lorebook)
                fileName = "\(card.displayName).png"
            case "charx":
                data = try TavernFormatParser.exportCharacterCharX(card, avatarPNGData: avatarData, embeddedLorebook: lorebook)
                fileName = "\(card.displayName).charx"
            default:
                data = try TavernFormatParser.exportCharacterJSONData(card, embeddedLorebook: lorebook, asV3: true)
                fileName = "\(card.displayName).json"
            }
            let url = try store.storage.writeTemporaryExportFile(data: data, fileName: fileName)
            exportURL = IdentifiableExportURL(url: url)
        } catch {
            store.showToast("导出失败：\(error.localizedDescription)", isError: true)
        }
    }
}
