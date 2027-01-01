import Photos
import SwiftUI

struct FullscreenImageGalleryView: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var files: [String]
    @State private var index: Int
    @State private var bars = true
    @State private var editing: GallerySelection?
    @State private var share: IdentifiableExportURL?
    @State private var removing = false
    @State private var notice: String?
    private let galleryMode: Bool
    private var characterID: UUID?
    @State private var comparing: CharacterCard?

    init(fileNames: [String], initialIndex: Int = 0, galleryMode: Bool = false) {
        _files = State(initialValue: fileNames)
        _index = State(initialValue: max(0, min(fileNames.count - 1, initialIndex)))
        self.galleryMode = galleryMode
    }

    init(selection: GallerySelection) {
        self.init(fileNames: selection.photos.map(\.fileName), initialIndex: selection.index, galleryMode: true)
        characterID = selection.characterID
    }

    private var photo: GalleryPhoto? {
        guard galleryMode, files.indices.contains(index) else { return nil }
        return store.workspace.gallery.items.first { $0.fileName == files[index] }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            PhotoPager(files: files, index: $index, storage: store.storage,
                       animating: phase == .active && !reduceMotion,
                       toggle: { bars.toggle() }, close: { dismiss() })
                .ignoresSafeArea()
            if bars {
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        Text("\(index + 1) / \(files.count)").font(.caption.bold()).monospacedDigit()
                        if let photo, !photo.details.isEmpty {
                            Text(photo.details).font(.caption2).minimumScaleFactor(0.7).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        if let photo { options(photo) }
                        Button { dismiss() } label: { Image(systemName: "xmark").frame(width: 32, height: 42) }
                            .accessibilityLabel("关闭")
                    }
                    .padding(.horizontal, 14).liquidGlass(in: Capsule(), tint: .black, tintOpacity: 0.48)
                    Spacer()
                    if let photo {
                        if !photo.title.isEmpty { Text(photo.title).font(.headline).shadow(radius: 3) }
                        if !photo.note.isEmpty { Text(photo.note).lineLimit(2).font(.caption).shadow(radius: 3) }
                        actions(photo)
                    }
                }.padding(.horizontal, 14).padding(.vertical, 8)
            }
        }
        .foregroundColor(.white).preferredColorScheme(.dark).statusBarHidden(!bars)
        .sheet(item: $editing) { GalleryEditor(photos: $0.photos) }
        .sheet(item: $comparing) { root in
            if let photo, let slot = root.versionID(for: photo) { VersionComparison(root: root, slot: slot) }
        }
        .sheet(item: $share) { ShareFileSheet(url: $0.url) }
        .alert("删除这张美照？", isPresented: $removing) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                guard let photo else { return }
                store.deletePhotos([photo.id])
                if files.count <= 1 { dismiss() }
                else {
                    files.remove(at: index)
                    index = min(index, files.count - 1)
                }
            }
        } message: { Text("版本卡、头像、主题和消息引用的原文件会保留。") }
        .alert("美图库", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("知道了", role: .cancel) {}
        } message: { Text(notice ?? "") }
    }

    private func options(_ photo: GalleryPhoto) -> some View {
        Menu {
            Menu("设为头像") {
                ForEach(store.workspace.characters) { card in
                    Button(card.displayName) {
                        guard store.storage.mediaURL(for: photo.fileName) != nil else { notice = "找不到原图。"; return }
                        store.setGalleryAvatar(photo, for: card.id)
                        notice = "已设为「\(card.displayName)」的头像"
                    }
                }
            }
            Button("保存到相册") {
                guard let url = store.storage.mediaURL(for: photo.fileName) else { notice = "找不到原图。"; return }
                Task {
                    do {
                        try await PHPhotoLibrary.shared().performChanges {
                            PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: url, options: nil)
                        }
                        notice = "已保存原图到相册"
                    } catch { notice = "保存失败，请检查相册权限和文件格式。" }
                }
            }
            Button("分享原图") {
                if let url = store.storage.mediaURL(for: photo.fileName) { share = IdentifiableExportURL(url: url) }
                else { notice = "找不到原图。" }
            }
            if photo.hasEmbeddedCard {
                Menu("以此图新建版本卡") {
                    ForEach(store.workspace.characters) { root in
                        Button(root.displayName) {
                            Task {
                                do {
                                    try await store.mountVersion(photoId: photo.id, characterId: root.id)
                                    notice = "已挂载到「\(root.displayName)」，全局版本保持不变。"
                                } catch { notice = error.localizedDescription }
                            }
                        }
                    }
                }
            }
            Button("编辑标题、备注和分类") { editing = GallerySelection(photos: [photo]) }
            Button("删除", role: .destructive) { removing = true }
        } label: { Image(systemName: "ellipsis").frame(width: 32, height: 42) }
        .accessibilityLabel("图片操作")
    }

    private func actions(_ photo: GalleryPhoto) -> some View {
        HStack(spacing: 0) {
            item("剧情图", photo.useAsSceneArt ? "checkmark.square.fill" : "square", photo.useAsSceneArt) {
                store.editPhotos([photo.id]) { $0.useAsSceneArt.toggle() }
            }
            item("壁纸", photo.useAsWallpaper ? "checkmark.square.fill" : "square", photo.useAsWallpaper) {
                store.editPhotos([photo.id]) { $0.useAsWallpaper.toggle() }
            }
            item("收藏", photo.isFavorite ? "heart.fill" : "heart", photo.isFavorite) {
                store.editPhotos([photo.id]) { $0.isFavorite.toggle() }
            }
            let owners = photo.boundCharacterIds.compactMap { store.character(for: $0) }.filter { $0.versionID(for: photo) != nil }
            if let root = owners.first(where: { $0.id == characterID }) ?? owners.first {
                if root.versionID(for: photo) == root.activeSlotID {
                    VersionBadge(active: true).frame(maxWidth: .infinity)
                } else {
                    item("设此版生效", "checkmark.seal", true) { comparing = root }
                }
            } else {
                item("绑定角色", "person.2", !photo.boundCharacterIds.isEmpty) { editing = GallerySelection(photos: [photo]) }
            }
        }.padding(8).liquidGlass(in: Capsule(), tint: .black, tintOpacity: 0.5)
    }

    private func item(_ title: String, _ icon: String, _ selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.body)
                Text(title).font(.caption.weight(.medium))
            }.frame(maxWidth: .infinity, minHeight: 44).foregroundColor(selected ? TavoPalette.champagne : .white)
        }
    }
}
