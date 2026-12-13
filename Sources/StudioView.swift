import SwiftUI
import PhotosUI
import AVKit
import MultipeerConnectivity

struct StudioView: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    var applyAvatar: ((Data) -> Void)? = nil
    @StateObject private var link = StudioLink(host: false)
    @State private var networking = false
    @State private var code = ""
    @State private var query = ""
    @State private var site = "Pixiv"
    @State private var photo: PhotosPickerItem?
    @State private var selected: URL?
    @State private var picked: [URL] = []
    @State private var frames: [Data] = []
    @State private var avatar: Data?
    @State private var parsed: ParsedCharacterImport?
    @State private var draft = StudioResearch()
    @State private var configID: UUID?
    @AppStorage("studio.model") private var model = "deepseek-flash"
    @State private var busy = false
    @State private var notice = ""
    @State private var requesting = false
    @State private var task: Task<Void,Never>?
    @State private var assets: [URL] = []
    @State private var usingImage = true

    private var connections: [APIConnection] {
        store.workspace.apiConnections.filter { $0.provider == .openAICompatible }
    }
    private var config: APIConnection? { connections.first { $0.id == configID } }
    private var searchName: String { draft.name.isEmpty ? query : draft.name }
    var body: some View {
        NavigationStack {
            Form {
                pairing
                selection
                if applyAvatar == nil {
                    investigation
                    sources
                    result
                }
                if !notice.isEmpty { Section { Text(notice).font(.callout).textSelection(.enabled) } }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(applyAvatar == nil ? "联网制卡" : "魔盒选头像")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
            .onAppear {
                if configID == nil {
                    configID = (connections.first { URL(string: $0.baseURL)?.host == "api.deepseek.com" } ?? connections.first)?.id
                }
                if applyAvatar != nil { networking = true; link.start() }
            }
            .onDisappear {
                task?.cancel(); link.stop()
                for url in picked { try? FileManager.default.removeItem(at: url) }
            }
            .onChange(of: link.received) { url in
                guard let url else { return }
                link.received = nil
                Task { await select(url) }
            }
            .onChange(of: photo) { p in
                guard let p else { return }
                photo = nil
                Task {
                    do {
                        guard let data = try await p.loadTransferable(type: Data.self), data.count <= 96 * 1024 * 1024 else { throw StudioResearch.Failure.format }
                        let ext = PNGChunkCodec.isPNG(data) ? "png" : "jpg"
                        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
                        try await Task.detached { try data.write(to: url) }.value
                        await select(url)
                    } catch { notice = "无法读取这张图片" }
                }
            }
            .alert("发送给模型并联网检索？", isPresented: $requesting) {
                Button("取消", role: .cancel) {}
                Button("开始制卡") { investigate() }
            } message: {
                Text("将发送关键词和 \(usingImage ? frames.count : 0) 张压缩图片到 \(URL(string: config?.baseURL ?? "")?.host ?? "")，可能产生 API 费用。新结果会替换下方草稿。")
            }
        }
    }
    private var pairing: some View {
        Section {
            if !networking {
                Button { networking = true; link.start() } label: {
                    Label("连接媒体魔盒", systemImage: "antenna.radiowaves.left.and.right")
                }
            } else {
                Text(link.status).font(.subheadline)
                if !link.ready {
                    TextField("魔盒上的六位配对码", text: $code).keyboardType(.numberPad)
                    ForEach(link.peers, id: \.self) { peer in
                        Button("连接 \(peer.displayName)") { link.invite(peer, code: code) }.disabled(code.count != 6)
                    }
                } else {
                    if let progress = link.progress { ProgressView(progress) }
                    if link.pending != nil { Text("正在接收…") }
                    if !link.items.isEmpty {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 122))]) {
                            ForEach(link.items) { item in
                                Button { link.fetch(item) } label: { StudioTile(item: item) }
                                    .buttonStyle(.plain).disabled(link.pending != nil || busy)
                            }
                        }
                    }
                }
                Button("断开连接") { link.stop(); networking = false; code = "" }
            }
        } header: { Text("局域网素材") }
    }
    private var selection: some View {
        Section {
            PhotosPicker(selection: $photo, matching: .images, preferredItemEncoding: .current) {
                Label("从本机相册选图", systemImage: "photo")
            }.disabled(busy)
            if let first = frames.first, let ui = UIImage(data: first) {
                Image(uiImage: ui).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 220)
                Button("用作角色头像") {
                    if let applyAvatar { applyAvatar(first); dismiss() } else { avatar = first; notice = "已设为草稿头像" }
                }
                if applyAvatar == nil, let u = selected {
                    Button(assets.contains(u) ? "从角色素材移除" : "附加为剧情素材") {
                        if assets.contains(u) { assets.removeAll { $0 == u } }
                        else { assets.append(u) }
                    }
                    Text("已附加 \(assets.count) 项 · 保存后可从聊天加号查看").font(.caption)
                    Toggle("制卡时附带 \(frames.count) 张参考图", isOn: $usingImage)
                }
            }
            if let card = parsed, applyAvatar == nil {
                Button("导入完整角色卡「\(card.character.name)」") {
                    store.importStudioCharacter(card)
                    dismiss()
                }
            }
        } header: { Text("参考素材") }
    }
    private var investigation: some View {
        Section {
            TextField("角色名、作品或图片线索", text: $query, axis: .vertical)
            if connections.isEmpty {
                Text("请先在模型与服务添加 DeepSeek 的 OpenAI 兼容连接。").font(.caption)
            } else {
                Picker("制卡连接", selection: $configID) {
                    ForEach(connections) { c in Text(c.name).tag(Optional(c.id)) }
                }
                TextField("支持联网的模型 ID", text: $model).autocorrectionDisabled().textInputAutocapitalization(.never)
                if busy {
                    ProgressView("正在核对资料和起草角色…")
                    Button("取消生成") { task?.cancel() }
                } else {
                    Button("DeepSeek 联网制卡") { requesting = true }
                        .disabled(config == nil || model.isEmpty || (query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (!usingImage || frames.isEmpty)))
                }
            }
            Picker("找图站点", selection: $site) {
                ForEach(StudioSites.names, id: \.self) { Text($0) }
            }
            if let url = StudioSites.search(site, searchName) {
                Link("本机搜索「\(searchName)」", destination: url)
                if link.ready { Button("让魔盒在 \(site) 搜索") { link.ask(url) } }
            }
        } header: { Text("识别与检索") }
    }
    private var sources: some View {
        Section {
            if !draft.name.isEmpty { Text(draft.evidence).font(.footnote) }
            if !draft.images.isEmpty {
                ForEach(Array(draft.images.enumerated()), id: \.offset) { index,u in
                    HStack {
                        Link("图片 \(index+1) · \(u.host ?? "")", destination: u)
                        Spacer()
                        if link.ready { Button("魔盒下载") { link.ask(u) }.buttonStyle(.borderless) }
                    }
                }
            }
            if !draft.pages.isEmpty {
                DisclosureGroup("参考网页 · \(draft.pages.count)") {
                    ForEach(draft.pages, id: \.self) { u in
                        Link(u.absoluteString, destination: u).lineLimit(2)
                        if link.ready { Button("发送网页给魔盒") { link.ask(u) } }
                    }
                }
            }
        }
    }
    private var result: some View {
        Section {
            if let avatar, let ui = UIImage(data: avatar) {
                Image(uiImage: ui).resizable().scaledToFill().frame(width: 72,height: 72).clipShape(Circle())
            }
            TextField("角色名", text: $draft.name)
            TextField("背景与外观", text: $draft.description, axis: .vertical)
            TextField("性格", text: $draft.personality, axis: .vertical)
            TextField("情景", text: $draft.scenario, axis: .vertical)
            TextField("开场白", text: $draft.greeting, axis: .vertical)
            TextField("示例对话", text: $draft.examples, axis: .vertical)
            TextField("资料核实与创作说明", text: $draft.notes, axis: .vertical)
            Button("保存为新角色") { save() }.disabled(busy || draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } header: { Text("角色草稿") }
    }

    @MainActor private func select(_ url: URL) async {
        picked.append(url); selected = nil; parsed = nil; frames = []
        notice = ""
        let ext = url.pathExtension.lowercased()
        do {
            if ["json","png"].contains(ext) {
                parsed = await Task.detached { () -> ParsedCharacterImport? in
                    if let data = try? Data(contentsOf: url), let payload = try? TavernFormatParser.parseFile(data: data, fileName: url.lastPathComponent),
                       case .character(let card) = payload { return card }
                    return nil
                }.value
                if ext == "json" {
                    if parsed == nil { notice = "文件不是可导入的角色卡" }
                    return
                }
            }
            if ["mp4","mov","m4v"].contains(ext) {
                let duration = try await AVURLAsset(url: url).load(.duration).seconds
                guard duration.isFinite, duration > 0 else { throw StudioResearch.Failure.format }
                for part in [0.12,0.50,0.85] {
                    if let frame = try? await StudioItem.frame(url, at: part*duration, size: 1280),
                       let data = frame.jpegData(compressionQuality: 0.83) { frames.append(data) }
                }
            } else if let jpg = await Task.detached(operation: { StudioItem.image(url, size: 1536)?.jpegData(compressionQuality: 0.86) }).value {
                frames = [jpg]
            }
            guard !frames.isEmpty else { throw StudioResearch.Failure.format }
            selected = url
            if avatar == nil { avatar = frames.first }
        } catch { notice = "素材无法解码，请更换图片或视频" }
    }

    private func investigate() {
        guard let config else { return }
        busy = true; notice = ""
        task = Task { @MainActor in
            defer { busy = false }
            do {
                let req = try StudioResearch.request(config, model: model, query: query, frames: usingImage ? frames : [])
                let result = try await StudioResearch.run(req)
                try Task.checkCancellation()
                draft = result
            } catch { notice = Task.isCancelled ? "生成已取消" : error.localizedDescription }
        }
    }

    private func save() {
        var card = CharacterCard(name: draft.name, sourceSpec: .v3, sourceFormat: "custom")
        card.description = draft.description; card.personality = draft.personality
        card.scenario = draft.scenario; card.firstMessage = draft.greeting; card.messageExample = draft.examples
        card.creatorNotes = ([draft.notes] + draft.pages.map(\.absoluteString)).joined(separator: "\n")
        let folder = store.storage.mediaDirectory
        do {
            for (n,url) in assets.enumerated() {
                let ext = url.pathExtension.lowercased()
                let file = UUID().uuidString + "." + ext
                try FileManager.default.copyItem(at: url, to: folder.appendingPathComponent(file))
                let video = ["mp4","mov","m4v"].contains(ext)
                card.assets.append(CharacterAssetReference(type: video ? "video" : "image", name: "剧情素材 \(n+1)", ext: ext, localFileName: file))
            }
            store.upsertCharacter(card, avatarData: avatar); store.showToast("已保存「\(card.name)」"); dismiss()
        } catch {
            for a in card.assets { try? FileManager.default.removeItem(at: folder.appendingPathComponent(a.localFileName)) }
            notice = "无法保存素材，请检查剩余空间"
        }
    }
}

struct StudioGallery: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: TavernStore
    let cards: [CharacterCard]
    let attach: (Data) -> Void
    var body: some View {
        NavigationStack {
            List {
                ForEach(cards) { card in
                    Section(card.displayName) {
                        ForEach(card.assets) { asset in
                            if let url = store.storage.mediaURL(for: asset.localFileName), asset.localFileName == url.lastPathComponent {
                                if ["mov","m4v","mp4"].contains(asset.ext.lowercased()) {
                                    VideoPlayer(player: AVPlayer(url: url)).frame(height: 240)
                                } else if let img = StudioItem.image(url, size: 960) {
                                    Image(uiImage: img).resizable().scaledToFit()
                                    Button("添加到输入框") {
                                        if let data = img.jpegData(compressionQuality: 0.85) { attach(data); dismiss() }
                                    }
                                }
                            }
                        }
                    }
                }
            }.navigationTitle("角色素材").toolbar { Button("关闭") { dismiss() } }
        }
    }
}
