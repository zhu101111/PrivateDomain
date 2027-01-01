import SwiftUI

struct VersionBadge: View {
    var active = false
    var body: some View {
        Text(active ? "生效中 ✓" : "版本卡")
            .font(.system(size: 11, weight: .bold))
            .foregroundColor(active ? TavoPalette.champagneInk : .white)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background {
                if active { Capsule().fill(TavoPalette.primaryGradient) }
                else { Capsule().fill(.black.opacity(0.58)).overlay(Capsule().strokeBorder(.white.opacity(0.25))) }
            }
    }
}

struct VersionShelf: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Namespace private var outline
    let root: CharacterCard
    let add: () -> Void
    let choose: (UUID) -> Void
    @State private var rename: CharacterCardVersion?
    @State private var removal: CharacterCardVersion?
    @State private var label = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if root.versions.isEmpty {
                Button(action: add) { Label("添加版本卡", systemImage: "plus.circle").font(.subheadline.bold()) }
            } else {
                Text("角色版本卡（\(root.slotCount)）").font(.headline)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(root.slotIDs, id: \.self) { slot in
                            tile(slot)
                        }
                        Button(action: add) {
                            VStack(spacing: 10) {
                                Image(systemName: "plus.circle.fill").font(.title2)
                                Text("导入版本卡").font(.caption.bold())
                            }.frame(width: 114, height: 162)
                                .overlay(RoundedRectangle(cornerRadius: 18).stroke(style: StrokeStyle(lineWidth: 1, dash: [6, 4])))
                        }
                    }.padding(.vertical, 6).padding(.horizontal, 3)
                    .animation(reduce ? .easeOut(duration: 0.15) : .spring(response: 0.4, dampingFraction: 0.8), value: root.activeSlotID)
                }
            }
        }
        .tint(TavoPalette.champagne)
        .alert("重命名版本", isPresented: Binding(get: { rename != nil }, set: { if !$0 { rename = nil } }), presenting: rename) { slot in
            TextField("版本名", text: $label)
            Button("保存") { store.renameVersion(slot.id, for: root.id, label: label) }
            Button("取消", role: .cancel) {}
        }
        .alert("卸下版本卡？", isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }), presenting: removal) { slot in
            Button("卸下", role: .destructive) { store.removeVersion(slot.id, for: root.id) }
            Button("取消", role: .cancel) {}
        } message: { _ in Text("美照原图会保留，锁定此版本的对话将回退到生效版。") }
    }

    private func tile(_ id: UUID) -> some View {
        let active = root.activeSlotID == id
        let card = root.previewCard(id)
        return Button { if !active { choose(id) } } label: {
            ZStack(alignment: .bottomLeading) {
                AvatarView(fileName: card.displayPortrait, fallbackTitle: card.displayName, size: 164, shape: .rounded, fillContainer: true)
                    .opacity(active ? 1 : 0.75)
                LinearGradient(colors: [.clear, .black.opacity(0.83)], startPoint: .center, endPoint: .bottom)
                Text(root.label(for: id)).font(.subheadline.bold()).foregroundColor(.white).lineLimit(1).padding(10)
            }
            .frame(width: 120, height: 164).clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay(alignment: .topLeading) { if active { VersionBadge(active: true).padding(8) } }
            .overlay {
                if active {
                    let border = RoundedRectangle(cornerRadius: 18).strokeBorder(TavoPalette.champagne, lineWidth: 2)
                        .shadow(color: TavoPalette.champagne.opacity(0.48), radius: 5)
                    if reduce { border } else { border.matchedGeometryEffect(id: "active", in: outline) }
                }
            }
        }.buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            if let version = root.versions.first(where: { $0.id == id }) {
                Menu {
                    Button("重命名") { label = version.label; rename = version }
                    Button("卸下版本卡", role: .destructive) { removal = version }
                } label: {
                    Image(systemName: "ellipsis").font(.caption.bold()).foregroundColor(.white)
                        .frame(width: 26, height: 26).background(.black.opacity(0.65), in: Circle()).padding(7)
                }
            }
        }
    }
}

struct VersionSourcePicker: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let root: CharacterCard
    @State private var importing = false
    @State private var busy = false
    @State private var error = ""
    @State private var label = ""

    var body: some View {
        NavigationStack {
            List {
                Button { importing = true } label: { Label("导入含角色卡的 PNG", systemImage: "square.and.arrow.down") }
                Section("从美图库挂载 · 复用原图") {
                    TextField("版本名称（可选）", text: $label)
                    if !error.isEmpty { Text(error).foregroundColor(TavoPalette.lamplight) }
                    ForEach(store.workspace.gallery.items.filter { $0.hasEmbeddedCard }) { item in
                        Button {
                            busy = true
                            Task {
                                defer { busy = false }
                                do {
                                    try await store.mountVersion(photoId: item.id, characterId: root.id, label: label)
                                    dismiss()
                                } catch let failure { error = failure.localizedDescription }
                            }
                        } label: {
                            HStack {
                                GalleryImage(fileName: item.fileName).frame(width: 54, height: 70).clipShape(RoundedRectangle(cornerRadius: 10))
                                VStack(alignment: .leading) {
                                    Text(item.title.isEmpty ? item.embeddedCardName ?? "含角色卡" : item.title)
                                    Text(item.details).font(.caption).foregroundColor(TavoPalette.plumMuted)
                                }
                                Spacer()
                                Image(systemName: root.versionID(for: item) == nil ? "plus.circle" : "checkmark.circle.fill")
                            }
                        }.disabled(root.versionID(for: item) != nil)
                    }
                }
            }
            .disabled(busy).navigationTitle("添加版本卡").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成") { dismiss() } }
            .sheet(isPresented: $importing) { GalleryImportView(characterID: root.id, mounting: true) }
        }.preferredColorScheme(.dark).tint(TavoPalette.champagne)
    }
}
