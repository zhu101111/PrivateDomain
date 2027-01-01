import SwiftUI

extension CharacterCard {
    var slotIDs: [UUID] { [id] + versions.map(\.id) }

    func previewCard(_ slot: UUID?) -> CharacterCard {
        var copy = self
        copy.syncAvatarOnVersionSwitch = true
        return copy.resolvedCard(for: slot)
    }
}

struct VersionChoiceMenu: View {
    let root: CharacterCard
    @Binding var selections: [UUID: UUID]
    var group = true

    var body: some View {
        let slot = selections[root.id] ?? root.activeSlotID
        let local = slot != root.activeSlotID
        let color = local ? TavoPalette.lamplight : TavoPalette.champagne
        Menu {
            ForEach(root.slotIDs, id: \.self) { id in
                Button {
                    selections[root.id] = id
                    Haptics.selection()
                } label: {
                    let title = root.label(for: id) + (id == root.activeSlotID ? "（全局）" : "")
                    if id == slot { Label(title, systemImage: "checkmark") } else { Text(title) }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(local ? (group ? "仅本群：" : "仅本对话：") + root.label(for: slot) : "版本：\(root.activeLabel)（全局）")
                    .lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
            }
            .font(.caption.weight(.semibold)).foregroundColor(color)
            .padding(.vertical, 7).padding(.horizontal, 12)
            .background(color.opacity(0.12), in: Capsule())
        }.buttonStyle(.borderless)
    }
}

struct SlotSelection: Identifiable {
    let id: UUID
}

struct VersionComparison: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let root: CharacterCard
    var session: ChatSession?
    @State private var destination: UUID
    @State private var sync: Bool

    init(root: CharacterCard, slot: UUID, session: ChatSession? = nil) {
        self.root = root
        self.session = session
        _destination = State(initialValue: slot)
        _sync = State(initialValue: root.syncAvatarOnVersionSwitch)
    }

    private var source: UUID { session?.lockedSlot(for: root) ?? root.activeSlotID }

    private func details(_ slot: UUID, title: String) -> some View {
        let card = root.previewCard(slot)
        return VStack(spacing: 5) {
            Text(title).font(.caption).foregroundColor(TavoPalette.plumMuted)
            AvatarView(fileName: card.displayPortrait, fallbackTitle: card.displayName, size: 90, shape: .rounded)
            Text(root.label(for: slot)).font(.headline).lineLimit(1)
            Text("\(card.allGreetings.count) 个开场 · \(card.allBoundLorebookIds.count) 本世界书")
            Text("\(store.regexScripts(ownedBy: root.id, versionId: slot).count) 条专属正则")
        }.font(.caption).frame(maxWidth: .infinity)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 15) {
                VStack(spacing: 4) {
                    Text(session == nil ? "切换生效版本" : "仅切换本对话到此版本").font(.headline)
                    Text(root.displayName).font(.caption).foregroundColor(TavoPalette.plumMuted)
                }
                HStack {
                    details(source, title: session == nil ? "当前生效" : "本对话")
                    Image(systemName: "arrow.right").foregroundColor(TavoPalette.champagne)
                    details(destination, title: "将切换至")
                }
                if session != nil {
                    Picker("目标版本", selection: $destination) {
                        ForEach(root.slotIDs.filter { $0 != source }, id: \.self) { slot in
                            Text(root.label(for: slot) + (slot == root.activeSlotID ? "（全局）" : "")).tag(slot)
                        }
                    }.pickerStyle(.menu)
                } else {
                    Toggle("同步更换角色头像 / 封面", isOn: $sync).font(.subheadline)
                }
                Text(session == nil ? "已有的旧对话保持原版本不变，可在聊天右侧栏手动切换。" : "仅影响接下来的回复，历史消息不会改动。")
                    .font(.caption).foregroundColor(TavoPalette.plumMuted)
                ChampagnePillButton(title: session == nil ? "设为当前生效" : "仅切换本对话到此版本", icon: "checkmark") {
                    if let session {
                        store.switchSessionVersion(destination, characterId: root.id, sessionId: session.id)
                    } else {
                        store.activateVersion(destination, for: root.id, syncAvatar: sync)
                    }
                    Haptics.selection()
                    dismiss()
                }
            }.padding(20)
        }
        .background(TavoPalette.ambientCanvasGradient.ignoresSafeArea())
        .preferredColorScheme(.dark).tint(TavoPalette.champagne)
        .presentationDetents([.height(480), .large]).presentationDragIndicator(.visible)
    }
}

struct SessionVersionSection: View {
    @EnvironmentObject private var store: TavernStore
    let session: ChatSession
    @State private var changing: CharacterCard?
    @State private var gallery: GallerySelection?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("角色与版本").font(.caption.weight(.medium)).foregroundColor(TavoPalette.textTertiary).padding(.leading, 8)
            VelvetCard(padding: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(session.characterIds, id: \.self) { id in
                        if let root = store.character(for: id) { row(root) }
                    }
                }
            }
        }
        .sheet(item: $changing) { root in
            let slot = session.lockedSlot(for: root)
            let target = slot == root.activeSlotID ? root.slotIDs.first { $0 != slot } ?? root.id : root.activeSlotID
            VersionComparison(root: root, slot: target, session: session)
        }
        .fullScreenCover(item: $gallery) { FullscreenImageGalleryView(selection: $0) }
    }

    private func row(_ root: CharacterCard) -> some View {
        let slot = session.lockedSlot(for: root)
        let card = root.resolvedCard(for: slot)
        let photos = store.workspace.gallery.photos(for: [root.id])
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                AvatarView(fileName: card.displayPortrait, fallbackTitle: card.displayName, size: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text(card.displayName).font(.subheadline.bold())
                    Text("本对话：\(root.label(for: slot))").foregroundColor(TavoPalette.textSecondary)
                }
                Spacer()
                if root.slotCount > 1 {
                    Button("换版本") { changing = root }.foregroundColor(TavoPalette.champagne)
                }
            }
            if root.activeSlotID != slot {
                Button { changing = root } label: {
                    HStack {
                        Circle().fill(TavoPalette.lamplight).frame(width: 6, height: 6)
                        Text("全局已切为「\(root.activeLabel)」，点此同步本对话").multilineTextAlignment(.leading)
                    }
                }.foregroundColor(TavoPalette.lamplight)
            }
            Button { gallery = GallerySelection(photos: photos, characterID: root.id) } label: {
                Label("看 TA 的美照 (\(photos.count))", systemImage: "photo.on.rectangle")
            }.disabled(photos.isEmpty).foregroundColor(TavoPalette.plumMuted)
        }.font(.caption).buttonStyle(.plain)
    }
}
