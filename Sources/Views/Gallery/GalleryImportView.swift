import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

private struct PendingPhoto: Identifiable {
    let id = UUID()
    let url: URL
    var scene: Bool
    var wallpaper: Bool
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

    init(characterID: UUID? = nil, categoryID: UUID? = nil) {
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
                    }.disabled(total > 0 || items.isEmpty)
                }
            }
            .sheet(isPresented: $files) {
                TavernFilePicker(contentTypes: [.image]) { urls in
                    files = false
                    for url in urls { append(url) }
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
                            append(try await GalleryMediaService.shared.stage(bytes))
                        } else if let image = board.image {
                            append(try await GalleryMediaService.shared.stage(image))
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
                            append(try await GalleryMediaService.shared.stage(data))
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
                        HStack {
                            Button { item.scene.toggle() } label: { Label("剧", systemImage: item.scene ? "checkmark.square.fill" : "square") }
                            Button { item.wallpaper.toggle() } label: { Label("壁", systemImage: item.wallpaper ? "checkmark.square.fill" : "square") }
                        }.font(.caption.bold())
                    }
                }
            }.padding(.horizontal)
        }
    }

    private func append(_ url: URL) {
        items.append(PendingPhoto(url: url, scene: scene, wallpaper: wallpaper))
    }

    private func discard(_ photo: PendingPhoto) {
        // The document picker uses asCopy. Only remove our own staging files.
        if photo.url.deletingLastPathComponent().standardizedFileURL == FileManager.default.temporaryDirectory.standardizedFileURL,
           UUID(uuidString: photo.url.lastPathComponent) != nil {
            try? FileManager.default.removeItem(at: photo.url)
        }
    }

    @MainActor private func save() async {
        await store.fillGalleryMetadata()
        var hashes = Set(store.workspace.gallery.items.compactMap(\.contentHash))
        var added = 0
        var duplicates = 0
        for item in items {
            defer { progress += 1 }
            do {
                guard var photo = try await GalleryMediaService.shared.save(item.url, compact: compact, excluding: hashes, storage: store.storage) else {
                    duplicates += 1
                    continue
                }
                photo.boundCharacterIds = store.workspace.characters.map(\.id).filter { characters.contains($0) }
                photo.categoryIds = store.workspace.gallery.categories.map(\.id).filter { categories.contains($0) }
                photo.useAsSceneArt = item.scene
                photo.useAsWallpaper = item.wallpaper
                if store.insertGalleryPhoto(photo) {
                    added += 1
                    if let hash = photo.contentHash { hashes.insert(hash) }
                } else { duplicates += 1 }
            } catch { failed += 1 }
        }
        await store.flushPendingChanges()
        store.refreshStorageStats()
        total = 0
        writing = false
        summary = "已添加 \(added) 张，跳过重复 \(duplicates) 张，失败 \(failed) 张。" + (store.saveFailed ? "工作区保存失败，请检查剩余空间。" : "")
    }
}
