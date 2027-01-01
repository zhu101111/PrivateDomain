import SwiftUI

extension TavernStore {
    func addScene(_ data: Data, sessionID: UUID, target: SceneTarget) throws {
        guard let s = workspace.sessions.firstIndex(where: { $0.id == sessionID }),
              let m = workspace.sessions[s].messages.firstIndex(where: target.matches),
              streamingMessageIDs[sessionID] != target.messageID else {
            throw MediaFailure("原消息已更改，请先保存到角色素材。")
        }
        guard !data.isEmpty,
              let name = storage.saveMedia(data, preferredExtension: GalleryMediaService.fileExtension(data)) else {
            throw MediaFailure("插图保存失败，请检查可用空间。")
        }
        workspace.sessions[s].messages[m].sceneArt[String(target.candidate), default: []].insert(name, at: 0)
        scheduleSave(immediately: true)
    }

    func removeScene(_ name: String, sessionID: UUID, target: SceneTarget) {
        guard let s = workspace.sessions.firstIndex(where: { $0.id == sessionID }),
              let m = workspace.sessions[s].messages.firstIndex(where: target.matches) else { return }
        workspace.sessions[s].messages[m].sceneArt[String(target.candidate)]?.removeAll { $0 == name }
        scheduleSave(immediately: true)
    }

    func saveIllustration(_ data: Data, for characterID: UUID, prompt: String = "") async throws {
        guard character(for: characterID) != nil else { throw MediaFailure("找不到该角色，请重新选择。") }
        await fillGalleryMetadata()
        let hashes = Set(workspace.gallery.items.compactMap(\.contentHash))
        guard var photo = try await GalleryMediaService.shared.save(data, compact: false, excluding: hashes, storage: storage) else {
            throw MediaFailure("美图库已有此图。请在角色绑定页调整用途或绑定。")
        }
        guard character(for: characterID) != nil else { throw MediaFailure("找不到该角色，请重新选择。") }
        photo.title = "剧情插图"
        photo.note = prompt
        photo.boundCharacterIds = [characterID]
        photo.source = .generated
        photo.useAsSceneArt = true
        guard insertGalleryPhoto(photo) else { throw MediaFailure("美图库已有此图。") }
        scheduleSave(immediately: true)
    }

}

struct ChatMediaSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let sessionID: UUID
    let draft: MediaDraft
    let attach: ((Data) -> Void)?
    @StateObject private var job = MediaRun()
    @State private var selectedID: UUID?
    @State private var characterID: UUID?
    @State private var content: String
    @State private var voice: String?
    @State private var editing: MediaEndpoint?
    @State private var savedTo: Set<UUID> = []
    @State private var inserted = false
    @State private var saving = false

    init(sessionID: UUID, draft: MediaDraft, attach: ((Data) -> Void)?) {
        self.sessionID = sessionID
        self.draft = draft
        self.attach = attach
        _content = State(initialValue: draft.text)
        _characterID = State(initialValue: draft.characterID)
    }

    private var characters: [CharacterCard] {
        guard let session = store.workspace.sessions.first(where: { $0.id == sessionID }) else { return [] }
        return store.characters(for: session)
    }

    private var character: CharacterCard? {
        characters.first { $0.id == characterID } ?? characters.first
    }

    private var service: MediaEndpoint? {
        store.workspace.mediaServices.selected(draft.kind, preferred: selectedID)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let service {
                    servicePicker(service)
                    if draft.kind == .speech && service.usesVoice { voiceSettings(service) }
                    Section {
                        TextField(draft.kind == .speech ? "要朗读的文字" : "描述画面、人物、光线和风格",
                                  text: $content, axis: .vertical)
                            .lineLimit(4...10)
                    } header: {
                        HStack {
                            Text(draft.kind == .speech ? "朗读文本" : "画面提示词")
                            Spacer()
                            Text("\(content.count) 字").monospacedDigit()
                        }
                    } footer: {
                        if draft.kind == .image {
                            Text(draft.target == nil ? "预览满意后，可保存到角色素材或添加到输入框。"
                                 : "可自由修改画面描述。配图跟随当前消息和候选，仅供阅读，不发给聊天模型。")
                        }
                    }
                    MediaRunSection(job: job, service: resolved(service), text: content)
                    if let data = job.image { imageActions(data) }
                } else {
                    Section {
                        Label("先添加一个\(draft.kind.title)接口", systemImage: draft.kind.icon).font(.headline)
                        Text("配置完成后会回到这里，已选文字会保留。").font(.subheadline).foregroundColor(.secondary)
                    }
                    MediaSettingsList(kind: draft.kind, query: "", editing: $editing)
                }
            }
            .scrollContentBackground(.hidden)
            .background(TavoPalette.surfaceDark.ignoresSafeArea())
            .navigationTitle(draft.kind == .speech ? "朗读回复" : "生成剧情插图")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(TavoPalette.surfaceDark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("关闭") { dismiss() } }
                if service != nil {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Menu {
                            if let service {
                                Button("编辑当前接口") { job.clear(); editing = service }
                            }
                            ForEach(MediaTemplate.allCases) { template in
                                Button("新建 · " + template.title(draft.kind)) {
                                    job.clear()
                                    editing = template.make(draft.kind)
                                }
                            }
                        } label: {
                            Image(systemName: "slider.horizontal.3").accessibilityLabel("管理接口")
                        }
                    }
                }
            }
            .sheet(item: $editing) { endpoint in
                MediaEndpointEditor(endpoint) { saved in
                    selectedID = saved.id
                    voice = nil
                }
            }
            .onChange(of: job.busy) { busy in if busy { savedTo = []; inserted = false } }
            .onChange(of: content) { _ in
                if draft.kind == .speech { job.clear() }
            }
            .onDisappear { job.clear() }
        }
    }

    private func servicePicker(_ service: MediaEndpoint) -> some View {
        Section {
            Picker("使用接口", selection: Binding(get: { service.id }, set: { id in
                job.clear()
                voice = nil
                selectedID = id
            })) {
                ForEach(store.workspace.mediaServices.items(draft.kind)) { item in
                    Text(item.name).tag(item.id)
                }
            }
            .disabled(job.busy)
            if service.kind == .image {
                ImageModelRow(endpoint: service) { updated in
                    store.workspace.mediaServices.save(updated)
                    store.scheduleSave(immediately: true)
                }
                .disabled(job.busy)
            }
        } footer: {
            Text([URL(string: service.url)?.host, service.kind == .speech && service.usesModel ? service.model : nil]
                .compactMap { $0 }.joined(separator: " · "))
        }
    }

    private func resolved(_ endpoint: MediaEndpoint) -> MediaEndpoint {
        var copy = endpoint
        if endpoint.kind == .speech {
            let value = voice?.trimmingCharacters(in: .whitespacesAndNewlines)
            copy.voice = value.map { $0.isEmpty ? endpoint.voice : $0 } ?? endpoint.voice(for: character?.id)
        }
        return copy
    }

    @ViewBuilder private func characterPicker(_ card: CharacterCard) -> some View {
        if characters.count > 1 {
            Picker("角色", selection: Binding(get: { card.id }, set: { id in
                if draft.kind == .speech { job.clear(); voice = nil }
                characterID = id
            })) {
                ForEach(characters) { Text($0.displayName).tag($0.id) }
            }
        } else {
            LabeledContent("角色", value: card.displayName)
        }
    }

    private func voiceSettings(_ endpoint: MediaEndpoint) -> some View {
        Section {
            if let card = character { characterPicker(card) }
            VStack(alignment: .leading, spacing: 6) {
                Text("音色")
                    .font(.caption.weight(.medium))
                    .foregroundColor(TavoPalette.textSecondary)
                TextField(endpoint.voice.isEmpty ? "音色 ID 或路径" : endpoint.voice,
                          text: Binding(get: { voice ?? endpoint.voice(for: character?.id) }, set: { job.clear(); voice = $0 }))
                    .font(.system(.subheadline, design: .monospaced))
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .padding(.vertical, 2)
            if let card = character {
                let changed = resolved(endpoint).voice != endpoint.voice(for: card.id)
                let custom = endpoint.characterVoices[card.id.uuidString] != nil
                if changed || custom {
                    Button(changed ? "记住此角色音色" : "恢复接口默认音色") {
                        if !changed { job.clear() }
                        var updated = endpoint
                        updated.setVoice(changed ? resolved(endpoint).voice : "", for: card.id)
                        store.workspace.mediaServices.save(updated)
                        store.scheduleSave(immediately: true)
                        voice = nil
                    }
                }
            }
        } footer: {
            Text("按服务商要求填写音色名称或 ID。GPT-SoVITS 填服务端的参考音频路径。音色按角色和接口分别保存。")
        }
        .disabled(job.busy)
    }

    private func imageActions(_ data: Data) -> some View {
        Section("使用图片") {
            if let target = draft.target {
                Button {
                    do {
                        try store.addScene(data, sessionID: sessionID, target: target)
                        inserted = true
                        Haptics.selection()
                    } catch { job.error = error.localizedDescription }
                } label: {
                    Label(inserted ? "已放在这条剧情下方" : "插入剧情 · 不发给聊天模型",
                          systemImage: inserted ? "checkmark.circle.fill" : "photo.artframe")
                }
                .disabled(inserted)
                Text(MediaDraft.visibleText(target.content)).lineLimit(2).font(.caption).foregroundColor(.secondary)
            }
            if let card = character {
                characterPicker(card)
                let saved = savedTo.contains(card.id)
                Button {
                    saving = true
                    Task {
                        defer { saving = false }
                        do {
                            try await store.saveIllustration(data, for: card.id, prompt: job.imagePrompt)
                            savedTo.insert(card.id)
                            Haptics.selection()
                        } catch { job.error = error.localizedDescription }
                    }
                } label: {
                    Label(saved ? "已存到「\(card.displayName)」的剧情素材" : "保存到角色剧情素材",
                          systemImage: saved ? "checkmark.circle.fill" : "photo.stack")
                }
                .disabled(saved || saving)
            }
            if let attach {
                Button {
                    Task {
                        do {
                            let jpeg = try await Task.detached { try MediaClient.imageData(data) }.value
                            attach(jpeg)
                            dismiss()
                        } catch { job.error = error.localizedDescription }
                    }
                } label: {
                    Label("作为待发图片添加到输入框", systemImage: "plus.bubble")
                }
            }
        }
    }
}

struct SceneIllustration: View {
    @EnvironmentObject private var store: TavernStore
    let file: String
    let count: Int
    let open: () -> Void
    let remove: () -> Void
    @State private var image: UIImage?
    @State private var loaded = false
    @State private var confirming = false

    var body: some View {
        VStack(spacing: 6) {
            if let image {
                Button(action: open) {
                    Image(uiImage: image).resizable().scaledToFit()
                        .frame(maxHeight: 288)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("查看剧情插图")
            } else if loaded {
                Text("找不到原图，可尝试恢复含媒体的备份。").font(.caption)
            } else {
                ProgressView().frame(height: 110)
            }
            HStack {
                Button(action: open) {
                    Label(count > 1 ? "查看 \(count) 张插图" : "查看原图", systemImage: "arrow.up.left.and.arrow.down.right")
                }
                Spacer()
                Button { confirming = true } label: { Label("移除", systemImage: "minus.circle") }
            }
            .buttonStyle(.plain).font(.caption).foregroundColor(.secondary)
        }
        .confirmationDialog("从这条剧情移除当前插图？", isPresented: $confirming, titleVisibility: .visible) {
            Button("移除插图", role: .destructive, action: remove)
        }
        .task(id: file) {
            guard let url = store.storage.mediaURL(for: file), url.lastPathComponent == file else {
                loaded = true
                return
            }
            let preview = await Task.detached(priority: .utility) { StudioItem.image(url, size: 1080) }.value
            guard !Task.isCancelled else { return }
            image = preview
            loaded = true
        }
    }
}
