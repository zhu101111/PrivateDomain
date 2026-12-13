import SwiftUI
import PhotosUI
import AVKit
import UniformTypeIdentifiers

@MainActor enum StudioPresence {
    static var open = false
    static let arrival = Notification.Name("studio.arrival")
}

struct StudioView: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    var applyAvatar: ((Data) -> Void)? = nil
    @StateObject private var link = StudioLocal()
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
    @State private var book = StudioNotebook()
    @State private var advice = ""
    @State private var stage = ""
    @State private var latest = ""
    @State private var started = Date()
    @State private var lastEvent = Date()
    @State private var liveLog: [String] = []
    @State private var writing = false
    @State private var continueSearch = false
    @State private var approve = false
    @State private var approveForce = false
    @State private var runID = UUID()
    @State private var notice = ""
    @State private var requesting = false
    @State private var task: Task<Void,Never>?
    @State private var assets: [URL] = []
    @State private var usingImage = true
    @State private var resumed = false
    @State private var savingDraft = false

    private var connections: [APIConnection] {
        store.workspace.apiConnections.filter { $0.provider == .openAICompatible }
    }
    private var config: APIConnection? { connections.first { $0.id == configID } }
    private var searchName: String { book.summary?.name ?? (draft.name.isEmpty ? query : draft.name) }
    private var pageList: [URL] { book.sources.isEmpty ? draft.pages : book.sources.map(\.url) }
    private var imageList: [URL] { book.images.isEmpty ? draft.images : book.images }
    var body: some View {
        NavigationStack {
            Form {
                localMedia
                selection
                if applyAvatar == nil {
                    investigation
                    if busy || !book.status.isEmpty || book.rounds > 0 { researchPanel }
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
                StudioPresence.open = true
                if !resumed {
                    resumed = true
                    Task {
                        if applyAvatar == nil, let saved = await Task.detached(operation: { StudioSnapshot.load() }).value {
                            query = saved.query; draft = saved.draft; avatar = saved.avatar
                            book = saved.notebook ?? StudioNotebook()
                            if let id = saved.connection, connections.contains(where: { $0.id == id }) { configID = id }
                            let tmp = FileManager.default.temporaryDirectory
                            assets = saved.media.compactMap { name in
                                guard StudioBridge.file(name) else { return nil }
                                let u = tmp.appendingPathComponent(name)
                                return FileManager.default.fileExists(atPath: u.path) ? u : nil
                            }
                            picked = assets
                            if assets.count != saved.media.count { notice = "部分临时素材已被系统清理，请从最近素材重新选取" }
                        }
                        link.refresh()
                    }
                }
            }
            .onDisappear {
                task?.cancel(); StudioPresence.open = false
                if applyAvatar == nil { StudioSnapshot.clear() }
                for url in picked { try? FileManager.default.removeItem(at: url) }
            }
            .onReceive(NotificationCenter.default.publisher(for: StudioPresence.arrival)) { _ in link.refresh() }
            .fileImporter(isPresented: $link.choose, allowedContentTypes: [.folder]) { result in
                if case .success(let folder) = result { link.refresh(folder) }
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
                Button("开始检索") { investigate(resume: continueSearch) }
            } message: {
                Text("本次最多 5 轮检索和 5 次核对，可能多次发送关键词和 \(usingImage ? frames.count : 0) 张参考图到 \(URL(string: config?.baseURL ?? "")?.host ?? "")，可能产生 API 费用。核对后先展示摘要，不会直接写卡。")
            }
        }
    }
    private func visitBox(_ url: URL? = nil) {
        guard !savingDraft else { return }
        if applyAvatar != nil { link.ask(url); return }
        let saved = StudioSnapshot(draft: draft, query: query, avatar: avatar,
                                   connection: configID, media: assets.map(\.lastPathComponent), notebook: book)
        savingDraft = true
        Task {
            defer { savingDraft = false }
            do {
                try await Task.detached { try saved.write() }.value
                if StudioPresence.open { link.ask(url) }
            } catch { link.status = "无法暂存草稿，请检查可用空间" }
        }
    }
    private var localMedia: some View {
        Section {
            Button { visitBox() } label: {
                Label("打开媒体魔盒选素材", systemImage: "photo.on.rectangle.angled")
            }
            if !link.linked {
                Text("首次打开魔盒后，选择「我的 iPhone → 媒体魔盒 → 角色制卡」，以后自动取回。").font(.caption)
            }
            Button(link.linked ? "重新授权素材文件夹" : "首次选择角色制卡文件夹") { link.choose = true }
            if !link.status.isEmpty { Text(link.status).font(.caption) }
            if link.loading { ProgressView("正在读取本机素材…") }
            if !link.items.isEmpty {
                DisclosureGroup("最近带回的素材 · \(link.items.count)") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 122))]) {
                        ForEach(link.items) { item in
                            Button { link.fetch(item.name) } label: { StudioTile(item: item) }
                                .buttonStyle(.plain).disabled(link.loading || busy)
                        }
                    }
                }
            }
        } header: { Text("本机联动") }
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
            TextField("角色名、作品或图片线索", text: $query, axis: .vertical).disabled(busy)
            if connections.isEmpty {
                Text("请先在模型与服务添加 DeepSeek 的 OpenAI 兼容连接。").font(.caption)
            } else {
                Picker("制卡连接", selection: $configID) {
                    ForEach(connections) { c in Text(c.name).tag(Optional(c.id)) }
                }
                .disabled(busy)
                TextField("支持联网的模型 ID", text: $model).autocorrectionDisabled().textInputAutocapitalization(.never)
                    .disabled(busy)
                if busy {
                    ProgressView(stage)
                    Button(writing ? "取消写卡" : "暂停并保留资料") { pause() }
                } else {
                    Button(book.rounds == 0 ? "开始联网调查" : "按上方线索重新调查") { continueSearch = false; requesting = true }
                        .disabled(config == nil || model.isEmpty || (query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (!usingImage || frames.isEmpty)))
                }
            }
            Picker("找图站点", selection: $site) {
                ForEach(StudioSites.names, id: \.self) { Text($0) }
            }
            if let url = StudioSites.search(site, searchName) {
                Link("本机搜索「\(searchName)」", destination: url)
                Group { Button("让魔盒在 \(site) 搜索") { visitBox(url) } }
            }
        } header: { Text("识别与检索") }
    }
    private var sources: some View {
        Section {
            if !draft.name.isEmpty && book.accepted { Text(draft.evidence).font(.footnote) }
            if !imageList.isEmpty {
                ForEach(Array(imageList.enumerated()), id: \.offset) { index,u in
                    HStack {
                        Link("图片 \(index+1) · \(u.host ?? "")", destination: u)
                        Spacer()
                        Group { Button("魔盒下载") { visitBox(u) }.buttonStyle(.borderless) }
                    }
                }
            }
            if !pageList.isEmpty {
                DisclosureGroup("参考网页 · \(pageList.count)") {
                    ForEach(pageList, id: \.self) { u in
                        Link(u.absoluteString, destination: u).lineLimit(2)
                        Group { Button("发送网页给魔盒") { visitBox(u) } }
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
            if !book.accepted && !draft.name.isEmpty && (busy || !book.status.isEmpty) {
                Text("这是之前的草稿，未应用本次调查。").font(.caption)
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
        if busy { pause() }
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

    private var researchPanel: some View {
        Section {
            if busy {
                TimelineView(.periodic(from: started, by: 1)) { tick in
                    let elapsed = max(0, Int(tick.date.timeIntervalSince(started)))
                    let idle = max(0, Int(tick.date.timeIntervalSince(lastEvent)))
                    VStack(alignment: .leading, spacing: 6) {
                        Text(latest.isEmpty ? "请求已发出，等待接口返回" : latest)
                        Text("已用 \(elapsed) 秒 · 距上次反馈 \(idle) 秒").monospacedDigit().font(.caption)
                        if idle >= 20 { Text("暂未收到新数据。可暂停保留结果，或继续等待。").font(.caption).foregroundColor(.orange) }
                    }
                }
            } else { Text(book.status).font(.subheadline.bold()) }
            Text("已完成 \(book.rounds) 轮 · \(book.sources.count) 条来源 · \(book.images.count) 张候选图").font(.caption)
            if busy, let recent = liveLog.last, recent != latest {
                Text(recent).font(.footnote).foregroundColor(.secondary)
            }
            if !book.history.isEmpty || !liveLog.isEmpty {
                DisclosureGroup("查看检索记录") {
                    ForEach(Array((book.history + liveLog).enumerated()), id: \.offset) { _,line in
                        Text(line).font(.footnote).textSelection(.enabled)
                    }
                }
            }
            if let s = book.summary {
                if !s.name.isEmpty { Text("\(s.name) · \(s.work)").font(.headline) }
                Text(s.facts).textSelection(.enabled)
                if !s.doubts.isEmpty { Text("尚待确认 · \(s.doubts)").foregroundColor(.orange) }
                if !s.next.isEmpty && !book.ready { Text("建议补查 · \(s.next)").font(.footnote) }
                if !s.question.isEmpty {
                    Text(s.question).font(.headline)
                    ForEach(Array(s.options.prefix(5).enumerated()), id: \.offset) { _,option in
                        Button(option) { advice = option; resumePrompt() }.disabled(busy)
                    }
                }
            }
            if !book.sources.isEmpty {
                DisclosureGroup("核对编号和网页摘要") {
                    ForEach(Array(book.sources.enumerated()), id: \.offset) { index,source in
                        VStack(alignment: .leading, spacing: 4) {
                            Link("[\(index+1)] \(source.url.host ?? "") · 第 \(source.round) 轮", destination: source.url)
                            Text(source.excerpt).font(.caption).textSelection(.enabled)
                        }
                    }
                }
            }
            if !writing {
                if let last = book.advice.last { Text("上次补充 · \(last)").font(.caption) }
                TextField("告诉我版本、纠错或希望重点查什么", text: $advice, axis: .vertical).lineLimit(1...5)
                Button(busy ? "暂停本轮并按建议追查" : "继续查证 / 提交建议") { resumePrompt() }
                    .disabled(config == nil || model.isEmpty || (busy && advice.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                if !busy && book.ready && book.query == query {
                    Button("确认这份摘要，生成角色卡") { approve = true }
                        .disabled(config == nil || model.isEmpty || !advice.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .alert("确认人物和作品无误？", isPresented: $approve) {
                            Button("返回核对", role: .cancel) {}
                            Button("生成草稿") { investigate(resume: true, compose: true) }
                        } message: { Text("将向 \(URL(string: config?.baseURL ?? "")?.host ?? "") 提交摘要和建议，调用一次模型。生成成功后替换下方草稿。") }
                    if !advice.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("建议栏有未提交内容，请先点击「继续查证 / 提交建议」或清空建议栏。").font(.caption).foregroundColor(.secondary)
                    }
                } else {
                    if !busy && book.query != query {
                        Text("线索已变化，请按新线索重新调查，或将修正写入建议栏。").font(.caption)
                    }
                    if !busy && (book.summary != nil || !book.sources.isEmpty || !book.notes.isEmpty || book.rounds > 0) {
                        Button("按当前资料直接生成草稿") { approveForce = true }
                            .disabled(config == nil || model.isEmpty)
                            .alert("按当前资料直接生成草稿？", isPresented: $approveForce) {
                                Button("继续核对", role: .cancel) {}
                                Button("直接生成") { investigate(resume: true, compose: true, force: true) }
                            } message: { Text("当前资料尚未完全通过交叉核对，将基于已收集的来源与摘要直接起草角色卡，未证实部分会保留在说明中。") }
                    }
                }
            }
        } header: { Text("调查进度与资料摘要") }
    }

    private func pause() {
        runID = UUID()
        task?.cancel()
        busy = false; writing = false
        book.status = "已暂停，已完成的资料仍保留"
        for line in liveLog { book.record(line) }
        liveLog = []
    }
    private func resumePrompt() {
        if busy { pause() }
        continueSearch = true; requesting = true
    }
    private func investigate(resume: Bool, compose: Bool = false, force: Bool = false) {
        guard let config, !busy else { return }
        let token = UUID()
        runID = token
        let references = usingImage ? frames : []
        let chosenModel = model
        if !resume {
            book = StudioNotebook(query: query, requireImage: query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !references.isEmpty)
        }
        if resume && !compose && book.query != query {
            book.advice.append("线索更正为：" + query)
            book.query = query
        }
        if !compose || force {
            let hint = advice.trimmingCharacters(in: .whitespacesAndNewlines)
            if !hint.isEmpty {
                if let question = book.summary?.question, !question.isEmpty { book.advice.append("\(question) → \(hint)") }
                else { book.advice.append(hint) }
            }
            advice = ""
        }
        busy = true; writing = compose; notice = ""; latest = ""; liveLog = []
        started = Date(); lastEvent = started
        stage = compose ? "按确认的摘要生成角色卡" : "准备检索"
        let initial = book
        task = Task { @MainActor in
            defer {
                if token == runID {
                    for line in liveLog { book.record(line) }
                    liveLog = []; busy = false; writing = false
                }
            }
            let send: StudioInvestigator.Transport = { req in
                try Task.checkCancellation()
                return try await StudioStream.read(req) { update in
                    guard token == runID else { return }
                    latest = update; lastEvent = Date()
                    if !update.hasPrefix("模型正在") && !update.hasPrefix("正在整理") {
                        liveLog = Array((liveLog + [update]).suffix(40))
                    }
                }
            }
            do {
                if compose {
                    let result = try await StudioInvestigator.compose(initial, config: config, model: chosenModel, force: force, send: send)
                    guard token == runID else { return }
                    draft = result; book.accepted = true; book.status = "已生成草稿，请在下方编辑保存"
                } else {
                    let result = try await StudioInvestigator.research(initial, config: config, model: chosenModel, images: references, send: send) { snapshot, step in
                        guard token == runID else { return }
                        book = snapshot; stage = step; lastEvent = Date(); latest = ""
                    }
                    guard token == runID else { return }
                    book = result
                }
            } catch {
                if token == runID { book.status = "已停止 · " + error.localizedDescription }
            }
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
