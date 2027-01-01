import SwiftUI

enum GreetingPreview {
    /// A preview substitutes names only. Leave dice, random choices and variables for the real conversation.
    static func text(_ source: String, character: String, user: String) -> AttributedString {
        let preview = source
            .replacingOccurrences(of: "{{user}}", with: user, options: .caseInsensitive)
            .replacingOccurrences(of: "{{char}}", with: character, options: .caseInsensitive)
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: preview, options: options)) ?? AttributedString(preview)
    }
}

struct CharacterDetailView: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss

    let characterId: UUID
    let onStartSession: (ChatSession) -> Void

    @State private var pendingLaunch: ChatLaunch?
    @State private var selectedGreetingIndex: Int = 0
    @State private var showingEditor: Bool = false
    @State private var showingLorebookBinder: Bool = false
    @State private var showingRegexBinder: Bool = false
    @State private var showingAvatarPreview: Bool = false
    @State private var exportURL: IdentifiableExportURL?
    @State private var confirmDelete: Bool = false

    @State private var importingPhotos = false
    @State private var showingGallery = false
    @State private var addingVersion = false
    @State private var changeSlot: SlotSelection?
    @State private var preview: GallerySelection?
    @State private var showingWorldSheet = false
    @State private var showingMergeSheet = false

    private var card: CharacterCard? {
        store.character(for: characterId)
    }

    var body: some View {
        Group {
            if let root = card {
                let card = root.resolvedCard()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        let photos = root.orderedPhotos(store.workspace.gallery)
                        if !photos.isEmpty {
                            CharacterPhotoHero(root: root, choose: { changeSlot = SlotSelection(id: $0) },
                                               photos: photos, add: { importingPhotos = true }) { i in
                                preview = GallerySelection(photos: photos, index: i, characterID: root.id)
                            }
                        } else {
                            headerSection(card: card)
                        }
                        HStack {
                            ChampagnePillButton(title: "开始新对话 · 使用\(root.activeLabel)", icon: "bubble.left.and.bubble.right.fill") {
                                pendingLaunch = ChatLaunch { start in
                                    onStartSession(store.createSession(for: root, greetingIndex: selectedGreetingIndex, start: start))
                                }
                            }
                            Menu {
                                Button("添加美照") { importingPhotos = true }
                                Button("添加版本卡") { addingVersion = true }
                            } label: {
                                Image(systemName: "plus").font(.headline).foregroundColor(TavoPalette.champagne)
                                    .frame(width: 48, height: 48).liquidGlass(in: Circle())
                            }
                        }
                        VersionShelf(root: root, add: { addingVersion = true }, choose: { changeSlot = SlotSelection(id: $0) })
                        Button {
                            showingWorldSheet = true
                            Haptics.selection()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "globe.asia.australia")
                                    .font(.caption.weight(.semibold))
                                Text(root.normalizedWorldLabel.map { "世界观 · \($0)" } ?? "＋ 标记世界观（仅展示，不发给模型）")
                                    .font(.caption.weight(.medium))
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption2)
                            }
                            .foregroundColor(root.normalizedWorldLabel == nil ? TavoPalette.textSecondary : TavoPalette.lamplight)
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .background(TavoPalette.lamplight.opacity(root.normalizedWorldLabel == nil ? 0.06 : 0.14), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        CharacterPhotoStrip(photos: photos, add: { importingPhotos = true }, all: { showingGallery = true }) { i in
                            preview = GallerySelection(photos: photos, index: i, characterID: root.id)
                        }
                        greetingSection(card: card)
                        infoBlock(title: "角色设定", content: card.description)
                        infoBlock(title: "角色性格", content: card.personality)
                        infoBlock(title: "情景背景", content: card.scenario)
                        infoBlock(title: "角色深度设定", content: card.depthPrompt)
                        infoBlock(title: "对话示例", content: card.messageExample)
                        infoBlock(title: "创作者备注", content: card.creatorNotes)

                        // Persistent character bindings: auto-activated on every new single/group chat & isolated per character in group mode!
                        characterBindingSection(card: card)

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
                    .animation(.easeOut(duration: 0.22), value: root.activeSlotID)
                }
                .onChange(of: root.activeSlotID) { _ in selectedGreetingIndex = 0 }
                .sheet(isPresented: $addingVersion) { VersionSourcePicker(root: root) }
                .sheet(item: $changeSlot) { VersionComparison(root: root, slot: $0.id) }
                .background(TavoPalette.ambientCanvasGradient.ignoresSafeArea())
                .chatLaunchSheet($pendingLaunch)
                .navigationTitle("角色详情")
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(TavoPalette.surfaceDark, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Menu {
                            Button {
                                showingEditor = true
                            } label: {
                                Label("编辑主卡", systemImage: "pencil")
                            }
                            Button {
                                var updated = root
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
                            Button {
                                showingMergeSheet = true
                            } label: {
                                Label("合并为其他角色的版本卡", systemImage: "square.stack.3d.down.right")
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
                .sheet(isPresented: $importingPhotos) { GalleryImportView(characterID: characterId) }
                .fullScreenCover(isPresented: $showingGallery) { BeautyGalleryView(characterID: characterId) }
                .fullScreenCover(item: $preview) { FullscreenImageGalleryView(selection: $0) }
                .sheet(isPresented: $showingEditor) {
                    CharacterEditorView(existingCard: root)
                }
                .sheet(isPresented: $showingWorldSheet) {
                    let currentWorld = root.normalizedWorldLabel
                    let matching = currentWorld.map { wl in
                        store.workspace.lorebooks.filter { $0.normalizedWorldLabel == wl }
                    } ?? []
                    WorldLabelSheet(
                        title: "设置世界观标签",
                        existingLabels: store.allWorldLabels(),
                        currentLabel: currentWorld,
                        matchingLorebooks: matching,
                        boundLorebookIds: Set(card.allBoundLorebookIds),
                        onSave: { store.setCharacterWorldLabel($0, for: root.id) },
                        onAlsoBindLorebook: { bookId in
                            var updated = card.allBoundLorebookIds
                            if !updated.contains(bookId) { updated.append(bookId) }
                            store.updateCharacterBoundLorebooks(characterId: root.id, lorebookIds: updated)
                        }
                    )
                }
                .sheet(isPresented: $showingMergeSheet) {
                    MergeCharacterAsVersionSheet(sourceCard: root) { _ in dismiss() }
                }
                .sheet(isPresented: $showingLorebookBinder) {
                    CharacterLorebookBinderSheet(characterId: card.id)
                        .presentationDetents([.medium, .large])
                }
                .sheet(isPresented: $showingRegexBinder) {
                    CharacterRegexBinderSheet(characterId: card.id)
                        .presentationDetents([.medium, .large])
                }
                .sheet(item: $exportURL) { item in
                    ShareFileSheet(url: item.url)
                }
                .fullScreenCover(isPresented: $showingAvatarPreview) {
                    if let avatar = card.displayPortrait {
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
                    Text("历史聊天和美照会保留。美照将解除绑定并记录原角色名。")
                }
            } else {
                EmptyStateCard(icon: "person.slash", title: "角色不存在", subtitle: "该角色卡已被移除。")
            }
        }
    }

    private func headerSection(card: CharacterCard) -> some View {
        VelvetCard(padding: 16) {
            VStack(spacing: 14) {
                HStack(alignment: .top, spacing: 14) {
                    AvatarView(fileName: card.displayPortrait, fallbackTitle: card.displayName, size: 96, shape: .rounded)
                        .shadow(color: .black.opacity(0.32), radius: 10, x: 0, y: 4)
                        .onTapGesture {
                            if card.displayPortrait != nil {
                                showingAvatarPreview = true
                            }
                        }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(card.displayName)
                            .font(.title2.bold())
                            .foregroundColor(TavoPalette.textPrimary)
                        HStack(spacing: 6) {
                            Text(card.sourceSpec.displayLabel)
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(TavoPalette.champagne.opacity(0.16), in: Capsule())
                                .foregroundColor(TavoPalette.champagne)
                            if !card.creator.isEmpty {
                                Text("作者：\(card.creator)")
                                    .font(.caption)
                                    .foregroundColor(TavoPalette.textSecondary)
                            }
                        }
                        if !card.tags.isEmpty {
                            Text(card.tags.joined(separator: " · "))
                                .font(.caption)
                                .foregroundColor(TavoPalette.textSecondary)
                                .lineLimit(2)
                        }
                    }
                    Spacer()
                }

            }
        }
    }

    @ViewBuilder
    private func greetingSection(card: CharacterCard) -> some View {
        let greetings = card.allGreetings
        if !greetings.isEmpty {
            let safeIdx = min(selectedGreetingIndex, greetings.count - 1)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("开场白 · \(store.character(for: characterId)?.activeLabel ?? "主卡")")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(TavoPalette.textSecondary)
                        .padding(.leading, 4)
                    Spacer()
                    if greetings.count > 1 {
                        HStack(spacing: 0) {
                            Button {
                                withAnimation(.easeOut(duration: 0.2)) {
                                    selectedGreetingIndex = (safeIdx - 1 + greetings.count) % greetings.count
                                }
                                Haptics.selection()
                            } label: {
                                Image(systemName: "chevron.left")
                                    .font(.caption.weight(.semibold))
                                    .frame(width: 34, height: 32)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel("上一条开场白")
                            Text("\(safeIdx + 1)/\(greetings.count)")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundColor(TavoPalette.textPrimary)
                                .padding(.horizontal, 4)
                            Button {
                                withAnimation(.easeOut(duration: 0.2)) {
                                    selectedGreetingIndex = (safeIdx + 1) % greetings.count
                                }
                                Haptics.selection()
                            } label: {
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .frame(width: 34, height: 32)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel("下一条开场白")
                        }
                        .foregroundColor(TavoPalette.champagne)
                        .liquidGlass(in: Capsule(), tint: TavoPalette.cardDark, tintOpacity: 0.65, shadowRadius: 8)
                        .buttonStyle(.plain)
                    }
                }

                VelvetCard(padding: 15) {
                    Text(GreetingPreview.text(greetings[safeIdx], character: card.displayName, user: store.resolvedPersona().name))
                        .font(.body)
                        .lineSpacing(5)
                        .foregroundColor(TavoPalette.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id(safeIdx)
                        .transition(.opacity)
                }
            }
        }
    }

    @ViewBuilder
    private func infoBlock(title: String, content: String) -> some View {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(TavoPalette.textSecondary)
                    .padding(.leading, 4)
                VelvetCard(padding: 15) {
                    Text(trimmed)
                        .font(.subheadline)
                        .lineSpacing(4.5)
                        .foregroundColor(TavoPalette.textSecondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    @ViewBuilder
    private func characterBindingSection(card: CharacterCard) -> some View {
        let boundBooks = card.allBoundLorebookIds.compactMap { store.lorebook(for: $0) }
        let boundRegexes = store.regexScripts(ownedBy: card.id)

        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("角色专属绑定（世界书与正则）")
                    .font(.headline)
                Text("绑定后，新开单聊/群聊自动生效无需逐个勾选；群聊中仅对该角色本人独立生效，互不干扰。")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            // Bound Lorebooks Card
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("专属世界书（\(boundBooks.count) 本）", systemImage: "book.closed.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(TavoPalette.champagne)
                    Spacer()
                    Button("绑定 / 管理") {
                        showingLorebookBinder = true
                        Haptics.selection()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(TavoPalette.champagne)
                }

                if boundBooks.isEmpty {
                    Text("尚未绑定专属世界书，点右上角可一键绑定")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(boundBooks) { book in
                        HStack(spacing: 10) {
                            GradientIconBadge(systemName: "book.closed.fill", colors: [Color(hex: "#6C5CE7"), Color(hex: "#A29BFE")], size: 28)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(book.name)
                                    .font(.subheadline.weight(.medium))
                                Text("\(book.entries.count) 条条目\(book.id == card.embeddedLorebookId ? " · 卡内自带" : " · 手动绑定")")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                        }
                    }
                }
            }
            .padding(12)
            .background(TavoPalette.cardDark)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            // Bound Regex Scripts Card
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("专属正则脚本（\(boundRegexes.count) 条）", systemImage: "chevron.left.forwardslash.chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(TavoPalette.champagne)
                    Spacer()
                    Button("绑定 / 管理") {
                        showingRegexBinder = true
                        Haptics.selection()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(TavoPalette.champagne)
                }

                if boundRegexes.isEmpty {
                    Text("尚未绑定专属正则，导入自带正则的角色卡会自动识别并绑定")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(boundRegexes) { script in
                        HStack(spacing: 8) {
                            Image(systemName: script.disabled ? "pause.circle" : "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundColor(script.disabled ? .secondary : TavoPalette.champagne)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(script.scriptName)
                                    .font(.subheadline.weight(.medium))
                                Text(script.findRegex)
                                    .font(.caption2.monospaced())
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                    }
                }
            }
            .padding(12)
            .background(TavoPalette.cardDark)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private func exportCard(_ card: CharacterCard, format: String) {
        let lorebook = card.embeddedLorebookId.flatMap { id in
            store.workspace.lorebooks.first(where: { $0.id == id })
        }
        let regexScripts = store.regexScripts(ownedBy: card.id)
        let avatarData = store.storage.loadMediaData(fileName: card.avatarFileName)
        do {
            let data: Data
            let fileName: String
            switch format {
            case "png":
                data = try TavernFormatParser.exportCharacterPNG(
                    card,
                    avatarPNGData: avatarData,
                    embeddedLorebook: lorebook,
                    embeddedRegexScripts: regexScripts
                )
                fileName = "\(card.displayName).png"
            case "charx":
                data = try TavernFormatParser.exportCharacterCharX(
                    card,
                    avatarPNGData: avatarData,
                    embeddedLorebook: lorebook,
                    embeddedRegexScripts: regexScripts
                )
                fileName = "\(card.displayName).charx"
            default:
                data = try TavernFormatParser.exportCharacterJSONData(
                    card,
                    embeddedLorebook: lorebook,
                    embeddedRegexScripts: regexScripts,
                    asV3: true
                )
                fileName = "\(card.displayName).json"
            }
            let url = try store.storage.saveExportFile(data: data, fileName: fileName, subfolder: .characters)
            store.showToast("已同步导出至「私人邻域/角色卡/\(fileName)」")
            exportURL = IdentifiableExportURL(url: url)
        } catch {
            store.showToast("导出失败：\(error.localizedDescription)", isError: true)
        }
    }
}

private struct CharacterLorebookBinderSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let characterId: UUID
    @State private var selectedIds: Set<UUID> = []
    @State private var query: String = ""

    private var filteredBooks: [Lorebook] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return store.workspace.lorebooks }
        return store.workspace.lorebooks.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        NavigationStack {
            List {
                if filteredBooks.isEmpty {
                    Text("暂无可选世界书，请先在「工坊」导入或创建。")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(filteredBooks) { book in
                        let checked = selectedIds.contains(book.id)
                        Button {
                            if checked { selectedIds.remove(book.id) } else { selectedIds.insert(book.id) }
                            Haptics.selection()
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: checked ? "checkmark.square.fill" : "square")
                                    .foregroundColor(checked ? TavoPalette.champagne : TavoPalette.textTertiary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(book.name)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundColor(TavoPalette.textPrimary)
                                    let ownerCount = store.lorebookOwnerIds(for: book.id).count
                                    let scopeText = book.isGlobalActive ? " · 全局生效" : (ownerCount >= 2 ? " · 共用 \(ownerCount) 位角色" : (ownerCount == 1 ? " · 专属" : " · 未关联"))
                                    Text("\(book.entries.count) 条条目\(scopeText)")
                                        .font(.caption2)
                                        .foregroundColor(TavoPalette.textSecondary)
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "搜索世界书")
            .navigationTitle("绑定专属世界书")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        store.updateCharacterBoundLorebooks(characterId: characterId, lorebookIds: Array(selectedIds))
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                if let card = store.resolvedCharacter(id: characterId, in: nil) {
                    selectedIds = Set(card.allBoundLorebookIds)
                }
            }
        }
    }
}

private struct CharacterRegexBinderSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let characterId: UUID
    @State private var selectedIds: Set<UUID> = []
    @State private var query: String = ""

    private var filteredScripts: [RegexScript] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return store.workspace.regexScripts }
        return store.workspace.regexScripts.filter { $0.scriptName.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        NavigationStack {
            List {
                if filteredScripts.isEmpty {
                    Text("暂无可选正则脚本，请先在「工坊」导入或创建。")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(filteredScripts) { script in
                        let checked = selectedIds.contains(script.id)
                        Button {
                            if checked { selectedIds.remove(script.id) } else { selectedIds.insert(script.id) }
                            Haptics.selection()
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: checked ? "checkmark.square.fill" : "square")
                                    .foregroundColor(checked ? TavoPalette.champagne : TavoPalette.textTertiary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(script.scriptName)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundColor(TavoPalette.textPrimary)
                                    Text(script.findRegex)
                                        .font(.caption2.monospaced())
                                        .foregroundColor(TavoPalette.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "搜索正则脚本")
            .navigationTitle("绑定专属正则脚本")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        store.updateCharacterBoundRegexScripts(characterId: characterId, regexIds: Array(selectedIds))
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                selectedIds = Set(store.regexScripts(ownedBy: characterId).map(\.id))
            }
        }
    }
}
