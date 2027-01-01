import SwiftUI

private enum GalleryFilter: String, CaseIterable {
    case all = "全部", versions = "版本卡", unbound = "未绑定", bound = "已绑定", favorites = "收藏", scenes = "剧情图", wallpapers = "壁纸", hd = "2K·4K"

    func matches(_ photo: GalleryPhoto) -> Bool {
        switch self {
        case .all: return true
        case .versions: return photo.hasEmbeddedCard
        case .unbound: return photo.boundCharacterIds.isEmpty
        case .bound: return !photo.boundCharacterIds.isEmpty
        case .favorites: return photo.isFavorite
        case .scenes: return photo.useAsSceneArt
        case .wallpapers: return photo.useAsWallpaper
        case .hd: return max(photo.pixelWidth ?? 0, photo.pixelHeight ?? 0) >= 1920
        }
    }
}

struct BeautyGalleryView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: TavernStore
    @State private var bindingMode: Bool
    @State private var character: UUID?
    @State private var category: UUID?
    @State private var filter: GalleryFilter = .all
    @State private var search = ""
    @State private var selecting = false
    @State private var selected: Set<UUID> = []
    @State private var editing: GallerySelection?
    @State private var viewing: GallerySelection?
    @State private var importing = false
    @State private var deleting = false
    @State private var managing = false

    init(characterID: UUID? = nil, bindings: Bool = false) {
        _character = State(initialValue: characterID)
        _bindingMode = State(initialValue: bindings)
    }

    private var gallery: BeautyGallery { store.workspace.gallery }

    private var results: [GalleryPhoto] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let names = Set(store.workspace.characters.filter { $0.displayName.localizedCaseInsensitiveContains(term) }.map(\.id))
        let tags = Set(gallery.categories.filter { $0.name.localizedCaseInsensitiveContains(term) }.map(\.id))
        return gallery.items.filter { photo in
            if let character, !photo.boundCharacterIds.contains(character) { return false }
            if let category, !photo.categoryIds.contains(category) { return false }
            guard filter.matches(photo) else { return false }
            return term.isEmpty || !names.isDisjoint(with: photo.boundCharacterIds) || !tags.isDisjoint(with: photo.categoryIds)
                || ([photo.title, photo.note, photo.fileName, photo.embeddedCardName ?? ""] + photo.formerCharacterNames).contains { $0.localizedCaseInsensitiveContains(term) }
        }
    }

    var body: some View {
        let photos = results
        NavigationStack {
            VStack(spacing: 0) {
                Picker("美图库", selection: $bindingMode) {
                    Text("分类浏览").tag(false)
                    Text("角色绑定").tag(true)
                }
                .pickerStyle(.segmented).padding(.horizontal, 16).padding(.vertical, 8)
                .onChange(of: bindingMode) { _ in
                    resetFilters()
                    selecting = false
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        filters
                        HStack {
                            Text(gallery.summary).font(.caption).foregroundColor(TavoPalette.textSecondary)
                            Spacer()
                            if selecting {
                                Button("全选 \(photos.count) 张") { selected = Set(photos.map(\.id)) }
                            } else if photos.count != gallery.items.count {
                                Button("清除筛选", action: resetFilters)
                            }
                        }.font(.caption).padding(.horizontal, 18).frame(minHeight: 32)
                        if photos.isEmpty {
                            EmptyStateCard(icon: "photo.on.rectangle.angled", title: gallery.items.isEmpty ? "添加第一张美照" : "没有匹配的美照",
                                           subtitle: "美图独立保存，删除角色卡后照片依然保留。",
                                           actionTitle: gallery.items.isEmpty ? "添加美图" : "显示全部") {
                                if gallery.items.isEmpty { importing = true } else { resetFilters() }
                            }.padding(16)
                        } else {
                            photoGrid(photos)
                        }
                    }
                    .padding(.bottom, 22)
                }
                .scrollDismissesKeyboard(.interactively)
                if selecting { selectionBar }
            }
            .background(TavoPalette.ambientCanvasGradient.ignoresSafeArea())
            .navigationTitle(bindingMode ? "美图绑定管理" : "美图库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("关闭") { dismiss() } }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Menu {
                        Button("重扫所有 PNG 含卡信息") {
                            Task { _ = await store.rescanAllGalleryPNGs() }
                        }
                        Button("补录角色卡原图 PNG") {
                            Task { _ = await store.registerCharacterCardPNGsToGallery() }
                        }
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                    .accessibilityLabel("重扫含卡 PNG")
                    Button(selecting ? "完成" : "多选") { selecting.toggle(); selected.removeAll() }
                    Button { importing = true } label: { Label("添加美图", systemImage: "plus.circle.fill") }
                }
            }
            .sheet(isPresented: $importing) { GalleryImportView(characterID: character, categoryID: category) }
            .sheet(isPresented: $managing) { GalleryCategoriesView() }
            .onChange(of: gallery.categories) { values in
                if !values.contains(where: { $0.id == category }) { category = nil }
            }
            .sheet(item: $editing) { GalleryEditor(photos: $0.photos) }
            .fullScreenCover(item: $viewing) { FullscreenImageGalleryView(selection: $0) }
            .alert("从美图库删除 \(selected.count) 张照片？", isPresented: $deleting) {
                Button("取消", role: .cancel) {}
                Button("删除", role: .destructive) {
                    store.deletePhotos(selected)
                    selected.removeAll()
                    selecting = false
                }
            } message: { Text("头像、背景和历史消息仍会保留所用图片。") }
        }
        .preferredColorScheme(.dark).tint(TavoPalette.champagne)
    }

    private func resetFilters() {
        filter = .all
        character = nil
        category = nil
        search = ""
        selected.removeAll()
    }

    @ViewBuilder private var filters: some View {
        if bindingMode {
            HStack {
                Image(systemName: "magnifyingglass")
                TextField("搜索角色、原角色、分类或备注", text: $search)
                if !search.isEmpty { Button { search = "" } label: { Image(systemName: "xmark.circle.fill") } }
            }.font(.subheadline).padding(10).liquidGlass(in: Capsule()).padding(.horizontal, 16)
        }
        let options: [GalleryFilter] = bindingMode ? [.all, .unbound, .versions, .bound] : [.all, .versions, .unbound, .favorites, .scenes, .wallpapers, .hd]
        let filterCounts: [GalleryFilter: Int] = bindingMode ? options.reduce(into: [:]) { counts, option in
            counts[option] = 0
        } : [:]
        let resolvedCounts: [GalleryFilter: Int] = bindingMode ? gallery.items.reduce(into: filterCounts) { counts, item in
            for option in options where option.matches(item) { counts[option, default: 0] += 1 }
        } : [:]
        GalleryStrip {
            ForEach(options, id: \.self) { option in
                let title = bindingMode ? "\(option.rawValue) (\(resolvedCounts[option, default: 0]))" : option.rawValue
                GalleryChip(title: title, active: filter == option) { filter = option }
            }
        }
        GalleryStrip {
            GalleryChip(title: "所有角色", active: character == nil, icon: "person.2") { character = nil }
            ForEach(store.workspace.characters) { card in
                GalleryChip(title: card.displayName, active: character == card.id, card: card) {
                    character = character == card.id ? nil : card.id
                }
            }
        }
        GalleryStrip {
            GalleryChip(title: "分类", icon: "folder.badge.plus") { managing = true }
            GalleryChip(title: "不限", active: category == nil) { category = nil }
            ForEach(gallery.categories.sorted { $0.sortOrder < $1.sortOrder }) { item in
                GalleryChip(title: item.name, active: category == item.id) { category = category == item.id ? nil : item.id }
            }
        }
    }

    private func photoGrid(_ photos: [GalleryPhoto]) -> some View {
        var columns: [[GalleryPhoto]] = [[], []]
        var heights: [CGFloat] = [0, 0]
        for photo in photos {
            let i = heights[0] <= heights[1] ? 0 : 1
            columns[i].append(photo)
            heights[i] += 1 / photo.aspect + (bindingMode ? 0.18 : 0)
        }
        return HStack(alignment: .top, spacing: 12) {
            ForEach(0..<2, id: \.self) { column in
                LazyVStack(spacing: 14) {
                    ForEach(columns[column]) { photo in
                        tile(photo, in: photos)
                    }
                }.frame(maxWidth: .infinity)
            }
        }.padding(.horizontal, 15)
    }

    private func tile(_ photo: GalleryPhoto, in photos: [GalleryPhoto]) -> some View {
        Button {
            if selecting {
                if !selected.insert(photo.id).inserted { selected.remove(photo.id) }
            } else if bindingMode {
                editing = GallerySelection(photos: [photo])
            } else {
                viewing = GallerySelection(photos: photos, index: photos.firstIndex(where: { $0.id == photo.id }) ?? 0, characterID: character)
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                PhotoTile(photo: photo)
                    .overlay(alignment: .topTrailing) {
                        if selecting {
                            Image(systemName: selected.contains(photo.id) ? "checkmark.circle.fill" : "circle")
                                .font(.title2).foregroundColor(selected.contains(photo.id) ? TavoPalette.champagne : .white)
                                .background(.black.opacity(0.5), in: Circle()).padding(8)
                        }
                    }
                if bindingMode { GalleryBindings(photo: photo) }
                else if !photo.title.isEmpty { Text(photo.title).font(.caption).lineLimit(1).padding(.leading, 4) }
            }
        }.buttonStyle(ScalePressButtonStyle())
        .contextMenu {
            Button("绑定与编辑") { editing = GallerySelection(photos: [photo]) }
            Button("全屏查看") { viewing = GallerySelection(photos: [photo]) }
        }
    }

    private var selectionBar: some View {
        HStack {
            Text("已选 \(selected.count)").monospacedDigit()
            Spacer()
            Button("绑定与批量整理") { editing = GallerySelection(photos: gallery.items.filter { selected.contains($0.id) }) }
            Spacer()
            Button(role: .destructive) { deleting = true } label: { Label("删除", systemImage: "trash") }
        }
        .font(.subheadline.weight(.medium)).disabled(selected.isEmpty)
        .padding(16).liquidGlass(in: Capsule()).padding(.horizontal, 12).padding(.vertical, 6)
    }
}

private struct GalleryBindings: View {
    @EnvironmentObject private var store: TavernStore
    let photo: GalleryPhoto

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if photo.boundCharacterIds.isEmpty {
                Label("未绑定", systemImage: "person.badge.plus").foregroundColor(TavoPalette.lamplight)
            }
            ForEach(photo.boundCharacterIds, id: \.self) { id in
                if let card = store.character(for: id) {
                    HStack(spacing: 6) {
                        AvatarView(fileName: card.resolvedCard().displayPortrait, fallbackTitle: card.displayName, size: 22)
                        if let slot = card.versionID(for: photo) {
                            Text("\(card.displayName) · \(card.label(for: slot))").lineLimit(2)
                            if slot == card.activeSlotID {
                                Circle().fill(TavoPalette.champagne).frame(width: 6, height: 6).accessibilityLabel("生效中")
                            }
                        } else { Text(card.displayName) }
                    }
                }
            }
            if !photo.formerCharacterNames.isEmpty {
                Text("原：\(photo.formerCharacterNames.joined(separator: "、"))").foregroundColor(TavoPalette.textSecondary)
            }
        }.font(.caption.weight(.medium)).padding(.horizontal, 4)
    }
}

private struct GalleryCategoriesView: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""
    @State private var renaming: GalleryCategory?
    @State private var name = ""

    var body: some View {
        NavigationStack {
            List {
                HStack {
                    TextField("新分类名称", text: $newName)
                    Button("新建") { if store.saveCategory(newName) != nil { newName = "" } }
                }
                Section("删除分类会保留原图") {
                    ForEach(store.workspace.gallery.categories) { item in
                        HStack {
                            Text(item.name)
                            Spacer()
                            Button("重命名") { name = item.name; renaming = item }
                            Button(role: .destructive) {
                                store.workspace.gallery.removeCategory(item.id)
                                store.scheduleSave()
                            } label: { Image(systemName: "trash") }
                        }.buttonStyle(.borderless)
                    }
                }
            }
            .navigationTitle("管理分类")
            .toolbar { Button("完成") { dismiss() } }
            .alert("重命名分类", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { item in
                TextField("分类名称", text: $name)
                Button("保存") { store.saveCategory(name, replacing: item.id) }
                Button("取消", role: .cancel) {}
            }
        }
    }
}
