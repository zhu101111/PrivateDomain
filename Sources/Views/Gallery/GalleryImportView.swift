import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

private struct PendingPhoto: Identifiable {
    let id = UUID()
    let url: URL
    var scene: Bool
    var wallpaper: Bool
    let info: GalleryMetadata
    var mount: Bool
    var activate = false
    var label = ""
}

struct GalleryImportView: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    @State private var selections: [PhotosPickerItem] = []
    @State private var files = false
    @State private var items: [PendingPhoto] = []
    @State private var characters: Set<UUID>
    @State private var categories: Set<UUID>
    @State private var compact = false
    @State private var scene = false
    @State private var wallpaper = false
    @State private var progress = 0
    @State private var total = 0
    @State private var writing = false
    @State private var failed = 0
    @State private var summary: String?
    @State private var newName = ""

    private let mounting: Bool

    init(characterID: UUID? = nil, categoryID: UUID? = nil, mounting: Bool = false) {
        self.mounting = mounting
        _characters = State(initialValue: Set([characterID].compactMap { $0 }))
        _categories = State(initialValue: Set([categoryID].compactMap { $0 }))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    sources
                    if total > 0 && !writing {
                        ProgressView("正在处理 \(progress) / \(total)", value: Double(progress), total: Double(total))
                            .padding(.horizontal, 16)
                    }
                    if failed > 0 { Text("\(failed) 张未能读取").foregroundColor(TavoPalette.lamplight).padding(.horizontal) }
                    if !items.isEmpty { previews }
                    VelvetCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Picker("画质", selection: $compact) {
                                Text("保留原图").tag(false)
                                Text("4K 省空间").tag(true)
                            }.pickerStyle(.segmented)
                            if items.contains(where: { $0.info.hasEmbeddedCard }) {
                                Label("含角色卡的 PNG 始终保留原图。请先选择要挂载的角色。", systemImage: "lock.fill")
                                    .font(.caption).foregroundColor(TavoPalette.lamplight)
                            }
                            Text(compact ? "转为最长边 4096 像素的高质量 JPEG，动图只留首帧，透明效果会丢失。" : "保留原文件、透明通道和动图。预览使用缩略图。")
                                .font(.caption).foregroundColor(TavoPalette.textSecondary)
                            Toggle("可作剧情图", isOn: $scene)
                                .onChange(of: scene) { value in for i in items.indices { items[i].scene = value } }
                            Toggle("加入壁纸轮播", isOn: $wallpaper)
                                .onChange(of: wallpaper) { value in for i in items.indices { items[i].wallpaper = value } }
                            Text("开关应用到全部，可在每张预览下单独更改。不会自动发送给模型。")
                                .font(.caption).foregroundColor(TavoPalette.textSecondary)
                        }
                    }.padding(.horizontal, 16)
                    Text("绑定角色 · 可留空").font(.headline).padding(.horizontal)
                    GalleryStrip {
                        GalleryChip(title: "未绑定", active: characters.isEmpty) { characters.removeAll() }
                        ForEach(store.workspace.characters) { card in
                            GalleryChip(title: card.displayName, active: characters.contains(card.id), card: card) {
                                if !characters.insert(card.id).inserted { characters.remove(card.id) }
                            }
                        }
                    }
                    Text("分类 · 可多选").font(.headline).padding(.horizontal)
                    GalleryStrip {
                        ForEach(store.workspace.gallery.categories) { category in
                            GalleryChip(title: category.name, active: categories.contains(category.id)) {
                                if !categories.insert(category.id).inserted { categories.remove(category.id) }
                            }
                        }
                        TextField("新分类", text: $newName).frame(width: 100)
                        Button("新建") {
                            if let id = store.saveCategory(newName) { categories.insert(id); newName = "" }
                        }
                    }
                }.padding(.vertical)
            }
            .disabled(total > 0)
            .background(TavoPalette.ambientCanvasGradient.ignoresSafeArea())
            .navigationTitle("添加美图").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(total > 0) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("导入 \(items.count) 张") {
                        total = items.count
                        writing = true
                        Task { await save() }
                    }.disabled(total > 0 || items.isEmpty || (characters.isEmpty && items.contains { $0.mount }))
                }
            }
            .sheet(isPresented: $files) {
                TavernFilePicker(contentTypes: [.image]) { urls in
                    files = false
                    total = urls.count
                    Task {
                        for url in urls { await append(url); progress += 1 }
                        total = 0
                        progress = 0
                    }
                }
            }
            .alert("导入完成", isPresented: Binding(get: { summary != nil }, set: { _ in }), presenting: summary) { _ in
                Button("完成") { summary = nil; dismiss() }
            } message: { Text($0) }
            .onDisappear { if !files && selections.isEmpty { for item in items { discard(item) } } }
        }
        .overlay {
            if writing {
                ZStack {
                    Color.black.opacity(0.45).ignoresSafeArea()
                    ProgressView("正在导入 \(progress) / \(items.count)", value: Double(progress), total: Double(max(1, items.count)))
                        .padding(20).frame(maxWidth: 256).liquidGlass(in: RoundedRectangle(cornerRadius: 20))
                }
            }
        }
        .interactiveDismissDisabled(total > 0)
        .preferredColorScheme(.dark).tint(TavoPalette.champagne)
    }

    private var sources: some View {
        HStack {
            PhotosPicker(selection: $selections, matching: .images, preferredItemEncoding: .current) {
                Label("相册", systemImage: "photo.on.rectangle")
            }
            Spacer()
            Button { files = true } label: { Label("文件", systemImage: "folder") }
            Spacer()
            Button {
                total = 1
                Task {
                    defer { total = 0 }
                    let board = UIPasteboard.general
                    do {
                        if let type = board.types.first(where: { UTType($0)?.conforms(to: .image) == true }),
                           let bytes = board.data(forPasteboardType: type) {
                            await append(try await GalleryMediaService.shared.stage(bytes))
                        } else if let image = board.image {
                            await append(try await GalleryMediaService.shared.stage(image))
                        } else { failed += 1 }
                    } catch { failed += 1 }
                }
            } label: { Label("剪贴板", systemImage: "doc.on.clipboard") }
        }
        .font(.subheadline.weight(.semibold))
        .padding(16).liquidGlass(in: Capsule()).padding(.horizontal)
        .onChange(of: selections) { picked in
            guard !picked.isEmpty else { return }
            total = picked.count
            Task {
                for item in picked {
                    do {
                        if let data = try await item.loadTransferable(type: Data.self) {
                            await append(try await GalleryMediaService.shared.stage(data))
                        } else { failed += 1 }
                    } catch { failed += 1 }
                    progress += 1
                }
                selections = []
                total = 0
                progress = 0
            }
        }
    }

    private var previews: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 12) {
                ForEach($items) { $item in
                    VStack {
                        GalleryImage(url: item.url, pixels: 480)
                            .frame(width: 116, height: 140)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .overlay(alignment: .topTrailing) {
                                Button {
                                    discard(item)
                                    let id = item.id
                                    items.removeAll { $0.id == id }
                                } label: {
                                    Image(systemName: "xmark.circle.fill").font(.title3).foregroundColor(.white)
                                        .background(Color.black.opacity(0.6), in: Circle()).padding(6)
                                }
                            }
                        let edge = max(item.info.width, item.info.height)
                        Text((edge >= 3200 ? "4K  " : edge >= 1920 ? "2K  " : "") + "\(item.info.width)×\(item.info.height)")
                            .font(.caption2).foregroundColor(TavoPalette.plumMuted)
                        if item.info.hasEmbeddedCard {
                            Text("含角色卡 · \(item.info.embeddedCardName ?? "PNG")").font(.caption2.bold()).lineLimit(1)
                            Toggle("同时挂载为版本卡", isOn: $item.mount).font(.caption2)
                            if item.mount {
                                TextField("版本名称", text: $item.label).font(.caption)
                                Toggle("立即生效", isOn: $item.activate).font(.caption2)
                            }
                        }
                        HStack {
                            Button { item.scene.toggle() } label: { Label("剧", systemImage: item.scene ? "checkmark.square.fill" : "square") }
                            Button { item.wallpaper.toggle() } label: { Label("壁", systemImage: item.wallpaper ? "checkmark.square.fill" : "square") }
                        }.font(.caption.bold())
                    }.frame(width: item.info.hasEmbeddedCard ? 156 : 116)
                }
            }.padding(.horizontal)
        }
    }

    @MainActor private func append(_ url: URL) async {
        guard let info = await GalleryMediaService.shared.metadata(at: url) else {
            failed += 1
            discardURL(url)
            return
        }
        // Automatically check "mount as version card" when a PNG carries character metadata,
        // and preselect a matching character if none was chosen yet (never auto-activating global version).
        let shouldMount = info.hasEmbeddedCard
        if shouldMount && characters.isEmpty, let cardName = info.embeddedCardName?.trimmingCharacters(in: .whitespacesAndNewlines), !cardName.isEmpty {
            let exact = store.workspace.characters.first {
                $0.name.caseInsensitiveCompare(cardName) == .orderedSame || $0.displayName.caseInsensitiveCompare(cardName) == .orderedSame
            }
            let prefix = exact ?? store.workspace.characters.first {
                cardName.lowercased().hasPrefix($0.name.lowercased()) || $0.name.lowercased().hasPrefix(cardName.lowercased())
            }
            if let match = prefix {
                characters.insert(match.id)
            }
        }
        items.append(PendingPhoto(url: url, scene: scene, wallpaper: wallpaper, info: info, mount: shouldMount))
    }

    private func discard(_ photo: PendingPhoto) {
        discardURL(photo.url)
    }

    private func discardURL(_ url: URL) {
        // The document picker uses asCopy. Only remove our own staging files.
        if url.deletingLastPathComponent().standardizedFileURL == FileManager.default.temporaryDirectory.standardizedFileURL,
           UUID(uuidString: url.lastPathComponent) != nil {
            try? FileManager.default.removeItem(at: url)
        }
    }

    @MainActor private func save() async {
        await store.fillGalleryMetadata()
        var hashes = Set(store.workspace.gallery.items.compactMap(\.contentHash))
        var mounted = 0
        var added = 0
        var duplicates = 0
        for item in items {
            defer { progress += 1 }
            do {
                let photoID: UUID
                if var photo = try await GalleryMediaService.shared.save(item.url, compact: compact, excluding: hashes, storage: store.storage) {
                    photo.boundCharacterIds = store.workspace.characters.map(\.id).filter { characters.contains($0) }
                    photo.categoryIds = store.workspace.gallery.categories.map(\.id).filter { categories.contains($0) }
                    photo.useAsSceneArt = item.scene
                    photo.useAsWallpaper = item.wallpaper
                    guard store.insertGalleryPhoto(photo) else { duplicates += 1; continue }
                    added += 1
                    photoID = photo.id
                    if let hash = photo.contentHash { hashes.insert(hash) }
                } else {
                    duplicates += 1
                    guard item.mount, let existing = store.workspace.gallery.items.first(where: { $0.contentHash == item.info.hash }) else { continue }
                    photoID = existing.id
                }
                if item.mount {
                    for id in characters {
                        try await store.mountVersion(photoId: photoID, characterId: id, label: item.label, activate: item.activate)
                        mounted += 1
                    }
                }
            } catch { failed += 1 }
        }
        await store.flushPendingChanges()
        store.refreshStorageStats()
        total = 0
        writing = false
        summary = "已添加 \(added) 张，挂载 \(mounted) 个版本，跳过重复 \(duplicates) 张，失败 \(failed) 张。" + (store.saveFailed ? "工作区保存失败，请检查剩余空间。" : "")
    }
}
