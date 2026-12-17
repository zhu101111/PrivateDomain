import Foundation
import ImageIO
import SwiftUI
import UIKit

/// Shared thread-safe memory cache for downsampled avatar images (eliminates disk I/O & full-PNG decoding stutter while scrolling chats).
final class AvatarImageCache: @unchecked Sendable {
    static let shared = AvatarImageCache()
    private let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 120
        c.totalCostLimit = 48 * 1024 * 1024
        return c
    }()

    func image(forKey key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    func setImage(_ image: UIImage, forKey key: String) {
        let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        cache.setObject(image, forKey: key as NSString, cost: max(1, cost))
    }

    static func downsample(data: Data, maxPixelSize: CGFloat) -> UIImage? {
        let opts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let src = CGImageSourceCreateWithData(data as CFData, opts as CFDictionary) else {
            return UIImage(data: data)
        }
        let thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        if let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) {
            return UIImage(cgImage: cg)
        }
        return UIImage(data: data)
    }
}

/// Only view code sees a bundled reference. Never persist one into a card or an export.
enum DemoPortrait: String {
    case wanqing = "bundle://Wanqing"
    case chenzhou = "bundle://Chenzhou"

    var asset: String { self == .wanqing ? "Wanqing" : "Chenzhou" }
}

extension CharacterCard {
    var displayPortrait: String? {
        if let file = avatarFileName, !file.isEmpty { return file }
        guard sourceFormat == "builtin", creator == "私人邻域" else { return nil }
        switch name {
        case "苏晚晴": return DemoPortrait.wanqing.rawValue
        case "陆沉舟": return DemoPortrait.chenzhou.rawValue
        default: return nil
        }
    }
}

struct AvatarView: View {
    let fileName: String?
    let fallbackTitle: String
    var size: CGFloat = 48
    var shape: AvatarShapeStyle = .circle
    var fillContainer: Bool = false
    var storage: StorageService = .shared

    @State private var uiImage: UIImage?

    var body: some View {
        Group {
            if shape == .hidden {
                EmptyView()
            } else if fillContainer {
                content
                    .clipped()
                    .task(id: fileName) { await loadImage() }
            } else {
                content
                    .frame(width: size, height: size)
                    .clipShape(clipShape)
                    .overlay(
                        clipShape
                            .stroke(Color.white.opacity(0.14), lineWidth: 0.7)
                    )
                    .task(id: fileName) { await loadImage() }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let portrait = DemoPortrait(rawValue: fileName ?? "") {
            Image(portrait.asset)
                .resizable()
                .scaledToFill()
        } else if let image = uiImage {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
        } else {
            let palette = editorialPalette(for: fallbackTitle)
            ZStack {
                LinearGradient(
                    colors: [palette.top, palette.bottom],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                RadialGradient(
                    colors: [palette.glow.opacity(0.28), .clear],
                    center: .topTrailing,
                    startRadius: 2,
                    endRadius: max(size, 140)
                )

                // Subtle editorial ring motif so imageless cards look refined rather than flat
                Circle()
                    .stroke(palette.glow.opacity(0.16), lineWidth: 0.8)
                    .scaleEffect(0.76)

                Text(String(fallbackTitle.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1)).ifEmpty("域"))
                    .font(.system(size: min(size * 0.38, 42), weight: .semibold, design: .serif))
                    .foregroundColor(palette.ink)
            }
        }
    }

    private var clipShape: AnyShape {
        switch shape {
        case .circle:
            return AnyShape(Circle())
        case .rounded:
            return AnyShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        case .hidden:
            return AnyShape(Circle())
        }
    }

    @MainActor private func loadImage() async {
        guard let name = fileName, !name.isEmpty, DemoPortrait(rawValue: name) == nil else {
            uiImage = nil
            return
        }
        let targetMaxPx: CGFloat = fillContainer ? 640 : max(128, size * 3)
        let cacheKey = "\(name)#\(Int(targetMaxPx))"
        if let cached = AvatarImageCache.shared.image(forKey: cacheKey) {
            if uiImage !== cached {
                uiImage = cached
            }
            return
        }
        let svc = storage
        uiImage = nil
        let result = await Task.detached(priority: .userInitiated) {
            let loaded: UIImage?
            if let data = svc.loadMediaData(fileName: name) {
                loaded = AvatarImageCache.downsample(data: data, maxPixelSize: targetMaxPx)
            } else {
                loaded = nil
            }
            if let img = loaded {
                AvatarImageCache.shared.setImage(img, forKey: cacheKey)
            }
            return loaded
        }.value
        guard !Task.isCancelled else { return }
        uiImage = result
    }

    private struct EditorialPalette {
        let top: Color
        let bottom: Color
        let glow: Color
        let ink: Color
    }

    private func editorialPalette(for name: String) -> EditorialPalette {
        let palettes: [EditorialPalette] = [
            EditorialPalette(top: Color(hex: "#252036"), bottom: Color(hex: "#141220"), glow: Color(hex: "#D9B073"), ink: Color(hex: "#F2DFC0")),
            EditorialPalette(top: Color(hex: "#1B2A38"), bottom: Color(hex: "#101822"), glow: Color(hex: "#8AB8E6"), ink: Color(hex: "#DCEBFA")),
            EditorialPalette(top: Color(hex: "#331F2A"), bottom: Color(hex: "#1A1016"), glow: Color(hex: "#E2A6B4"), ink: Color(hex: "#F7DEE4")),
            EditorialPalette(top: Color(hex: "#282722"), bottom: Color(hex: "#151513"), glow: Color(hex: "#CFA15E"), ink: Color(hex: "#EFE2CB")),
            EditorialPalette(top: Color(hex: "#1C2E2B"), bottom: Color(hex: "#101A19"), glow: Color(hex: "#7EC4B6"), ink: Color(hex: "#D6F0EA"))
        ]
        // Swift's hashValue changes at each launch. Keep a character's monogram recognizable.
        let index = name.utf8.reduce(0) { ($0 * 31 + Int($1)) % palettes.count }
        return palettes[index]
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String {
        isEmpty ? fallback : self
    }
}

struct FullscreenImageGalleryView: View {
    let fileNames: [String]
    let initialIndex: Int
    @Environment(\.dismiss) private var dismiss

    @State private var currentIndex: Int = 0
    @State private var scale: CGFloat = 1.0

    init(fileNames: [String], initialIndex: Int = 0) {
        self.fileNames = fileNames
        self.initialIndex = initialIndex
        self._currentIndex = State(initialValue: min(max(0, initialIndex), max(0, fileNames.count - 1)))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            TabView(selection: $currentIndex) {
                ForEach(Array(fileNames.enumerated()), id: \.offset) { index, fileName in
                    ZoomableImagePage(fileName: fileName, scale: $scale)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .automatic))

            VStack {
                HStack {
                    Text("\(currentIndex + 1) / \(max(1, fileNames.count))")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white.opacity(0.85))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.14))
                        .clipShape(Capsule())
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.white)
                            .padding(10)
                            .background(Color.white.opacity(0.18))
                            .clipShape(Circle())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                Spacer()
            }
        }
    }
}

private struct ZoomableImagePage: View {
    let fileName: String
    @Binding var scale: CGFloat
    @State private var image: UIImage?
    @State private var lastScale: CGFloat = 1.0

    var body: some View {
        Group {
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .gesture(
                        MagnificationGesture()
                            .onChanged { value in
                                scale = min(max(1.0, lastScale * value), 4.0)
                            }
                            .onEnded { _ in
                                lastScale = scale
                            }
                    )
                    .onTapGesture(count: 2) {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                            scale = scale > 1.2 ? 1.0 : 2.2
                            lastScale = scale
                        }
                    }
            } else {
                ProgressView()
                    .tint(.white)
            }
        }
        .task(id: fileName) {
            if let portrait = DemoPortrait(rawValue: fileName) {
                image = UIImage(named: portrait.asset)
            } else if let data = StorageService.shared.loadMediaData(fileName: fileName) {
                image = UIImage(data: data)
            }
        }
    }
}
