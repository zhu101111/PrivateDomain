import SwiftUI

struct CharacterPhotoHero: View {
    let root: CharacterCard
    let choose: (UUID) -> Void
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
        .aspectRatio(0.8, contentMode: .fit)
        .overlay {
            LinearGradient(colors: [.clear, .black.opacity(0.78)], startPoint: .center, endPoint: .bottom)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 12) {
                if photos.indices.contains(page), let slot = root.versionID(for: photos[page]), slot != root.activeSlotID {
                    Button { choose(slot) } label: {
                        Text("设此版生效").font(.subheadline.bold()).padding(.horizontal, 16).frame(height: 38)
                            .liquidGlass(in: Capsule(), tint: .black, tintOpacity: 0.5)
                    }
                }
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(root.displayName).font(.title.bold()).lineLimit(1)
                        Text("生效：\(root.activeLabel) · \(root.slotCount)版").font(.caption.bold()).lineLimit(1)
                            .padding(.horizontal, 10).padding(.vertical, 6).background(.black.opacity(0.48), in: Capsule())
                    }
                    Spacer()
                    Text("\(min(page + 1, photos.count))/\(photos.count)").font(.caption.bold()).monospacedDigit()
                        .padding(.horizontal, 10).frame(height: 32).background(.black.opacity(0.5), in: Capsule())
                    Button(action: add) {
                        Image(systemName: "plus").font(.headline).frame(width: 40, height: 40)
                            .background(TavoPalette.primaryGradient, in: Circle()).foregroundColor(TavoPalette.champagneInk)
                    }.accessibilityLabel("添图")
                }
            }.padding(16).foregroundColor(.white)
        }
        .onChange(of: root.activeSlotID) { _ in page = 0 }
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
                    Text("添加角色美照（保留 2K/4K 原图）").font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right")
                }
                .foregroundColor(TavoPalette.champagneSoft).padding(18)
                .liquidGlass(in: RoundedRectangle(cornerRadius: 20), tint: TavoPalette.champagne, tintOpacity: 0.16)
            }.buttonStyle(ScalePressButtonStyle())
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 16) {
                    Text("角色美照（\(photos.count)）").font(.headline)
                    Spacer()
                    Button(action: add) { Label("添加", systemImage: "plus") }
                    Button(action: all) { HStack(spacing: 4) { Text("全部"); Image(systemName: "chevron.right") } }
                }.font(.subheadline.weight(.semibold)).tint(TavoPalette.champagne)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(Array(photos.enumerated()), id: \.element.id) { i, photo in
                            Button { open(i) } label: { PhotoTile(photo: photo, fixedAspect: 0.75).frame(width: 150, height: 200) }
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

extension CharacterCard {
    func versionID(for photo: GalleryPhoto) -> UUID? {
        if let slot = slot(for: photo) { return slot.id }
        if photo.hasEmbeddedCard && avatarFileName == photo.fileName { return id }
        return nil
    }

    func orderedPhotos(_ gallery: BeautyGallery) -> [GalleryPhoto] {
        let active = previewCard(activeSlotID).avatarFileName
        return gallery.photos(for: [id]).sorted { a, b in
            if (a.fileName == active) != (b.fileName == active) { return a.fileName == active }
            if a.isFavorite != b.isFavorite { return a.isFavorite }
            return max(a.pixelWidth ?? 0, a.pixelHeight ?? 0) > max(b.pixelWidth ?? 0, b.pixelHeight ?? 0)
        }
    }
}
