import Photos
import SwiftUI

struct FullscreenImageGalleryView: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    @State private var files: [String]
    @State private var index: Int
    @State private var bars = true
    @State private var editing: GallerySelection?
    @State private var share: IdentifiableExportURL?
    @State private var removing = false
    @State private var notice: String?
    private let galleryMode: Bool

    init(fileNames: [String], initialIndex: Int = 0, galleryMode: Bool = false) {
        _files = State(initialValue: fileNames)
        _index = State(initialValue: max(0, min(fileNames.count - 1, initialIndex)))
        self.galleryMode = galleryMode
    }

    init(selection: GallerySelection) {
        self.init(fileNames: selection.photos.map(\.fileName), initialIndex: selection.index, galleryMode: true)
    }

    private var photo: GalleryPhoto? {
        guard galleryMode, files.indices.contains(index) else { return nil }
        return store.workspace.gallery.items.first { $0.fileName == files[index] }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            TabView(selection: $index) {
                ForEach(Array(files.enumerated()), id: \.offset) { i, name in
                    ZoomableImagePage(fileName: name, active: index == i, nearby: abs(index - i) <= 1,
                                      toggle: { bars.toggle() }, close: { dismiss() })
                        .id(name).tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never)).ignoresSafeArea()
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
        } message: { Text("头像、主题和消息引用的图片会保留。") }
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
                        var updated = card
                        updated.avatarFileName = photo.fileName
                        store.upsertCharacter(updated)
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
            item("绑定角色", "person.2", !photo.boundCharacterIds.isEmpty) { editing = GallerySelection(photos: [photo]) }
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

private struct ZoomableImagePage: View {
    @EnvironmentObject private var store: TavernStore
    let fileName: String
    let active: Bool
    let nearby: Bool
    let toggle: () -> Void
    let close: () -> Void
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var preview: UIImage?
    @State private var full: UIImage?
    @State private var zoomed = false
    @State private var failed = false

    var body: some View {
        Group {
            if let image = full ?? preview, nearby {
                ZoomSurface(image: image, zoomed: $zoomed, toggle: toggle, close: close)
                    .id(active)
            } else if failed {
                Text("无法读取原图")
            } else { ProgressView().tint(.white) }
        }
        .task(id: nearby) {
            guard nearby else { preview = nil; return }
            if let portrait = DemoPortrait(rawValue: fileName) {
                preview = UIImage(named: portrait.asset)
            } else if let url = store.storage.mediaURL(for: fileName) {
                let result = await GalleryImageLoader.shared.image(at: url, pixels: 2048)
                if !Task.isCancelled { preview = result; failed = result == nil }
            } else { failed = true }
        }
        .task(id: active && !zoomed && phase == .active && !reduceMotion) {
            guard active, !zoomed, phase == .active, !reduceMotion,
                  ["gif", "webp"].contains((fileName as NSString).pathExtension.lowercased()),
                  let url = store.storage.mediaURL(for: fileName), let animation = await GalleryMediaService.shared.animation(at: url) else { return }
            while !Task.isCancelled, let (image, delay) = await animation.next() {
                guard !Task.isCancelled else { return }
                preview = image
                do { try await Task.sleep(nanoseconds: delay) } catch { return }
            }
        }
        .task(id: zoomed && active) {
            guard active, zoomed, let url = store.storage.mediaURL(for: fileName) else { full = nil; return }
            let result = await GalleryImageLoader.shared.image(at: url, pixels: 5120)
            if !Task.isCancelled { full = result }
        }
        .onChange(of: active) { if !$0 { zoomed = false; full = nil } }
        .onDisappear { zoomed = false; full = nil; preview = nil }
    }
}

// UIKit owns each page's pinch scale and content offset. At 1x, horizontal drags
// belong to the pager, and a downward swipe dismisses the viewer.
private struct ZoomSurface: UIViewRepresentable {
    let image: UIImage
    @Binding var zoomed: Bool
    let toggle: () -> Void
    let close: () -> Void

    func makeUIView(context: Context) -> PhotoScrollView {
        let scroll = PhotoScrollView()
        scroll.changed = { zoomed = $0 }
        scroll.toggle = toggle
        scroll.close = close
        return scroll
    }

    func updateUIView(_ view: PhotoScrollView, context: Context) {
        view.display(image)
    }
}

private final class PhotoScrollView: UIScrollView, UIScrollViewDelegate {
    let picture = UIImageView()
    var toggle: (() -> Void)?
    var close: (() -> Void)?
    var changed: ((Bool) -> Void)?
    private var viewport = CGSize.zero
    private lazy var pull = UIPanGestureRecognizer(target: self, action: #selector(pullDown(_:)))

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        maximumZoomScale = 6
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        picture.contentMode = .scaleAspectFit
        addSubview(picture)
        let single = UITapGestureRecognizer(target: self, action: #selector(singleTap))
        let double = UITapGestureRecognizer(target: self, action: #selector(doubleTap(_:)))
        double.numberOfTapsRequired = 2
        single.require(toFail: double)
        addGestureRecognizer(single)
        addGestureRecognizer(double)
        pull.maximumNumberOfTouches = 1
        addGestureRecognizer(pull)
    }

    required init?(coder: NSCoder) { return nil }

    func display(_ image: UIImage) {
        guard picture.image !== image else { return }
        picture.image = image
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let image = picture.image, bounds.width > 0, bounds.height > 0 else { return }
        if viewport != bounds.size || picture.bounds.isEmpty {
            viewport = bounds.size
            zoomScale = 1
            let factor = min(bounds.width / image.size.width, bounds.height / image.size.height)
            picture.frame = CGRect(origin: .zero, size: CGSize(width: image.size.width * factor, height: image.size.height * factor))
            contentSize = picture.bounds.size
        }
        centerPhoto()
    }

    private func centerPhoto() {
        picture.center = CGPoint(x: max(contentSize.width, bounds.width) / 2, y: max(contentSize.height, bounds.height) / 2)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }
    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerPhoto()
        changed?(zoomScale > 1.05)
    }

    @objc private func singleTap() { toggle?() }
    @objc private func doubleTap(_ tap: UITapGestureRecognizer) {
        if zoomScale > 1.01 { setZoomScale(1, animated: true); return }
        let point = tap.location(in: picture)
        let size = CGSize(width: bounds.width / 2.5, height: bounds.height / 2.5)
        zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2,
                        width: size.width, height: size.height), animated: true)
    }
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === pull {
            let velocity = pull.velocity(in: self)
            return zoomScale <= 1.01 && pull.numberOfTouches == 1 && velocity.y > abs(velocity.x) * 1.3
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    @objc private func pullDown(_ recognizer: UIPanGestureRecognizer) {
        let dy = max(0, recognizer.translation(in: self).y)
        if recognizer.state == .changed {
            picture.transform = CGAffineTransform(translationX: 0, y: dy)
        } else if recognizer.state == .ended && (dy > bounds.height * 0.14 || recognizer.velocity(in: self).y > 750) {
            close?()
        } else if recognizer.state != .began {
            UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.2) { self.picture.transform = .identity }
        }
    }
}
