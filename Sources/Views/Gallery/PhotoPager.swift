import SwiftUI
import UIKit

struct PhotoPager: UIViewRepresentable {
    let files: [String]
    @Binding var index: Int
    let storage: StorageService
    let animating: Bool
    let toggle: () -> Void
    let close: () -> Void

    func makeUIView(context: Context) -> PhotoPagingView { PhotoPagingView(storage: storage) }

    func updateUIView(_ pager: PhotoPagingView, context: Context) {
        pager.onSelection = { index = $0 }
        pager.toggle = toggle
        pager.close = close
        pager.configure(files: files, index: index, animating: animating)
    }

    static func dismantleUIView(_ view: PhotoPagingView, coordinator: ()) { view.releasePages() }
}

// A page belongs to a single file for its entire lifetime. Keep its UIImageView in
// the hierarchy across selection changes, including cancelled and reversed swipes.
final class PhotoPagingView: UIScrollView, UIScrollViewDelegate {
    private let storage: StorageService
    private let previews = GalleryImageLoader()
    private let thumbnails = GalleryImageLoader()
    private let previewCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 6
        cache.totalCostLimit = 36 * 1024 * 1024
        return cache
    }()
    private(set) var pages = [Int: PhotoScrollView]()
    private(set) var selection = 0
    private var files: [String] = []
    private var size = CGSize.zero
    private var anchor = -1
    private var updating = false
    private var animating = false
    var onSelection: ((Int) -> Void)?
    var toggle: (() -> Void)?
    var close: (() -> Void)?

    init(storage: StorageService) {
        self.storage = storage
        super.init(frame: .zero)
        isPagingEnabled = true
        isDirectionalLockEnabled = true
        contentInsetAdjustmentBehavior = .never
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        scrollsToTop = false
        panGestureRecognizer.maximumNumberOfTouches = 1
        backgroundColor = .black
        delegate = self
    }

    required init?(coder: NSCoder) { return nil }

    func configure(files newFiles: [String], index: Int, animating: Bool) {
        let changed = files != newFiles
        let target = min(max(0, index), max(0, newFiles.count - 1))
        self.animating = animating
        if changed || target != selection {
            files = newFiles
            selection = target
            anchor = -1
            arrange()
        } else {
            pages[selection]?.setPlayback(animating && !isDragging && !isDecelerating)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !updating else { return }
        if size != bounds.size { arrange() }
        else if anchor != nearest { populate(around: nearest) }
    }

    private func arrange() {
        guard !updating, bounds.width > 0, bounds.height > 0 else { return }
        updating = true
        defer { updating = false }
        size = bounds.size
        contentSize = CGSize(width: size.width * CGFloat(files.count), height: size.height)
        contentOffset = CGPoint(x: CGFloat(selection) * size.width, y: 0)
        anchor = -1
        populate(around: selection)
        settle()
    }

    private func populate(around center: Int) {
        guard center != anchor else { return }
        anchor = center
        let desired = [center, center + 1, center - 1].filter { files.indices.contains($0) }
        var previous = pages
        pages.removeAll(keepingCapacity: true)
        for i in desired {
            let name = files[i]
            let page: PhotoScrollView
            let retainedIndex = previous[i]?.fileName == name ? i : previous.first(where: { $0.value.fileName == name })?.key
            if let key = retainedIndex, let existing = previous.removeValue(forKey: key) {
                page = existing
            } else {
                page = PhotoScrollView(fileName: name)
                page.toggle = { [weak self] in self?.toggle?() }
                page.close = { [weak self] in self?.close?() }
                page.changed = { [weak self, weak page] zoomed in
                    guard let self, let page, self.pages[self.selection] === page else { return }
                    self.panGestureRecognizer.isEnabled = !zoomed
                    page.setPlayback(!zoomed && self.animating)
                }
                addSubview(page)
                page.load(storage: storage, previews: previews, thumbnails: thumbnails, previewCache: previewCache, priority: i == center ? .userInitiated : .utility)
            }
            pages[i] = page
            let frame = CGRect(x: CGFloat(i) * size.width, y: 0, width: size.width, height: size.height)
            if page.frame != frame { page.frame = frame }
        }
        for old in previous.values { old.releaseImage() }
    }

    func releasePages() {
        for page in pages.values { page.releaseImage() }
        pages.removeAll()
        previewCache.removeAllObjects()
        anchor = -1
    }

    private var nearest: Int {
        guard size.width > 0, !files.isEmpty else { return 0 }
        return min(max(0, Int((contentOffset.x / size.width).rounded())), files.count - 1)
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === panGestureRecognizer {
            let velocity = panGestureRecognizer.velocity(in: self)
            guard abs(velocity.x) > abs(velocity.y) else { return false }
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        pages[selection]?.setPlayback(false)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !updating, size == bounds.size, size.width > 0 else { return }
        // At the halfway point the two visible pages stay put. Only the page
        // outside the viewport is exchanged, before the next gesture begins.
        populate(around: nearest)
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { settle() }
    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) { settle() }
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { settle() }
    }

    private func settle() {
        let index = nearest
        populate(around: index)
        let previous = selection
        selection = index
        for (i, page) in pages {
            if i != index { page.resetZoom() }
            page.setPlayback(i == index && animating)
        }
        panGestureRecognizer.isEnabled = (pages[index]?.zoomScale ?? 1) <= 1.001
        if previous != selection { onSelection?(index) }
    }
}

final class PhotoScrollView: UIScrollView, UIScrollViewDelegate {
    let picture = UIImageView()
    var toggle: (() -> Void)?
    var close: (() -> Void)?
    var changed: ((Bool) -> Void)?
    private var viewport = CGSize.zero
    private lazy var pull = UIPanGestureRecognizer(target: self, action: #selector(pullDown(_:)))

    let fileName: String
    private var url: URL?
    private var preview: UIImage?
    private var previewTask: Task<Void, Never>?
    private var thumbnailTask: Task<Void, Never>?
    private var detailTask: Task<Void, Never>?
    private var animationTask: Task<Void, Never>?
    private var zoomed = false
    private var wantsDetail = false
    private var showingDetail = false
    private var playback = false
    private let loading = UIActivityIndicatorView(style: .medium)
    private let errorLabel = UILabel()
    var hasPreview: Bool { preview != nil }

    init(fileName: String) {
        self.fileName = fileName
        super.init(frame: .zero)
        scrollsToTop = false
        loading.color = .white
        loading.hidesWhenStopped = true
        errorLabel.text = "无法读取原图"
        errorLabel.textColor = .white
        errorLabel.sizeToFit()
        errorLabel.isHidden = true
        addSubview(errorLabel)
        addSubview(loading)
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

    func load(storage: StorageService, previews: GalleryImageLoader, thumbnails: GalleryImageLoader, previewCache: NSCache<NSString, UIImage>, priority: TaskPriority) {
        if let portrait = DemoPortrait(rawValue: fileName), let image = UIImage(named: portrait.asset) {
            preview = image
            display(image)
            return
        }
        guard StorageService.isMediaName(fileName) else { errorLabel.isHidden = false; return }
        let file = storage.mediaDirectory.appendingPathComponent(fileName)
        url = file
        let previewKey = file.path as NSString
        if let cachedPreview = previewCache.object(forKey: previewKey) {
            preview = cachedPreview
            display(cachedPreview)
            return
        }
        if let cached = AvatarImageCache.shared.image(forKey: "\(file.path)#560") {
            display(cached)
        } else {
            loading.startAnimating()
            thumbnailTask = Task(priority: priority) { [weak self] in
                let thumb = await thumbnails.image(at: file, pixels: 560, cached: true)
                guard !Task.isCancelled, let self, self.preview == nil, !self.showingDetail, let thumb else { return }
                self.display(thumb)
            }
        }
        previewTask = Task(priority: priority) { [weak self, weak previewCache] in
            let image = await previews.image(at: file, pixels: 2048)
            guard !Task.isCancelled, let self else { return }
            self.loading.stopAnimating()
            guard let image else {
                self.errorLabel.isHidden = self.picture.image != nil
                return
            }
            let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
            previewCache?.setObject(image, forKey: previewKey, cost: max(1, cost))
            self.preview = image
            if !self.showingDetail { self.display(image) }
        }
    }

    func releaseImage() {
        thumbnailTask?.cancel()
        previewTask?.cancel()
        detailTask?.cancel()
        animationTask?.cancel()
        removeFromSuperview()
        picture.image = nil
        preview = nil
    }

    func setPlayback(_ enabled: Bool) {
        let play = enabled && !zoomed
        guard playback != play else { return }
        playback = play
        animationTask?.cancel()
        guard play, let url, ["gif", "webp"].contains(url.pathExtension.lowercased()) else { return }
        animationTask = Task { [weak self] in
            guard let animation = await GalleryMediaService.shared.animation(at: url) else { return }
            while !Task.isCancelled, let (image, delay) = await animation.next() {
                guard !Task.isCancelled, self != nil else { return }
                self?.display(image)
                do { try await Task.sleep(nanoseconds: delay) } catch { return }
            }
        }
    }

    func resetZoom() {
        if zoomScale != 1 { setZoomScale(1, animated: false) }
        updateZoom(isZoomed: false, loadDetail: false)
        if contentOffset != .zero { contentOffset = .zero }
    }

    private func updateZoom(isZoomed: Bool, loadDetail: Bool) {
        if isZoomed != zoomed {
            zoomed = isZoomed
            changed?(isZoomed)
        }
        guard loadDetail != wantsDetail else { return }
        wantsDetail = loadDetail
        detailTask?.cancel()
        detailTask = nil
        if loadDetail, let url {
            detailTask = Task { [weak self] in
                let image = await GalleryImageLoader.shared.image(at: url, pixels: 3200)
                guard !Task.isCancelled, let self, self.wantsDetail, let image else { return }
                self.showingDetail = true
                self.display(image)
            }
        } else {
            showingDetail = false
            if let preview { display(preview) }
        }
    }

    private func display(_ image: UIImage) {
        loading.stopAnimating()
        errorLabel.isHidden = true
        guard picture.image !== image else { return }
        picture.image = image
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        loading.center = CGPoint(x: bounds.midX, y: bounds.midY)
        errorLabel.center = loading.center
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
        updateZoom(isZoomed: zoomScale > 1.001, loadDetail: zoomScale > 1.25)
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
        if gestureRecognizer === panGestureRecognizer && zoomScale <= 1.001 { return false }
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
