import SwiftUI

struct CharacterPhotoHero: View {
    let photos: [GalleryPhoto]
    let add: () -> Void
    let open: (Int) -> Void
    @State private var page = 0

    var body: some View {
        TabView(selection: $page) {
            ForEach(Array(photos.enumerated()), id: \.element.id) { i, photo in
                Button { open(i) } label: {
                    GalleryImage(fileName: photo.fileName, pixels: 1440)
                }
                .buttonStyle(.plain).tag(i)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .frame(height: 230)
        .overlay(alignment: .bottomTrailing) {
            HStack(spacing: 12) {
                Text("\(min(page + 1, photos.count))/\(photos.count)").font(.caption.bold()).monospacedDigit()
                Button(action: add) { Label("添图", systemImage: "plus").font(.subheadline.bold()) }
            }
            .foregroundColor(.white).padding(.horizontal, 14).frame(minHeight: 40)
            .liquidGlass(in: Capsule(), tint: .black, tintOpacity: 0.58).padding(12)
        }
        .onChange(of: photos.count) { page = max(0, min(page, $0 - 1)) }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

struct CharacterPhotoStrip: View {
    let photos: [GalleryPhoto]
    let add: () -> Void
    let all: () -> Void
    let open: (Int) -> Void

    var body: some View {
        if photos.isEmpty {
            Button(action: add) {
                HStack(spacing: 12) {
                    Image(systemName: "photo.badge.plus").font(.title2)
                    Text("添加角色美照").font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right")
                }
                .foregroundColor(TavoPalette.champagneSoft).padding(18)
                .liquidGlass(in: RoundedRectangle(cornerRadius: 20), tint: TavoPalette.champagne, tintOpacity: 0.16)
            }.buttonStyle(ScalePressButtonStyle())
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 16) {
                    Text("角色美照").font(.headline)
                    Spacer()
                    Button(action: add) { Label("添加", systemImage: "plus") }
                    Button(action: all) { HStack(spacing: 4) { Text("全部"); Image(systemName: "chevron.right") } }
                }.font(.subheadline.weight(.semibold)).tint(TavoPalette.champagne)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(Array(photos.enumerated()), id: \.element.id) { i, photo in
                            Button { open(i) } label: { PhotoTile(photo: photo, fixedAspect: 0.75).frame(width: 132, height: 176) }
                                .buttonStyle(ScalePressButtonStyle())
                        }
                    }
                }
            }
        }
    }
}

struct GalleryCountButton: View {
    let count: Int
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "photo.on.rectangle.angled")
                Text("\(count)").monospacedDigit()
            }
            .font(.caption.bold()).foregroundColor(.white).padding(.horizontal, 9).padding(.vertical, 6)
            .liquidGlass(in: Capsule(), tint: .black, tintOpacity: 0.7, shadowRadius: 5)
            .frame(minHeight: 44)
        }.buttonStyle(.plain).accessibilityLabel("看 \(count) 张美照")
    }
}
