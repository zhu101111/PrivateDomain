import SwiftUI

struct GallerySelection: Identifiable {
    let id = UUID()
    let photos: [GalleryPhoto]
    var index = 0
    var characterID: UUID?
}

struct ComposerPhotoThumbnail: View {
    let data: Data
    @State private var thumbnail: UIImage?

    var body: some View {
        TavoPalette.cardDark.overlay {
            if let thumbnail { Image(uiImage: thumbnail).resizable().scaledToFill() }
            else { ProgressView() }
        }
        .task(id: data) {
            thumbnail = nil
            let preview = await Task.detached(priority: .userInitiated) {
                GalleryImageLoader.thumbnail(data, pixels: 192)
            }.value
            if !Task.isCancelled { thumbnail = preview }
        }
    }
}

struct GalleryImage: View {
    @EnvironmentObject private var store: TavernStore
    var fileName = ""
    var url: URL?
    var pixels = 560
    var fill = true
    @State private var image: UIImage?
    @State private var missing = false

    var body: some View {
        Color.clear.overlay {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: fill ? .fill : .fit)
            } else if missing {
                Image(systemName: "photo").foregroundColor(TavoPalette.textTertiary)
            } else {
                ProgressView().tint(TavoPalette.champagne)
            }
        }
        .background(TavoPalette.cardDark)
        .clipped()
        .task(id: url?.path ?? fileName) {
            missing = false
            guard let path = url ?? store.storage.mediaURL(for: fileName) else {
                image = nil
                missing = true
                return
            }
            if pixels <= 640, let cached = AvatarImageCache.shared.image(forKey: "\(path.path)#\(pixels)") {
                if image !== cached { image = cached }
                return
            }
            image = nil
            let result = await GalleryImageLoader.shared.image(at: path, pixels: pixels, cached: pixels <= 640)
            guard !Task.isCancelled else { return }
            image = result
            missing = result == nil
        }
        .onDisappear { if pixels > 640 { image = nil } }
    }
}

struct PhotoTile: View {
    @EnvironmentObject private var store: TavernStore
    let photo: GalleryPhoto
    var fixedAspect: CGFloat?

    var body: some View {
        GalleryImage(fileName: photo.fileName)
            .aspectRatio(fixedAspect ?? photo.aspect, contentMode: .fit)
            .overlay(alignment: .topLeading) {
                if photo.hasEmbeddedCard {
                    let active = photo.boundCharacterIds.contains { id in
                        guard let card = store.character(for: id) else { return false }
                        return card.versionID(for: photo) == card.activeSlotID
                    }
                    VersionBadge(active: active).padding(7)
                }
            }
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 4) {
                    if photo.isFavorite { Image(systemName: "heart.fill").foregroundColor(.pink) }
                    if photo.useAsSceneArt { Text("剧") }
                    if photo.useAsWallpaper { Text("壁") }
                    if let label = photo.resolutionLabel { Text(label).foregroundColor(TavoPalette.plumMuted) }
                }
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.72)
                .padding(.horizontal, 7).padding(.vertical, 4)
                .background(Color.black.opacity(0.58), in: Capsule())
                .opacity(photo.isFavorite || photo.useAsSceneArt || photo.useAsWallpaper || photo.resolutionLabel != nil ? 1 : 0)
                .padding(7)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(TavoPalette.hairline))
    }
}

struct GalleryChip: View {
    let title: String
    var active = false
    var icon: String?
    var card: CharacterCard?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let card { AvatarView(fileName: card.resolvedCard().displayPortrait, fallbackTitle: card.displayName, size: 23) }
                if let icon { Image(systemName: icon) }
                Text(title).lineLimit(1)
            }
            .font(.subheadline.weight(.medium))
            .foregroundColor(active ? TavoPalette.champagneInk : TavoPalette.textPrimary)
            .padding(.horizontal, 11).frame(height: 34)
            .background { if active { Capsule().fill(TavoPalette.primaryGradient) } }
            .liquidGlass(in: Capsule(), shadowRadius: 0, useMaterial: false)
            .frame(minHeight: 42)
        }.buttonStyle(ScalePressButtonStyle())
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct GalleryStrip<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 7) { content() }.padding(.horizontal, 16)
        }.frame(height: 44)
    }
}

struct GalleryEditor: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let photos: [GalleryPhoto]
    @State private var characters: [UUID: Bool] = [:]
    @State private var categories: [UUID: Bool] = [:]
    @State private var scene: Bool?
    @State private var wallpaper: Bool?
    @State private var title = ""
    @State private var note = ""
    @State private var categoryName = ""
    @State private var mounting = Set<UUID>()
    @State private var activate = false
    @State private var busy = false
    @State private var mountError = ""

    private func targets(for photo: GalleryPhoto) -> [UUID] {
        store.workspace.characters.compactMap { root in
            (characters[root.id] ?? photo.boundCharacterIds.contains(root.id)) ? root.id : nil
        }
    }

    private func choice(_ name: String, value: Bool?, card: CharacterCard? = nil, change: @escaping (Bool) -> Void) -> some View {
        Button { change(value != true) } label: {
            HStack {
                if let card { AvatarView(fileName: card.resolvedCard().displayPortrait, fallbackTitle: name, size: 32) }
                Text(name).foregroundColor(TavoPalette.textPrimary)
                Spacer()
                if value == nil { Text("部分").font(.caption) }
                Image(systemName: value == nil ? "minus.square.fill" : value == true ? "checkmark.square.fill" : "square")
            }.contentShape(Rectangle())
        }
    }

    private func common(_ matches: (GalleryPhoto) -> Bool) -> Bool? {
        let count = photos.filter(matches).count
        if count == 0 { return false }
        return count == photos.count ? true : nil
    }

    private func save() {
        store.editPhotos(Set(photos.map(\.id))) { item in
            if photos.count == 1 { item.title = title; item.note = note }
            if let scene { item.useAsSceneArt = scene }
            if let wallpaper { item.useAsWallpaper = wallpaper }
            for (id, selected) in characters {
                item.boundCharacterIds.removeAll { $0 == id }
                if selected { item.boundCharacterIds.append(id) }
            }
            for (id, selected) in categories {
                item.categoryIds.removeAll { $0 == id }
                if selected { item.categoryIds.append(id) }
            }
        }
        guard !mounting.isEmpty else { dismiss(); return }
        busy = true
        Task {
            defer { busy = false }
            var failures = 0
            for item in photos where mounting.contains(item.id) {
                for id in targets(for: item) {
                    do {
                        try await store.mountVersion(photoId: item.id, characterId: id, activate: activate)
                    } catch { failures += 1 }
                }
            }
            if failures == 0 { dismiss() }
            else { mountError = "\(failures) 个版本挂载失败，请检查原图内的角色卡数据。其他更改已保存。" }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("绑定角色 · 可多选") {
                    if photos.count > 1 {
                        Text("「部分」表示所选图片的设置不同。保存时只调整你改动的选项。")
                            .font(.caption).foregroundColor(TavoPalette.textSecondary)
                    }
                    if store.workspace.characters.isEmpty { Text("角色库为空，可先保留未绑定状态。") }
                    ForEach(store.workspace.characters) { card in
                        choice(card.displayName, value: characters[card.id] ?? common { $0.boundCharacterIds.contains(card.id) },
                               card: card) { characters[card.id] = $0 }
                    }
                    Button("全部解绑", role: .destructive) {
                        for card in store.workspace.characters { characters[card.id] = false }
                    }
                }
                if photos.contains(where: { $0.hasEmbeddedCard }) {
                    Section("挂载为所绑角色的版本卡") {
                        ForEach(photos.filter { $0.hasEmbeddedCard }) { photo in
                            choice(photo.title.isEmpty ? photo.embeddedCardName ?? "含角色卡 PNG" : photo.title,
                                   value: mounting.contains(photo.id)) { enabled in
                                if enabled { mounting.insert(photo.id) } else { mounting.remove(photo.id) }
                            }
                        }
                        if !mounting.isEmpty {
                            choice("同时设为生效版", value: activate) { activate = $0 }
                            Text("每张勾选的图都需绑定角色。多张同时生效时以最后一张为准。").font(.caption)
                        }
                        if !mountError.isEmpty { Text(mountError).foregroundColor(TavoPalette.lamplight) }
                    }
                }
                Section("图片用途") {
                    choice("可作剧情图", value: scene ?? common { $0.useAsSceneArt }) { scene = $0 }
                    choice("加入壁纸轮播", value: wallpaper ?? common { $0.useAsWallpaper }) { wallpaper = $0 }
                }
                Section("分类") {
                    ForEach(store.workspace.gallery.categories) { category in
                        choice(category.name, value: categories[category.id] ?? common { $0.categoryIds.contains(category.id) }) {
                            categories[category.id] = $0
                        }
                    }
                    HStack {
                        TextField("新分类", text: $categoryName)
                        Button("新建") {
                            if let id = store.saveCategory(categoryName) { categories[id] = true; categoryName = "" }
                        }
                    }
                }
                if photos.count == 1 {
                    Section("图片信息") {
                        TextField("标题", text: $title)
                        TextField("备注", text: $note, axis: .vertical).lineLimit(2...8)
                    }
                }
            }
            .scrollContentBackground(.hidden).background(TavoPalette.ambientCanvasGradient.ignoresSafeArea())
            .navigationTitle(photos.count == 1 ? "绑定与编辑" : "批量整理 \(photos.count) 张")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("保存", action: save).disabled(busy || photos.contains { mounting.contains($0.id) && targets(for: $0).isEmpty }) }
            }
            .onAppear { title = photos.first?.title ?? ""; note = photos.first?.note ?? "" }
        }
        .preferredColorScheme(.dark).tint(TavoPalette.champagne)
        .disabled(busy).interactiveDismissDisabled(busy)
        .presentationDetents([.medium, .large])
    }
}

extension TavernStore {
    @discardableResult
    func saveCategory(_ value: String, replacing id: UUID? = nil) -> UUID? {
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        if let existing = workspace.gallery.categories.first(where: { $0.name == name }) { return existing.id }
        let result = id ?? UUID()
        if let i = workspace.gallery.categories.firstIndex(where: { $0.id == result }) {
            workspace.gallery.categories[i].name = name
        } else {
            let order = (workspace.gallery.categories.map(\.sortOrder).max() ?? -1) + 1
            workspace.gallery.categories.append(GalleryCategory(id: result, name: name, sortOrder: order))
        }
        scheduleSave()
        return result
    }
}
