import SwiftUI

struct GalleryDrawerControls: View {
    @EnvironmentObject private var store: TavernStore
    let session: ChatSession
    @State private var viewing: GallerySelection?
    @State private var adding = false

    var body: some View {
        let ids = store.characters(for: session).map(\.id)
        let photos = store.workspace.gallery.photos(for: ids)
        VelvetCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                if photos.isEmpty || ids.count > 1 {
                    Button {
                        if photos.isEmpty { adding = true }
                        else { viewing = GallerySelection(photos: photos) }
                    } label: {
                        HStack {
                            Label(photos.isEmpty ? "添加美照" : "群聊美照 (\(photos.count))", systemImage: "photo.stack")
                            Spacer()
                            Image(systemName: photos.isEmpty ? "plus" : "chevron.right")
                        }
                        .font(.subheadline.bold()).foregroundColor(TavoPalette.champagne)
                        .frame(minHeight: 36)
                    }
                    Divider()
                }
                Toggle("显示背景", isOn: Binding(get: { session.enableBackground }, set: { value in
                    if let i = store.workspace.sessions.firstIndex(where: { $0.id == session.id }) {
                        store.workspace.sessions[i].enableBackground = value
                        store.scheduleSave()
                    }
                }))
                WallpaperControls(session: session)
            }.font(.subheadline)
        }
        .fullScreenCover(item: $viewing) { FullscreenImageGalleryView(selection: $0) }
        .sheet(isPresented: $adding) { GalleryImportView(characterID: ids.count == 1 ? ids.first : nil) }
    }
}

struct WallpaperControls: View {
    @EnvironmentObject private var store: TavernStore
    let session: ChatSession

    private var settings: WallpaperSettings { store.workspace.gallery.wallpaper }
    private func binding<T>(_ key: WritableKeyPath<WallpaperSettings, T>) -> Binding<T> {
        Binding(get: { settings[keyPath: key] }, set: { value in
            store.workspace.gallery.wallpaper[keyPath: key] = value
            store.scheduleSave()
        })
    }

    private func interval(_ seconds: Int) -> String { seconds == 0 ? "仅手动" : "每 \(seconds / 60) 分钟" }

    var body: some View {
        Toggle("美照壁纸轮播（\(interval(settings.intervalSeconds))）", isOn: binding(\.enabled))
        if settings.enabled {
            Picker("壁纸范围", selection: binding(\.scope)) {
                Text("当前角色").tag(WallpaperScope.currentCharacters)
                Text("全部已选").tag(WallpaperScope.allSelected)
            }.pickerStyle(.segmented)
            if settings.scope == .currentCharacters {
                Toggle("没有匹配时使用全部已选", isOn: binding(\.fallbackToAll))
            }
            HStack {
                Picker("间隔", selection: binding(\.intervalSeconds)) {
                    ForEach(WallpaperSettings.intervals, id: \.self) { seconds in Text(interval(seconds)).tag(seconds) }
                }.pickerStyle(.menu)
                Spacer()
                Button("换一张") { store.wallpaperAdvance &+= 1 }
                    .buttonStyle(.bordered).disabled(!session.enableBackground)
            }
            Toggle("随机轮播", isOn: binding(\.shuffle))
            let dim = binding(\.dimOpacity)
            let opacity = settings.dimOpacity ?? store.resolvedTheme(for: session).backgroundDimOpacity
            HStack {
                Text("遮罩 \(Int(opacity * 100))%").font(.caption.monospacedDigit())
                Slider(value: Binding(get: { opacity }, set: { dim.wrappedValue = $0 }), in: 0...1)
                Button("跟随主题") { dim.wrappedValue = nil }.font(.caption).fixedSize()
            }
            let count = store.workspace.gallery.wallpapers(for: store.characters(for: session).map(\.id)).count
            Text(count == 0 ? "没有匹配的壁纸，将保留主题背景。" : "已匹配 \(count) 张 · 轮播设置适用于所有会话")
                .font(.caption).foregroundColor(TavoPalette.textSecondary)
        }
    }
}

private struct WallpaperRequest: Equatable {
    let names: [String]
    let pixels: Int
    let interval: Int
    let shuffle: Bool
    let advance: Int
    let active: Bool
}

private struct WallpaperFrame: Identifiable {
    let id: String
    let image: UIImage
    let pixels: Int
}

struct GalleryWallpaperView: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var scale
    let characterIDs: [UUID]
    let themeDim: Double
    @State private var current: WallpaperFrame?
    @State private var next: WallpaperFrame?
    @State private var changed = Date.distantPast
    @State private var lastAdvance: Int?

    var body: some View {
        let gallery = store.workspace.gallery
        let settings = gallery.wallpaper
        let names = gallery.wallpapers(for: characterIDs).map(\.fileName)
        GeometryReader { proxy in
            let pixels = min(2048, Int(max(proxy.size.width, proxy.size.height) * max(1, scale)))
            let request = WallpaperRequest(names: names, pixels: pixels, interval: settings.intervalSeconds,
                                           shuffle: settings.shuffle, advance: store.wallpaperAdvance, active: phase == .active)
            ZStack {
                Color.clear
                if let current, names.contains(current.id) {
                    Image(uiImage: current.image).resizable().scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .overlay(Color.black.opacity(settings.dimOpacity ?? themeDim))
                        .id(current.id).transition(.opacity)
                }
            }
            .task(id: request) { await rotate(request) }
        }
        .allowsHitTesting(false)
    }

    private func load(_ names: [String], pixels: Int) async -> WallpaperFrame? {
        for name in names {
            guard !Task.isCancelled else { break }
            if let url = store.storage.mediaURL(for: name),
               let image = await GalleryImageLoader.shared.image(at: url, pixels: pixels) {
                return WallpaperFrame(id: name, image: image, pixels: pixels)
            }
        }
        return nil
    }

    @MainActor private func rotate(_ request: WallpaperRequest) async {
        let names = request.names
        guard !names.isEmpty, request.pixels > 0 else { current = nil; next = nil; return }
        // A static first frame does not need the app timer. UIKit-hosted windows
        // can appear before SwiftUI publishes the foreground phase.
        var advance = lastAdvance != nil && lastAdvance != request.advance
        lastAdvance = request.advance
        if current?.pixels != request.pixels || !names.contains(current?.id ?? "") {
            next = nil
            current = nil
            let first = await load(request.shuffle ? names.shuffled() : names, pixels: request.pixels)
            guard !Task.isCancelled, let first else { return }
            withAnimation(reduceMotion || !request.active ? nil : .easeInOut(duration: 0.5)) { current = first }
            changed = Date()
            advance = false
        }
        guard names.count > 1 else { next = nil; return }
        while !Task.isCancelled && (request.active || advance) {
            guard let id = current?.id, let index = names.firstIndex(of: id) else { return }
            let remaining = Array(names.dropFirst(index + 1)) + Array(names.prefix(index))
            let choices = request.shuffle ? remaining.shuffled() : remaining
            if next == nil || !remaining.contains(next?.id ?? "") || (!request.shuffle && next?.id != choices.first) {
                next = nil
                let loaded = await load(choices, pixels: request.pixels)
                guard !Task.isCancelled else { return }
                next = loaded
            }
            guard next != nil else { return }
            if !advance {
                guard request.interval > 0 else { return }
                let seconds = max(0, min(600, Double(request.interval) - Date().timeIntervalSince(changed)))
                do { try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) } catch { return }
            }
            guard !Task.isCancelled else { return }
            advance = false
            withAnimation(reduceMotion || !request.active ? nil : .easeInOut(duration: 1.2)) { current = next }
            next = nil
            changed = Date()
            // Let SwiftUI release the outgoing layer before decoding another frame.
            if !reduceMotion {
                do { try await Task.sleep(nanoseconds: 1_250_000_000) } catch { return }
            }
        }
    }
}
