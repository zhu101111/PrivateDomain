import PhotosUI
import SwiftUI

struct CharacterLibraryView: View {
    @EnvironmentObject private var store: TavernStore
    let onStartSession: (ChatSession) -> Void

    @State private var searchText: String = ""
    @State private var selectedTag: String = "全部"
    @State private var showingFileImporter: Bool = false
    @State private var showingURLImportSheet: Bool = false
    @State private var urlDraft: String = ""
    @State private var isImportingURL: Bool = false
    @State private var showingCreateEditor: Bool = false
    @State private var selectedPNGPickerItem: PhotosPickerItem?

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

    private let columns = [
        GridItem(.adaptive(minimum: 158), spacing: 14)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Tag filter strip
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
                                        .padding(.vertical, 7)
                                        .background(selectedTag == tag ? Color.accentColor : Color(UIColor.secondarySystemGroupedBackground))
                                        .foregroundColor(selectedTag == tag ? .white : .primary)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(ScalePressButtonStyle())
                            }
                        }
                        .padding(.horizontal, 16)
                    }

                    // Quick import action bar (imitating Tavo multi-channel import)
                    HStack(spacing: 10) {
                        Button {
                            showingFileImporter = true
                        } label: {
                            importChip(icon: "doc.badge.plus", title: "文件导入", subtitle: "PNG/JSON/CHARX", colors: [Color(hex: "#6C5CE7"), Color(hex: "#8E7BF4")])
                        }
                        .buttonStyle(ScalePressButtonStyle())

                        PhotosPicker(selection: $selectedPNGPickerItem, matching: .images) {
                            importChip(icon: "photo.badge.plus", title: "相册卡图", subtitle: "原图 PNG 解析", colors: [Color(hex: "#D97706"), Color(hex: "#F59E0B")])
                        }
                        .buttonStyle(ScalePressButtonStyle())

                        Button {
                            showingURLImportSheet = true
                        } label: {
                            importChip(icon: "link.badge.plus", title: "链接导入", subtitle: "Chub / 直链", colors: [Color(hex: "#2563EB"), Color(hex: "#60A5FA")])
                        }
                        .buttonStyle(ScalePressButtonStyle())
                    }
                    .padding(.horizontal, 16)

                    if filteredCharacters.isEmpty {
                        EmptyStateCard(
                            icon: "person.crop.rectangle.stack.fill",
                            title: "没有找到匹配的角色",
                            subtitle: "你可以自建角色，或从文件、相册原图 PNG、Chub 链接导入 CCv1 / CCv2 / CCv3 / CHARX 角色卡。",
                            actionTitle: "新建角色"
                        ) {
                            showingCreateEditor = true
                        }
                    } else {
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(filteredCharacters) { card in
                                NavigationLink {
                                    CharacterDetailView(characterId: card.id, onStartSession: onStartSession)
                                } label: {
                                    CharacterGridCard(card: card)
                                }
                                .buttonStyle(ScalePressButtonStyle())
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
                .padding(.vertical, 12)
            }
            .background(Color(UIColor.systemGroupedBackground))
            .searchable(text: $searchText, prompt: "搜索角色名、设定或标签")
            .navigationTitle("角色库")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showingCreateEditor = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                }
            }
            .sheet(isPresented: $showingFileImporter) {
                TavernFilePicker(allowsMultipleSelection: true) { urls in
                    Task {
                        for u in urls {
                            await store.handleIncomingFileURL(u)
                        }
                    }
                }
            }
            .sheet(isPresented: $showingCreateEditor) {
                CharacterEditorView(existingCard: nil)
            }
            .sheet(isPresented: $showingURLImportSheet) {
                NavigationStack {
                    Form {
                        Section("输入角色卡链接") {
                            TextField("https://chub.ai/characters/... 或 .png/.json/.charx 直链", text: $urlDraft)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        Section {
                            Text("支持公开的 Chub.ai 角色页链接，以及直接指向 .png、.json、.charx 文件的下载链接。")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .navigationTitle("从 URL 导入角色卡")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) {
                            Button("取消") { showingURLImportSheet = false }
                        }
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button {
                                isImportingURL = true
                                let link = urlDraft
                                Task {
                                    await store.importFromURLString(link)
                                    isImportingURL = false
                                    urlDraft = ""
                                    showingURLImportSheet = false
                                }
                            } label: {
                                if isImportingURL {
                                    ProgressView()
                                } else {
                                    Text("导入")
                                }
                            }
                            .disabled(urlDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isImportingURL)
                        }
                    }
                }
            }
            .onChange(of: selectedPNGPickerItem) { item in
                guard let item = item else { return }
                Task {
                    defer { selectedPNGPickerItem = nil }
                    // Load raw Data directly so PNG tEXt/ccv3 chunks are never stripped by UIImage re-encoding
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        do {
                            try store.importRawData(data, fileName: "photo_card.png")
                        } catch {
                            store.showToast(error.localizedDescription, isError: true)
                        }
                    } else {
                        store.showToast("读取相册原图失败", isError: true)
                    }
                }
            }
        }
    }

    private func importChip(icon: String, title: String, subtitle: String, colors: [Color]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            GradientIconBadge(systemName: icon, colors: colors, size: 30)
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundColor(.primary)
            Text(subtitle)
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct CharacterGridCard: View {
    let card: CharacterCard

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                AvatarView(
                    fileName: card.avatarFileName,
                    fallbackTitle: card.displayName,
                    size: 152,
                    shape: .rounded
                )
                .frame(maxWidth: .infinity)

                HStack(spacing: 4) {
                    Text(card.sourceSpec.displayLabel)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.55))
                        .clipShape(Capsule())
                    if card.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.system(size: 11))
                            .foregroundColor(.yellow)
                            .padding(4)
                            .background(Color.black.opacity(0.55))
                            .clipShape(Circle())
                    }
                }
                .padding(8)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(card.displayName)
                    .font(.headline)
                    .foregroundColor(.primary)
                    .lineLimit(1)

                Text(card.personality.isEmpty ? card.description : card.personality)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
                    .frame(height: 32, alignment: .topLeading)

                if !card.tags.isEmpty {
                    Text(card.tags.prefix(2).joined(separator: " · "))
                        .font(.caption2)
                        .foregroundColor(.accentColor)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 4)
        }
        .padding(10)
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.05), radius: 5, x: 0, y: 2)
    }
}
