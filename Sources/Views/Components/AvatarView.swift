import SwiftUI
import UIKit

struct AvatarView: View {
    let fileName: String?
    let fallbackTitle: String
    var size: CGFloat = 48
    var shape: AvatarShapeStyle = .circle
    var storage: StorageService = .shared

    @State private var uiImage: UIImage?

    var body: some View {
        Group {
            if shape == .hidden {
                EmptyView()
            } else {
                content
                    .frame(width: size, height: size)
                    .clipShape(clipShape)
                    .overlay(
                        clipShape
                            .stroke(Color.white.opacity(0.14), lineWidth: 0.8)
                    )
                    .task(id: fileName) {
                        loadImage()
                    }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let image = uiImage {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
        } else {
            ZStack {
                LinearGradient(
                    colors: gradientForName(fallbackTitle),
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Text(String(fallbackTitle.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1)).ifEmpty("域"))
                    .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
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

    private func loadImage() {
        guard let name = fileName, !name.isEmpty else {
            uiImage = nil
            return
        }
        let svc = storage
        Task.detached(priority: .userInitiated) {
            let loaded: UIImage?
            if let data = svc.loadMediaData(fileName: name) {
                loaded = UIImage(data: data)
            } else {
                loaded = nil
            }
            await MainActor.run { [loaded] in
                self.uiImage = loaded
            }
        }
    }

    private func gradientForName(_ name: String) -> [Color] {
        let palettes: [[Color]] = [
            [Color(hex: "#6C5CE7"), Color(hex: "#A29BFE")],
            [Color(hex: "#C44569"), Color(hex: "#F78FB3")],
            [Color(hex: "#2B7AE4"), Color(hex: "#63B3ED")],
            [Color(hex: "#B7791F"), Color(hex: "#E8B968")],
            [Color(hex: "#16A085"), Color(hex: "#48C9B0")]
        ]
        let hash = abs(name.hashValue)
        return palettes[hash % palettes.count]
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
            if let data = StorageService.shared.loadMediaData(fileName: fileName) {
                image = UIImage(data: data)
            }
        }
    }
}
