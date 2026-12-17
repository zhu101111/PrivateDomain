import PhotosUI
import SwiftUI
import UIKit

struct CharacterLibraryView: View {
    @EnvironmentObject private var store: TavernStore
    var onDismiss: (() -> Void)? = nil
    let onStartSession: (ChatSession) -> Void

    @State private var searchText: String = ""
    @State private var selectedTag: String = "全部"
    @State private var showingCreateHub: Bool = false
    @State private var pendingLaunch: ChatLaunch?
    @State private var editingCard: CharacterCard?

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
            guard !q.isEmpty else { return true }
            return card.name.localizedCaseInsensitiveContains(q)
                || card.nickname.localizedCaseInsensitiveContains(q)
                || card.description.localizedCaseInsensitiveContains(q)
                || card.tags.contains(where: { $0.localizedCaseInsensitiveContains(q) })
        }
    }

    @AppStorage("library.compactPortraits") private var compact = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
        let filtering = selectedTag != "全部" || !searchText.isEmpty
        let recent = latestSoloChats()
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("\(results.count) 位角色")
                            .font(.subheadline.weight(.medium)).monospacedDigit()
                            .foregroundColor(TavoPalette.textSecondary)
                        Spacer()
                        Button {
                            Haptics.selection()
                            withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.86)) {
                                compact.toggle()
                            }
                        } label: {
                            Label(compact ? "大图" : "紧凑", systemImage: compact ? "square.grid.2x2" : "square.grid.3x3")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(TavoPalette.champagne)
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(ScalePressButtonStyle())
                    }
                    .padding(.horizontal, 16)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(allTags, id: \.self) { tag in
                                let active = selectedTag == tag
                                Button {
                                    selectedTag = tag
                                    Haptics.selection()
                                } label: {
                                    Text(tag)
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 13)
                                        .padding(.vertical, 6)
                                        .background(active ? TavoPalette.champagne : TavoPalette.cardDark)
                                        .foregroundColor(active ? TavoPalette.champagneInk : TavoPalette.textSecondary)
                                        .clipShape(Capsule())
                                        .overlay(
                                            Capsule().stroke(active ? Color.clear : TavoPalette.hairline, lineWidth: 0.5)
                                        )
                                }
                                .buttonStyle(ScalePressButtonStyle())
                            }
                        }
                        .padding(.horizontal, 14)
                    }

                    // Dedicated folder one-tap import strip
                    Button {
                        _ = store.scanDedicatedFolders()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "folder.fill")
                                .font(.subheadline)
                                .foregroundColor(TavoPalette.champagne)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("扫描「文件 › 私人邻域 › 角色卡」")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(TavoPalette.textPrimary)
                                Text(store.pendingFolderImportCount > 0 ? "发现 \(store.pendingFolderImportCount) 个待导入新文件，点击立即同步" : "拖入 PNG / JSON / CHARX 后点此一键批量导入")
                                    .font(.caption2)
                                    .foregroundColor(TavoPalette.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(TavoPalette.champagne)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .background(TavoPalette.cardDark)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(store.pendingFolderImportCount > 0 ? TavoPalette.champagne.opacity(0.45) : TavoPalette.hairline, lineWidth: 0.7)
                        )
                    }
                    .buttonStyle(ScalePressButtonStyle())
                    .padding(.horizontal, 14)

                    if results.isEmpty {
                        EmptyStateCard(
                            icon: "person.crop.rectangle.stack",
                            title: "还没有匹配的角色",
                            subtitle: filtering ? "试试其他关键词，或清除搜索和标签。" : "点击右上角「新建」自建角色，或导入 JSON / PNG / CHARX 角色卡。",
                            actionTitle: filtering ? "清除筛选" : "新建或导入角色"
                        ) {
                            if filtering {
                                selectedTag = "全部"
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
                                        onDelete: {
                                            store.deleteCharacter(id: card.id)
                                        }
                                    )
                                }
                                .buttonStyle(ScalePressButtonStyle())
                            }
                        }
                        .padding(.horizontal, 14)
                    }
                }
                .padding(.vertical, 10)
            }
            .background(TavoPalette.ambientCanvasGradient.ignoresSafeArea())
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索名字、标签或设定")
            .navigationTitle("角色")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let onDismiss = onDismiss {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button(action: onDismiss) {
                            Image(systemName: "chevron.left")
                                .foregroundColor(TavoPalette.textPrimary)
                        }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showingCreateHub = true
                        Haptics.light()
                    } label: {
                        Text("+ 新建")
                            .font(.caption.weight(.bold))
                            .foregroundColor(TavoPalette.champagneInk)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 6)
                            .background(TavoPalette.primaryGradient)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(ScalePressButtonStyle())
                }
            }
            .sheet(isPresented: $showingCreateHub) {
                CreateCharacterHubView()
            }
            .chatLaunchSheet($pendingLaunch)
            .sheet(item: $editingCard) { card in
                CharacterEditorView(existingCard: card)
            }
            .onAppear {
                store.refreshPendingFolderCount()
            }
        }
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
    let onDelete: () -> Void

    var body: some View {
        PortraitTile(compact: compact) {
            ZStack(alignment: .bottom) {
                AvatarView(
                    fileName: card.avatarFileName,
                    fallbackTitle: card.displayName,
                    size: compact ? 158 : 228,
                    shape: .rounded,
                    fillContainer: true
                )
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .clipped()
                .allowsHitTesting(false)

                LinearGradient(
                    colors: [.clear, Color.black.opacity(0.22), Color.black.opacity(0.84)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack {
                    HStack {
                        if card.isFavorite {
                            Image(systemName: "star.fill")
                                .font(.system(size: 9))
                                .foregroundColor(TavoPalette.champagne)
                                .padding(5)
                                .background(Color.black.opacity(0.5))
                                .clipShape(Circle())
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
                            Divider()
                            Button(role: .destructive, action: onDelete) {
                                Label("移至最近删除", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.white.opacity(0.9))
                                .padding(6)
                                .background(Color.black.opacity(0.45))
                                .clipShape(Circle())
                        }
                    }
                    .padding(7)

                    Spacer()

                    VStack(alignment: .leading, spacing: 4) {
                        Text(card.displayName)
                            .font(compact ? .caption.weight(.semibold) : .headline)
                            .foregroundColor(.white)
                            .lineLimit(2)
                        if let firstTag = card.tags.first {
                            Text(firstTag)
                                .font(.system(size: 9.5))
                                .foregroundColor(TavoPalette.champagneSoft.opacity(0.82))
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(compact ? 9 : 14)
                }
            }
        }
        .background(TavoPalette.cardDark)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(TavoPalette.hairline, lineWidth: 0.7)
        )
        .shadow(color: .black.opacity(0.24), radius: 6, x: 0, y: 3)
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
