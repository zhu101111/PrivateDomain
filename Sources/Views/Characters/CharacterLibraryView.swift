import PhotosUI
import SwiftUI
import UIKit

struct CharacterLibraryView: View {
    @EnvironmentObject private var store: TavernStore
    var onDismiss: (() -> Void)? = nil
    let onStartSession: (ChatSession) -> Void

    @State private var showingGallery = false
    @State private var galleryPreview: GallerySelection?
    @State private var searchText: String = ""
    @State private var selectedTag: String = "全部"
    @State private var selectedWorld: String? = nil
    @State private var showingCreateHub: Bool = false
    @State private var pendingLaunch: ChatLaunch?
    @State private var editingCard: CharacterCard?
    @State private var mergeSourceCard: CharacterCard?

    private var worldLabels: [String] {
        store.allWorldLabels()
    }

    private var allTags: [String] {
        var set = Set<String>()
        for c in store.workspace.characters {
            for t in c.tags where !t.isEmpty { set.insert(t) }
        }
        return ["全部", "收藏"] + set.subtracting(["全部", "收藏"]).sorted()
    }

    private var filteredCharacters: [CharacterCard] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.workspace.characters.filter { card in
            if selectedTag == "收藏" && !card.isFavorite { return false }
            if selectedTag != "全部" && selectedTag != "收藏" && !card.tags.contains(selectedTag) { return false }
            if let selectedWorld {
                if selectedWorld == "__unassigned__" {
                    if card.normalizedWorldLabel != nil { return false }
                } else if card.normalizedWorldLabel != selectedWorld { return false }
            }
            guard !q.isEmpty else { return true }
            return card.name.localizedCaseInsensitiveContains(q)
                || card.nickname.localizedCaseInsensitiveContains(q)
                || card.description.localizedCaseInsensitiveContains(q)
                || (card.normalizedWorldLabel?.localizedCaseInsensitiveContains(q) ?? false)
                || card.tags.contains(where: { $0.localizedCaseInsensitiveContains(q) })
        }
    }

    @AppStorage("library.compactPortraits") private var compact = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var tagSelectionNS
    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: compact ? 98 : 148), spacing: 12)]
    }

    private func latestSoloChats() -> [UUID: ChatSession] {
        var latest: [UUID: ChatSession] = [:]
        for chat in store.workspace.sessions where !chat.isGroupChat && chat.characterIds.count == 1 {
            guard let id = chat.characterIds.first else { continue }
            if let previous = latest[id], previous.updatedAt >= chat.updatedAt { continue }
            latest[id] = chat
        }
        return latest
    }

    var body: some View {
        let results = filteredCharacters
        let filtering = selectedTag != "全部" || selectedWorld != nil || !searchText.isEmpty
        let recent = latestSoloChats()
        let worlds = worldLabels
        let counts = store.workspace.gallery.items.reduce(into: [UUID: Int]()) { result, photo in
            for id in photo.boundCharacterIds { result[id, default: 0] += 1 }
        }
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 4) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(allTags, id: \.self) { tag in
                                let active = selectedTag == tag
                                Button {
                                    withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.78)) {
                                        selectedTag = tag
                                    }
                                    Haptics.selection()
                                } label: {
                                    HStack(spacing: 4) {
                                        if tag == "收藏" {
                                            Image(systemName: "star.fill")
                                                .font(.caption2)
                                                .foregroundColor(active ? TavoPalette.champagneInk : TavoPalette.lamplight)
                                        }
                                        Text(tag).font(.subheadline.weight(active ? .semibold : .medium))
                                    }
                                    .padding(.horizontal, 14)
                                    .frame(minHeight: 33)
                                    .foregroundColor(active ? TavoPalette.champagneInk : TavoPalette.textSecondary)
                                    .background {
                                        if active {
                                            Capsule()
                                                .fill(TavoPalette.primaryGradient)
                                                .shadow(color: Color(hex: "#5ECFC6").opacity(0.28), radius: 8, x: 0, y: 2)
                                                .matchedGeometryEffect(id: "libraryTagPill", in: tagSelectionNS)
                                        } else {
                                            Capsule().fill(Color.white.opacity(0.06))
                                        }
                                    }
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(ScalePressButtonStyle(scale: 0.95))
                                .accessibilityAddTraits(active ? .isSelected : [])
                            }
                        }
                        .padding(.horizontal, 16)
                    }

                    if !worlds.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(worlds + ["__unassigned__"], id: \.self) { world in
                                    let active = selectedWorld == world
                                    let label = world == "__unassigned__" ? "未标世界观" : world
                                    Button {
                                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                                            selectedWorld = active ? nil : world
                                        }
                                        Haptics.selection()
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: "globe.asia.australia")
                                                .font(.system(size: 10, weight: .semibold))
                                            Text(label)
                                                .font(.caption.weight(active ? .semibold : .medium))
                                        }
                                        .padding(.horizontal, 11)
                                        .frame(height: 30)
                                        .foregroundColor(active ? TavoPalette.champagneInk : TavoPalette.lamplight)
                                        .background(active ? AnyShapeStyle(TavoPalette.lamplight) : AnyShapeStyle(TavoPalette.lamplight.opacity(0.12)), in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }

                    libraryControls(count: results.count)
                    if results.isEmpty {
                        EmptyStateCard(
                            icon: "person.crop.rectangle.stack",
                            title: "还没有匹配的角色",
                            subtitle: filtering ? "试试其他关键词，或清除搜索和标签。" : "点击右上角「＋」新建角色，或导入 JSON / PNG / CHARX 角色卡。",
                            actionTitle: filtering ? "清除筛选" : "新建或导入角色"
                        ) {
                            if filtering {
                                selectedTag = "全部"
                                selectedWorld = nil
                                searchText = ""
                            } else { showingCreateHub = true }
                        }
                    } else {
                        LazyVGrid(columns: columns, spacing: 11) {
                            ForEach(results) { card in
                                NavigationLink {
                                    CharacterDetailView(characterId: card.id, onStartSession: onStartSession)
                                } label: {
                                    TavoPortraitCharacterCard(
                                        card: card,
                                        previous: recent[card.id],
                                        resume: { chat in
                                            store.selectSession(chat.id)
                                            onStartSession(chat)
                                        },
                                        onStartChat: {
                                            pendingLaunch = ChatLaunch { start in
                                                onStartSession(store.createSession(for: card, start: start))
                                            }
                                        },
                                        onEdit: {
                                            editingCard = card
                                        },
                                        onToggleFavorite: {
                                            var copy = card
                                            copy.isFavorite.toggle()
                                            store.upsertCharacter(copy)
                                            Haptics.selection()
                                        },
                                        onMergeAsVersion: {
                                            mergeSourceCard = card
                                        },
                                        onDelete: {
                                            store.deleteCharacter(id: card.id)
                                        }
                                    )
                                }
                                .buttonStyle(ScalePressButtonStyle())
                                .overlay(alignment: .topTrailing) {
                                    if let count = counts[card.id] {
                                        GalleryCountButton(count: count) {
                                            galleryPreview = GallerySelection(photos: card.orderedPhotos(store.workspace.gallery), characterID: card.id)
                                        }
                                        .padding(.trailing, 52).padding(.top, 5)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                    }
                }
                .padding(.vertical, 8)
                .frame(maxWidth: 1060)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(TavoPalette.ambientCanvasGradient.ignoresSafeArea())
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索名字、标签或设定")
            .navigationTitle("角色库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(TavoPalette.surfaceDark, for: .navigationBar)
            .toolbar {
                if let onDismiss = onDismiss {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button(action: onDismiss) {
                            Image(systemName: "chevron.left")
                                .foregroundColor(TavoPalette.textPrimary)
                        }
                        .accessibilityLabel("返回对话")
                    }
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button { showingGallery = true } label: {
                        Text("美图库").font(.subheadline.bold())
                    }.foregroundColor(TavoPalette.champagne)
                    NavigationLink {
                        WebSearchView(mode: .card)
                    } label: {
                        Label("联网制卡", systemImage: "globe.asia.australia")
                            .labelStyle(.titleOnly).font(.subheadline.weight(.medium))
                            .foregroundColor(TavoPalette.champagne)
                    }
                    Button {
                        showingCreateHub = true
                        Haptics.light()
                    } label: {
                        Image(systemName: "plus")
                            .font(.body.weight(.semibold))
                            .foregroundColor(TavoPalette.champagneInk)
                            .frame(width: 30, height: 30)
                            .background(TavoPalette.primaryGradient, in: Circle())
                    }
                    .accessibilityLabel("新建或导入角色")
                    .buttonStyle(ScalePressButtonStyle())
                }
            }
            .fullScreenCover(isPresented: $showingGallery) { BeautyGalleryView() }
            .fullScreenCover(item: $galleryPreview) { FullscreenImageGalleryView(selection: $0) }
            .sheet(isPresented: $showingCreateHub) {
                CreateCharacterHubView()
            }
            .chatLaunchSheet($pendingLaunch)
            .sheet(item: $editingCard) { card in
                CharacterEditorView(existingCard: card)
            }
            .sheet(item: $mergeSourceCard) { source in
                MergeCharacterAsVersionSheet(sourceCard: source) { _ in }
            }
            .onAppear {
                store.refreshPendingFolderCount()
            }
        }
    }

    private func libraryControls(count: Int) -> some View {
        let pending = store.pendingFolderImportCount
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(count) 位角色").font(.subheadline.weight(.medium)).monospacedDigit()
                    .foregroundColor(TavoPalette.textSecondary)
                Button { showingGallery = true } label: {
                    Text("美照 \(store.workspace.gallery.summary)")
                        .font(.caption2.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.85)
                        .foregroundColor(TavoPalette.champagne)
                }
            }
            Spacer(minLength: 0)
            Button {
                _ = store.scanDedicatedFolders()
            } label: {
                Label(pending > 0 ? "导入 \(pending) 项" : "扫描文件夹", systemImage: "folder")
                    .foregroundColor(pending > 0 ? TavoPalette.champagne : TavoPalette.textSecondary)
                    .frame(minHeight: 44)
            }
            .accessibilityHint("从文件 App 中的私人邻域文件夹导入角色卡等资源")
            Rectangle().fill(TavoPalette.hairline).frame(width: 1, height: 14)
            Button {
                Haptics.selection()
                withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.86)) {
                    compact.toggle()
                }
            } label: {
                Label(compact ? "大图" : "紧凑", systemImage: compact ? "square.grid.2x2" : "square.grid.3x3")
                    .foregroundColor(TavoPalette.champagne)
                    .frame(minHeight: 44)
            }
        }
        .font(.footnote.weight(.medium))
        .buttonStyle(ScalePressButtonStyle())
        .padding(.horizontal, 16)
    }
}

// Let the grid determine the footprint before an aspect-fill image is measured.
struct PortraitTile<Content: View>: View {
    let compact: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        Color.clear
            .frame(minWidth: 0, maxWidth: .infinity)
            .frame(height: compact ? 158 : 228)
            .overlay { content() }
            .clipped()
            .contentShape(Rectangle())
    }
}

private struct TavoPortraitCharacterCard: View {
    @AppStorage("library.compactPortraits") private var compact = false
    let card: CharacterCard
    let previous: ChatSession?
    let resume: (ChatSession) -> Void
    let onStartChat: () -> Void
    let onEdit: () -> Void
    let onToggleFavorite: () -> Void
    let onMergeAsVersion: () -> Void
    let onDelete: () -> Void

    var body: some View {
        PortraitTile(compact: compact) {
            ZStack(alignment: .bottom) {
                AvatarView(
                    fileName: card.versions.isEmpty ? card.displayPortrait : card.resolvedCard().displayPortrait,
                    fallbackTitle: card.displayName,
                    size: compact ? 158 : 228,
                    shape: .rounded,
                    fillContainer: true
                )
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .clipped()
                .allowsHitTesting(false)

                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.32),
                        .init(color: Color.black.opacity(0.14), location: 0.55),
                        .init(color: Color(hex: "#030A13").opacity(0.94), location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack {
                    HStack {
                        if card.isFavorite {
                            Image(systemName: "star.fill")
                                .font(.system(size: compact ? 11 : 12.5, weight: .semibold))
                                .foregroundColor(TavoPalette.lamplight)
                                .frame(width: 28, height: 28)
                                .background(Color.black.opacity(0.56), in: Circle())
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.24), lineWidth: 0.6))
                                .padding(.leading, 9)
                                .accessibilityLabel("已收藏")
                        }
                        Spacer()
                        Menu {
                            if let chat = previous {
                                Button { resume(chat) } label: {
                                    Label("继续上次对话", systemImage: "arrow.uturn.right")
                                }
                            }
                            Button(action: onStartChat) {
                                Label("新建对话", systemImage: "bubble.left.and.bubble.right")
                            }
                            Button(action: onEdit) {
                                Label("编辑角色卡", systemImage: "pencil")
                            }
                            Button(action: onToggleFavorite) {
                                Label(card.isFavorite ? "取消收藏" : "收藏角色", systemImage: card.isFavorite ? "star.slash" : "star")
                            }
                            Button(action: onMergeAsVersion) {
                                Label("合并为其他角色的版本卡", systemImage: "square.stack.3d.down.right")
                            }
                            Divider()
                            Button(role: .destructive, action: onDelete) {
                                Label("移至最近删除", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(.white)
                                .frame(width: 28, height: 28)
                                .background(Color.black.opacity(0.56), in: Circle())
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.24), lineWidth: 0.6))
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("角色操作")
                    }

                    Spacer()

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            if let world = card.normalizedWorldLabel {
                                Text(world)
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundColor(TavoPalette.lamplight)
                                    .lineLimit(1)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color.black.opacity(0.58), in: Capsule())
                            }
                            if card.slotCount > 1 {
                                HStack(spacing: 4) {
                                    Circle().fill(TavoPalette.champagne).frame(width: 5, height: 5)
                                    Text("\(card.activeLabel) · \(card.slotCount)版").lineLimit(1)
                                }
                                .font(.caption2.bold()).padding(.horizontal, 7).padding(.vertical, 3)
                                .background(.black.opacity(0.52), in: Capsule())
                            }
                        }
                        Text(card.displayName)
                            .font(compact ? .subheadline.weight(.semibold) : .title3.weight(.semibold))
                            .foregroundColor(.white)
                            .shadow(color: .black.opacity(0.55), radius: 6, x: 0, y: 2)
                            .lineLimit(2)
                        if !card.tags.isEmpty {
                            Text(card.tags.prefix(compact ? 1 : 2).joined(separator: "  ·  "))
                                .font(compact ? .caption2 : .caption)
                                .foregroundColor(.white.opacity(0.80))
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(compact ? 10 : 14)
                }
            }
        }
        .background(TavoPalette.cardDark)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(TavoPalette.glassSpecularRim, lineWidth: 0.65)
                .allowsHitTesting(false)
        )
        .shadow(color: .black.opacity(0.26), radius: 6, x: 0, y: 3)
    }
}

// MARK: - Create / Import Character Hub

struct CreateCharacterHubView: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss

    @State private var showingEditor: Bool = false
    @State private var showingFileImporter: Bool = false
    @State private var showingURLImporter: Bool = false
    @State private var selectedPNGPhotoItem: PhotosPickerItem?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    hubOptionCard(
                        icon: "person.badge.plus",
                        title: "新建角色",
                        subtitle: "从头编写角色设定，支持 <START> 分割多条开场白"
                    ) {
                        showingEditor = true
                    }

                    hubOptionCard(
                        icon: "doc.badge.plus",
                        title: "从文件导入角色卡",
                        subtitle: "支持 JSON、PNG、ZIP 或 CHARX 角色卡（CCv1 / V2 / V3）"
                    ) {
                        showingFileImporter = true
                    }

                    PhotosPicker(selection: $selectedPNGPhotoItem, matching: .images) {
                        VelvetCard {
                            HStack(spacing: 14) {
                                Image(systemName: "photo.on.rectangle.angled")
                                    .font(.title3)
                                    .foregroundColor(TavoPalette.champagne)
                                    .frame(width: 32)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("从相册导入 PNG 角色卡")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(TavoPalette.textPrimary)
                                    Text("无损读取原图内嵌的 ccv3 / chara 文本块")
                                        .font(.caption)
                                        .foregroundColor(TavoPalette.textSecondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundColor(TavoPalette.textTertiary)
                            }
                        }
                    }
                    .buttonStyle(ScalePressButtonStyle())

                    hubOptionCard(
                        icon: "link",
                        title: "从 URL 导入角色卡",
                        subtitle: "支持 Chub.ai 角色页链接及公开 PNG / JSON / CHARX 直链"
                    ) {
                        showingURLImporter = true
                    }

                    hubOptionCard(
                        icon: "folder.badge.plus",
                        title: "扫描「私人邻域」专属文件夹",
                        subtitle: "直接导入放在「我的 iPhone › 私人邻域 › 角色卡」中的所有卡包"
                    ) {
                        _ = store.scanDedicatedFolders()
                        dismiss()
                    }
                }
                .padding(16)
            }
            .background(TavoPalette.ambientCanvasGradient.ignoresSafeArea())
            .navigationTitle("创建与导入角色")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { dismiss() }
                }
            }
            .sheet(isPresented: $showingEditor) {
                CharacterEditorView(existingCard: nil) { dismiss() }
            }
            .sheet(isPresented: $showingFileImporter) {
                TavernFilePicker(allowsMultipleSelection: true) { urls in
                    Task {
                        for u in urls {
                            await store.handleIncomingFileURL(u)
                        }
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $showingURLImporter) {
                CharacterURLImportSheet { dismiss() }
            }
            .onChange(of: selectedPNGPhotoItem) { item in
                guard let item = item else { return }
                Task {
                    defer { selectedPNGPhotoItem = nil }
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        do {
                            try store.importRawData(data, fileName: "photo_card.png")
                            dismiss()
                        } catch {
                            store.showToast(error.localizedDescription, isError: true)
                        }
                    }
                }
            }
        }
    }

    private func hubOptionCard(icon: String, title: String, subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VelvetCard {
                HStack(spacing: 14) {
                    Image(systemName: icon)
                        .font(.title3)
                        .foregroundColor(TavoPalette.champagne)
                        .frame(width: 32)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(TavoPalette.textPrimary)
                        Text(subtitle)
                            .font(.caption)
                            .foregroundColor(TavoPalette.textSecondary)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundColor(TavoPalette.textTertiary)
                }
            }
        }
        .buttonStyle(ScalePressButtonStyle())
    }
}

private struct CharacterURLImportSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss

    @State private var urlDraft: String = ""
    @State private var isImporting: Bool = false
    let onImported: () -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    TextEditor(text: $urlDraft)
                        .frame(height: 110)
                        .padding(10)
                        .background(TavoPalette.cardDark)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(TavoPalette.hairline, lineWidth: 0.7)
                        )
                        .overlay(
                            Group {
                                if urlDraft.isEmpty {
                                    Text("在此处粘贴或输入角色链接…")
                                        .font(.subheadline)
                                        .foregroundColor(TavoPalette.textTertiary)
                                        .padding(16)
                                        .allowsHitTesting(false)
                                }
                            },
                            alignment: .topLeading
                        )

                    HStack {
                        Spacer()
                        Button {
                            if let clip = UIPasteboard.general.string {
                                urlDraft = clip
                                Haptics.selection()
                            }
                        } label: {
                            Label("粘贴剪贴板", systemImage: "doc.on.clipboard")
                                .font(.caption.weight(.medium))
                                .foregroundColor(TavoPalette.champagne)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(TavoPalette.cardDark)
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(TavoPalette.hairline, lineWidth: 0.6))
                        }
                    }
                }

                Spacer()

                ChampagnePillButton(
                    title: isImporting ? "正在解析导入…" : "开始导入",
                    isDisabled: urlDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isImporting
                ) {
                    isImporting = true
                    let target = urlDraft
                    Task {
                        await store.importFromURLString(target)
                        isImporting = false
                        dismiss()
                        onImported()
                    }
                }
            }
            .padding(16)
            .background(TavoPalette.ambientCanvasGradient.ignoresSafeArea())
            .navigationTitle("从 URL 导入角色")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }
}
