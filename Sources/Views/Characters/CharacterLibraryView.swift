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
    @State private var editingCard: CharacterCard?

    private var allTags: [String] {
        var set = Set<String>()
        for c in store.workspace.characters {
            for t in c.tags where !t.isEmpty { set.insert(t) }
        }
        return ["全部", "收藏"] + set.sorted()
    }

    private var filteredCharacters: [CharacterCard] {
        store.workspace.characters.filter { card in
            if selectedTag == "收藏" && !card.isFavorite { return false }
            if selectedTag != "全部" && selectedTag != "收藏" && !card.tags.contains(selectedTag) { return false }
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !q.isEmpty else { return true }
            return card.name.localizedCaseInsensitiveContains(q)
                || card.nickname.localizedCaseInsensitiveContains(q)
                || card.description.localizedCaseInsensitiveContains(q)
                || card.tags.contains(where: { $0.localizedCaseInsensitiveContains(q) })
        }
    }

    // 3-column compact portrait grid matching Tavo 00:35
    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Tag pills
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(allTags, id: \.self) { tag in
                                Button {
                                    selectedTag = tag
                                    Haptics.selection()
                                } label: {
                                    Text(tag)
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(selectedTag == tag ? Color(hex: "#7C3AED") : TavoPalette.cardDark)
                                        .foregroundColor(selectedTag == tag ? .white : .secondary)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(ScalePressButtonStyle())
                            }
                        }
                        .padding(.horizontal, 14)
                    }

                    if filteredCharacters.isEmpty {
                        EmptyStateCard(
                            icon: "person.crop.rectangle.stack.fill",
                            title: "还没有匹配的角色",
                            subtitle: "点击右上角「+ 新建」可自建角色，或从 JSON / PNG / ZIP / CHARX / URL 导入角色卡。",
                            actionTitle: "新建或导入角色"
                        ) {
                            showingCreateHub = true
                        }
                    } else {
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(filteredCharacters) { card in
                                NavigationLink {
                                    CharacterDetailView(characterId: card.id, onStartSession: onStartSession)
                                } label: {
                                    TavoPortraitCharacterCard(
                                        card: card,
                                        onStartChat: {
                                            let s = store.createSession(for: card)
                                            onStartSession(s)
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
            .background(TavoPalette.surfaceDark.ignoresSafeArea())
            .searchable(text: $searchText, prompt: "搜索角色")
            .navigationTitle("角色")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let onDismiss = onDismiss {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button(action: onDismiss) {
                            Image(systemName: "chevron.left")
                        }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showingCreateHub = true
                        Haptics.light()
                    } label: {
                        Text("+ 新建")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 14)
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
            .sheet(item: $editingCard) { card in
                CharacterEditorView(existingCard: card)
            }
        }
    }
}

private struct TavoPortraitCharacterCard: View {
    let card: CharacterCard
    let onStartChat: () -> Void
    let onEdit: () -> Void
    let onToggleFavorite: () -> Void
    let onDelete: () -> Void

    var body: some View {
        ZStack(alignment: .bottom) {
            AvatarView(
                fileName: card.avatarFileName,
                fallbackTitle: card.displayName,
                size: 146,
                shape: .rounded
            )
            .frame(maxWidth: .infinity)
            .frame(height: 158)
            .clipped()

            LinearGradient(
                colors: [.clear, Color.black.opacity(0.78)],
                startPoint: .center,
                endPoint: .bottom
            )

            VStack {
                HStack {
                    if card.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.system(size: 10))
                            .foregroundColor(.yellow)
                            .padding(5)
                            .background(Color.black.opacity(0.45))
                            .clipShape(Circle())
                    }
                    Spacer()
                    Menu {
                        Button(action: onStartChat) {
                            Label("立即开始对话", systemImage: "bubble.left.and.bubble.right")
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
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.white)
                            .padding(6)
                            .background(Color.black.opacity(0.42))
                            .clipShape(Circle())
                    }
                }
                .padding(6)
                Spacer()
                Text(card.displayName)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 6)
                    .padding(.bottom, 8)
            }
        }
        .frame(height: 158)
        .background(TavoPalette.cardDark)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 0.7)
        )
    }
}

// MARK: - Create / Import Character Hub (Mirroring Tavo 00:38 - 00:44)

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
                        iconColor: Color(hex: "#F472B6"),
                        title: "新建角色",
                        subtitle: "从头开始，创建一个新角色（支持 <START> 多开场白）"
                    ) {
                        showingEditor = true
                    }

                    hubOptionCard(
                        icon: "doc.badge.plus",
                        iconColor: Color(hex: "#EC4899"),
                        title: "从文件导入角色卡",
                        subtitle: "支持 JSON、PNG、ZIP 或 CHARX 角色卡文件（V1/V2/V3）"
                    ) {
                        showingFileImporter = true
                    }

                    PhotosPicker(selection: $selectedPNGPhotoItem, matching: .images) {
                        HStack(spacing: 14) {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.title2)
                                .foregroundColor(Color(hex: "#F59E0B"))
                                .frame(width: 34)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("从相册导入 PNG 角色卡")
                                    .font(.headline)
                                    .foregroundColor(.primary)
                                Text("直接读取原图 PNG 内的 ccv3 / chara 文本块")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(16)
                        .background(TavoPalette.cardDark)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(ScalePressButtonStyle())

                    hubOptionCard(
                        icon: "link",
                        iconColor: Color(hex: "#A855F7"),
                        title: "从 URL 导入角色卡",
                        subtitle: "使用各大社区角色网址（Chub / 公开 PNG / JSON 直链）自动解析"
                    ) {
                        showingURLImporter = true
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("支持 V1 / V2 / V3 角色卡与平台")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.secondary)
                            .padding(.top, 8)

                        let badges = ["PNG (chara/ccv3)", "CHARX (V3 ZIP)", "JSON (CCv1/v2/v3)", "Chub.ai 链接", "公开 PNG/JSON 链接", "SillyTavern 兼容"]
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
                            ForEach(badges, id: \.self) { label in
                                Text(label)
                                    .font(.caption2.weight(.medium))
                                    .foregroundColor(.secondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(TavoPalette.cardDark)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(TavoPalette.surfaceDark.ignoresSafeArea())
            .navigationTitle("创建角色")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { dismiss() }
                }
            }
            .sheet(isPresented: $showingEditor) {
                CharacterEditorView(existingCard: nil) {
                    dismiss()
                }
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
                CharacterURLImportSheet {
                    dismiss()
                }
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

    private func hubOptionCard(icon: String, iconColor: Color, title: String, subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundColor(iconColor)
                    .frame(width: 34)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.headline)
                        .foregroundColor(.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(16)
            .background(TavoPalette.cardDark)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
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
                        .padding(8)
                        .background(TavoPalette.cardDark)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            Group {
                                if urlDraft.isEmpty {
                                    Text("在此处粘贴或输入角色链接，仅支持输入一个链接…")
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                        .padding(14)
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
                                .foregroundColor(.primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(TavoPalette.cardDark)
                                .clipShape(Capsule())
                        }
                    }
                }

                Spacer()

                Button {
                    isImporting = true
                    let target = urlDraft
                    Task {
                        await store.importFromURLString(target)
                        isImporting = false
                        dismiss()
                        onImported()
                    }
                } label: {
                    HStack {
                        if isImporting { ProgressView().tint(.white) }
                        Text(isImporting ? "正在解析导入…" : "开始导入")
                            .font(.headline)
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(TavoPalette.primaryGradient)
                    .clipShape(Capsule())
                }
                .disabled(urlDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isImporting)
                .buttonStyle(ScalePressButtonStyle())
            }
            .padding(16)
            .background(TavoPalette.surfaceDark.ignoresSafeArea())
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
