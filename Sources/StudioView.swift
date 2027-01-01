import SwiftUI
import AVKit

struct WebSearchView: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var writing: Bool
    @State private var chat: StudioConversation
    @State private var loaded = false
    @State private var history = false
    @State private var settings = false
    @State private var presets = false
    @State private var card: CharacterCard?
    @State private var task: Task<Void, Never>?
    @State private var started = Date()

    init(mode: StudioMode = .search) {
        _chat = State(initialValue: StudioConversation(mode: mode))
    }

    private var connections: [APIConnection] {
        store.workspace.apiConnections.filter { $0.provider == .openAICompatible }
    }
    private var config: APIConnection? { connections.first(where: chat.options.matches) }
    private var preset: StudioPreset? { store.workspace.studio.presets.first { $0.id == chat.options.presetID } }
    private var term: String { chat.draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var ready: Bool {
        loaded && config != nil && !term.isEmpty && !chat.options.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ZStack(alignment: .leading) {
            VStack(spacing: 0) {
                header
                if chat.turns.isEmpty { welcome } else { transcript.id(chat.id) }
                composer
            }
            .accessibilityHidden(history)
            .background(TavoPalette.surfaceDark.ignoresSafeArea())
            .disabled(!loaded)
            if history {
                Color.black.opacity(0.52).ignoresSafeArea().onTapGesture { showHistory(false) }
                GeometryReader { geo in
                    StudioHistory(current: chat.id, open: open, create: newChat, close: { showHistory(false) },
                                  remove: remove, rename: rename)
                        .frame(width: min(geo.size.width * 0.86, 360))
                        .frame(maxHeight: .infinity, alignment: .top)
                        .background {
                            ZStack {
                                Rectangle().fill(.ultraThinMaterial)
                                TavoPalette.drawerDark.opacity(0.84)
                            }
                            .ignoresSafeArea()
                        }
                        .overlay(alignment: .trailing) {
                            Rectangle().fill(Color.white.opacity(0.14)).frame(width: 0.6).ignoresSafeArea()
                        }
                        .shadow(color: .black.opacity(0.42), radius: 24, x: 8, y: 0)
                }.transition(.move(edge: .leading))
            }
        }
        .foregroundStyle(TavoPalette.textPrimary)
        .tint(TavoPalette.champagne)
        .preferredColorScheme(.dark)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { restore() }
        .onChange(of: store.isLoaded) { _ in restore() }
        .sheet(isPresented: $settings, onDismiss: { persist() }) { serviceSettings }
        .sheet(isPresented: $presets, onDismiss: { persist() }) {
            StudioPresets(selection: $chat.options.presetID)
        }
        .sheet(item: $card) { draft in CharacterEditorView(existingCard: draft) }
        .onChange(of: phase) { value in
            if value != .active { persist(immediately: true) }
        }
        .onDisappear {
            if task != nil { stop() }
            persist(immediately: true)
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Button { showHistory(true) } label: {
                Image(systemName: "sidebar.left").frame(width: 44, height: 44)
            }.accessibilityLabel("历史对话").disabled(task != nil)
            Button { settings = true } label: {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(verbatim: chat.turns.isEmpty ? chat.mode.title : chat.title)
                            .font(.headline).lineLimit(1)
                        Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                    }
                    Text(config == nil ? "选择连接" : chat.options.model)
                        .font(.caption).foregroundColor(TavoPalette.textSecondary).lineLimit(1)
                }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }.padding(.horizontal, 8).accessibilityHint("打开模型与联网设置").disabled(task != nil)
            Button { newChat(chat.mode) } label: {
                Image(systemName: "square.and.pencil").frame(width: 44, height: 44)
            }.accessibilityLabel("新对话").disabled(task != nil)
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.body.weight(.medium)).frame(width: 44, height: 44)
            }.accessibilityLabel("关闭")
        }
        .font(.title3).buttonStyle(ScalePressButtonStyle()).padding(.horizontal, 9).padding(.vertical, 7)
    }

    private var welcome: some View {
        VStack(spacing: 18) {
            Spacer()
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [TavoPalette.champagne.opacity(0.18), .clear],
                            center: .center,
                            startRadius: 4,
                            endRadius: 58
                        )
                    )
                    .frame(width: 112, height: 112)
                Image(systemName: chat.mode.icon).font(.system(size: 42, weight: .light))
                    .foregroundStyle(TavoPalette.brandTextGradient)
            }
            Text(chat.mode == .card ? "想制作谁的角色卡？" : "今天想了解什么？").font(.title2.bold())
            if connections.isEmpty {
                Text("请先到「模型与服务」添加连接。").foregroundStyle(TavoPalette.textSecondary)
            } else if chat.mode == .card && !writing {
                VStack(spacing: 10) {
                    starter("查找原作设定", icon: "books.vertical", text: "请核对原作设定，标出资料来源，为这个角色制作一张卡。\n作品和角色名：")
                    starter("创作原创角色", icon: "pencil.and.outline", text: "请和我一起设计原创角色，先讨论背景和动机。\n我的想法是")
                }.frame(maxWidth: 310).padding(.top, 8)
            }
            Spacer()
        }.padding(.horizontal, 20).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func starter(_ label: String, icon: String, text: String) -> some View {
        Button {
            chat.draft = text
            writing = true
        } label: {
            VelvetCard(padding: 15, cornerRadius: 18) {
                HStack(spacing: 12) {
                    Image(systemName: icon).frame(width: 22).foregroundColor(TavoPalette.champagne)
                    Text(label).foregroundColor(TavoPalette.textPrimary)
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.caption.weight(.semibold)).foregroundColor(TavoPalette.textTertiary)
                }
                .font(.subheadline.weight(.medium))
            }
        }.buttonStyle(ScalePressButtonStyle(scale: 0.97))
    }

    private var transcript: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 30) {
                    ForEach(chat.turns) { turn in
                        SearchExchange(turn: turn, busy: turn.id == chat.turns.last?.id && task != nil,
                                       started: started, canEdit: task == nil,
                                       retry: { chat.draft = turn.question; writing = true },
                                       makeCard: { card = StudioCardDraft.make(from: turn.answer) })
                            .id(turn.id)
                    }
                }.padding(.horizontal, 19).padding(.vertical, 14)
                    .frame(maxWidth: 760).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .onAppear {
                if let id = chat.turns.last?.id { reader.scrollTo(id, anchor: .bottom) }
            }
            .onChange(of: chat.turns.count) { _ in
                if let id = chat.turns.last?.id { reader.scrollTo(id, anchor: .top) }
            }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 13) {
            if config == nil || chat.options.model.isEmpty {
                Button("选择模型与连接") { settings = true }.foregroundColor(TavoPalette.champagne)
            }
            TextField("", text: $chat.draft,
                      prompt: Text(chat.turns.isEmpty ? (chat.mode == .card ? "描述角色，或输入作品和角色名" : "输入问题，搜索资料") : "继续追问…")
                        .foregroundColor(TavoPalette.textSecondary.opacity(0.85)),
                      axis: .vertical)
                .focused($writing).lineLimit(1...6).padding(.horizontal, 6)
                .foregroundColor(TavoPalette.textPrimary)
            HStack(spacing: 8) {
                Button {
                    chat.options.deepSeekTools.toggle()
                    Haptics.selection()
                    persist()
                } label: {
                    chip("联网", icon: "globe", active: chat.options.deepSeekTools)
                }.disabled(task != nil).accessibilityValue(chat.options.deepSeekTools ? "开启" : "关闭")
                Button { presets = true } label: {
                    chip(preset?.name ?? "预设", icon: "slider.horizontal.3", active: preset != nil)
                }.disabled(task != nil).accessibilityHint("选择或添加预设")
                Spacer(minLength: 0)
                Button {
                    if task != nil { stop() } else if let config { send(config) }
                } label: {
                    let activeSend = ready || task != nil
                    Image(systemName: task == nil ? "arrow.up" : "stop.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(activeSend ? TavoPalette.champagneInk : TavoPalette.textSecondary)
                        .frame(width: 38, height: 38)
                        .background {
                            if activeSend {
                                Circle().fill(TavoPalette.primaryGradient)
                            } else {
                                Circle().fill(Color.white.opacity(0.10))
                            }
                        }
                        .scaleEffect(activeSend || reduceMotion ? 1.0 : 0.94)
                        .shadow(color: activeSend ? Color(hex: "#5ECFC6").opacity(0.28) : .clear, radius: 8, x: 0, y: 2)
                        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.76), value: activeSend)
                }.disabled(task == nil && !ready).accessibilityLabel(task == nil ? "发送" : "停止生成")
            }.buttonStyle(ScalePressButtonStyle(scale: 0.94))
        }
        .padding(14)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous), tint: TavoPalette.cardDark, tintOpacity: writing ? 0.80 : 0.68, shadowRadius: writing ? 18 : 14)
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(TavoPalette.champagne.opacity(writing ? 0.38 : 0), lineWidth: 0.85)
                .allowsHitTesting(false)
        )
        .shadow(color: TavoPalette.champagne.opacity(writing ? 0.16 : 0), radius: 18, x: 0, y: 2)
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82), value: writing)
        .padding(.horizontal, 14).padding(.vertical, 10).frame(maxWidth: 760)
    }

    private func chip(_ text: String, icon: String, active: Bool) -> some View {
        Label(text, systemImage: icon).font(.subheadline.weight(active ? .semibold : .medium)).lineLimit(1)
            .foregroundColor(active ? TavoPalette.champagne : TavoPalette.textSecondary)
            .padding(.horizontal, 12).frame(minHeight: 35)
            .background(active ? TavoPalette.champagne.opacity(0.16) : Color.white.opacity(0.06), in: Capsule())
            .overlay(Capsule().strokeBorder(active ? TavoPalette.champagne.opacity(0.36) : Color.white.opacity(0.08), lineWidth: 0.65))
    }

    private var serviceSettings: some View {
        NavigationStack {
            Form {
                Section {
                    if connections.isEmpty {
                        Text("请先在「模型与服务」添加 OpenAI 兼容连接。")
                    } else {
                        Picker("连接", selection: Binding(get: { config?.id }, set: changeConnection)) {
                            if config == nil { Text("请选择").tag(UUID?.none) }
                            ForEach(connections) { c in Text(c.name).tag(Optional(c.id)) }
                        }
                        TextField("模型名称", text: $chat.options.model).textInputAutocapitalization(.never).autocorrectionDisabled()
                        Toggle("DeepSeek 联网工具", isOn: $chat.options.deepSeekTools)
                    }
                } header: { Text("模型与联网") } footer: {
                    Text("开启时接口需支持 deepseek_web_search。关闭时是否联网由服务决定。请求可能收费。")
                }
                Section {
                    Label("切换连接会新建对话，旧记录留在历史中。", systemImage: "arrow.left.arrow.right")
                    Label("每次提问都会附带设备的日期、星期、时间和时区偏移。", systemImage: "clock")
                    Label("本机保留完整对话。追问会附带本对话最近 \(chat.mode.contextLimit) 轮已完成的问答，长内容会截短。", systemImage: "bubble.left.and.bubble.right")
                }.font(.footnote).foregroundStyle(.secondary)
            }
            .navigationTitle(chat.mode.title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { settings = false } } }
        }.presentationDetents([.medium, .large])
    }

    private func restore() {
        guard !loaded, store.isLoaded else { return }
        chat = store.workspace.studio.current(chat.mode) ?? store.workspace.studio.fresh(chat.mode, connections: connections)
        loaded = true
    }

    private func persist(immediately: Bool = false) {
        guard loaded else { return }
        store.workspace.studio.save(chat, streaming: task != nil)
        store.scheduleSave(immediately: immediately)
    }

    private func changeConnection(_ id: UUID?) {
        guard let connection = connections.first(where: { $0.id == id }), !chat.options.matches(connection) else { return }
        if !chat.turns.isEmpty {
            persist()
            chat = StudioConversation(mode: chat.mode, options: chat.options)
        }
        chat.options.select(connection)
        persist()
    }

    private func showHistory(_ show: Bool) {
        writing = false
        if show { persist() }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) { history = show }
    }

    private func open(_ conversation: StudioConversation) {
        chat = conversation
        persist()
        showHistory(false)
        Haptics.selection()
    }

    private func newChat(_ mode: StudioMode) {
        persist()
        open(store.workspace.studio.fresh(mode, connections: connections))
    }

    private func remove(_ item: StudioConversation) {
        store.workspace.studio.remove(item)
        if item.id == chat.id {
            chat = store.workspace.studio.current(item.mode) ?? store.workspace.studio.fresh(item.mode, connections: connections)
        }
        store.scheduleSave(immediately: true)
    }

    private func rename(_ id: UUID, _ name: String) {
        store.workspace.studio.rename(id, to: name)
        if id == chat.id { chat.name = name.trimmingCharacters(in: .whitespacesAndNewlines) }
        store.scheduleSave()
    }

    private func stop() {
        task?.cancel()
        task = nil
        if let last = chat.turns.indices.last { chat.turns[last].status = "已停止生成" }
        persist(immediately: true)
    }

    @MainActor private func send(_ connection: APIConnection) {
        guard ready, task == nil else { return }
        let turn = SearchTurn(question: term, presetName: preset?.name)
        let history = chat.turns
        let options = chat.options
        let mode = chat.mode
        let instructions = preset?.instructions ?? ""
        let index = chat.turns.count
        chat.turns.append(turn)
        chat.updatedAt = Date()
        chat.draft = ""
        started = Date()
        writing = false
        Haptics.light()
        task = Task { @MainActor in
            defer {
                if isRunning(turn.id) {
                    task = nil
                    chat.updatedAt = Date()
                    persist(immediately: true)
                }
            }
            do {
                let data = try await LLMClient.withEndpointFallback(connection) { candidate in
                    let request = try StudioResearch.request(candidate, model: options.model, prompt: turn.question,
                                                             deepSeekTools: options.deepSeekTools, mode: mode,
                                                             instructions: instructions, after: history)
                    do {
                        return try await StudioStream.read(request, partial: { text in
                            if isRunning(turn.id) { chat.turns[index].answer = text }
                        }) { update in
                            guard isRunning(turn.id) else { return }
                            chat.turns[index].status = update
                            if !update.hasPrefix("正在整理回复"), chat.turns[index].activity.last != update {
                                chat.turns[index].activity.append(update)
                            }
                        }
                    } catch StudioResearch.Failure.http(let code) {
                        throw LLMClientError.httpError(code, StudioResearch.Failure.http(code).localizedDescription)
                    }
                }
                guard isRunning(turn.id) else { return }
                let (text, result, _) = try StudioResearch.unpack(data)
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw StudioResearch.Failure.format }
                chat.turns[index].answer = text
                chat.turns[index].pages = result.pages
                chat.turns[index].status = result.evidence
                chat.turns[index].complete = true
            } catch {
                if isRunning(turn.id) { chat.turns[index].status = error.localizedDescription }
            }
        }
        persist(immediately: true)
    }

    private func isRunning(_ id: UUID) -> Bool {
        task != nil && chat.turns.last?.id == id
    }
}

private struct SearchExchange: View {
    let turn: SearchTurn
    let busy: Bool
    let started: Date
    let canEdit: Bool
    let retry: () -> Void
    let makeCard: () -> Void

    var body: some View {
        let isCaution = turn.status.contains("未检测") || turn.status.contains("停止") || turn.status.contains("失败") || turn.status.contains("错误")
        return VStack(alignment: .leading, spacing: 15) {
            Text(verbatim: turn.question).textSelection(.enabled).padding(.horizontal, 16).padding(.vertical, 12)
                .background(TavoPalette.cardElevated.opacity(0.88), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(TavoPalette.glassSpecularRim, lineWidth: 0.6))
                .padding(.leading, 36).frame(maxWidth: .infinity, alignment: .trailing)
            HStack(spacing: 8) {
                if busy {
                    ProgressView().controlSize(.small).tint(TavoPalette.champagne)
                    LiquidShimmerText(text: turn.status, baseColor: TavoPalette.textSecondary, highlightColor: .white, font: .footnote)
                } else {
                    Image(systemName: isCaution ? "exclamationmark.triangle.fill" : "globe.asia.australia.fill")
                        .foregroundColor(isCaution ? TavoPalette.lamplight : TavoPalette.champagne)
                    Text(verbatim: turn.status)
                        .foregroundColor(isCaution ? TavoPalette.lamplight.opacity(0.92) : TavoPalette.textSecondary)
                }
                if busy { Text(started, style: .timer).monospacedDigit().fixedSize() }
                if let name = turn.presetName, !busy {
                    Spacer(minLength: 4)
                    Text(verbatim: name).lineLimit(1).foregroundColor(TavoPalette.textTertiary)
                }
            }.font(.footnote).foregroundColor(TavoPalette.textSecondary)
            if !turn.answer.isEmpty {
                answer.lineSpacing(5).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            if !turn.activity.isEmpty || !turn.pages.isEmpty {
                DisclosureGroup("搜索过程 · \(turn.pages.count) 个来源") {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(turn.activity.indices, id: \.self) { i in
                            Text(verbatim: turn.activity[i]).foregroundStyle(.secondary)
                        }
                        ForEach(turn.pages, id: \.self) { url in
                            if StudioItem.web(url.absoluteString) != nil {
                                Link(destination: url) {
                                    Label(url.host ?? url.absoluteString, systemImage: "arrow.up.right.square")
                                    Text(verbatim: url.path).lineLimit(1)
                                }
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                }.font(.subheadline).padding(.horizontal, 14).padding(.vertical, 11)
                    .background(TavoPalette.cardDark.opacity(0.84), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            if !busy {
                HStack(spacing: 18) {
                    if !turn.answer.isEmpty {
                        Button { UIPasteboard.general.string = turn.answer; Haptics.selection() } label: {
                            Image(systemName: "doc.on.doc").frame(minWidth: 36, minHeight: 36).contentShape(Rectangle())
                        }.accessibilityLabel("复制回答")
                    }
                    Button(action: retry) { Label("重新编辑", systemImage: "pencil").frame(minHeight: 36).contentShape(Rectangle()) }.disabled(!canEdit)
                    Spacer(minLength: 0)
                    if !turn.answer.isEmpty {
                        Button(action: makeCard) {
                            Label("填入角色卡", systemImage: "person.text.rectangle")
                                .font(.footnote.weight(.semibold))
                                .foregroundColor(TavoPalette.champagne)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(TavoPalette.champagne.opacity(0.14), in: Capsule())
                        }.disabled(!canEdit)
                    }
                }.font(.footnote.weight(.medium)).foregroundColor(TavoPalette.textSecondary)
                    .buttonStyle(ScalePressButtonStyle(scale: 0.95))
            }
        }
    }

    private var answer: Text {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        if turn.complete, let rendered = try? AttributedString(markdown: turn.answer, options: options) {
            return Text(rendered)
        }
        return Text(verbatim: turn.answer)
    }
}

struct StudioGallery: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: TavernStore
    let cards: [CharacterCard]
    let sessionID: UUID
    let target: SceneTarget?
    let attach: (Data) -> Void
    @State private var error: String?
    @State private var preparing = false

    var body: some View {
        let photos = store.workspace.gallery.sceneArt(for: cards.map(\.id))
        NavigationStack {
            List {
                if photos.isEmpty {
                    Text("暂无剧情图。在美图库中绑定当前角色并勾选「可作剧情图」即可。")
                }
                ForEach(photos) { photo in
                    Section {
                        GalleryImage(fileName: photo.fileName, pixels: 1080, fill: false)
                            .frame(height: 250)
                        Button("插入剧情下方（不发给模型）") {
                            guard let target else { return }
                            do {
                                try store.insertScenePhoto(photo.id, in: sessionID, target: target)
                                dismiss()
                            } catch { self.error = error.localizedDescription }
                        }.disabled(target == nil)
                        Button("添加到输入框发送") {
                            guard let url = store.storage.mediaURL(for: photo.fileName) else {
                                error = "找不到原图。"
                                return
                            }
                            preparing = true
                            Task {
                                defer { preparing = false }
                                do {
                                    let data = try await GalleryMediaService.shared.attachment(at: url)
                                    attach(data)
                                    dismiss()
                                } catch { self.error = error.localizedDescription }
                            }
                        }
                    } header: {
                        Text(cards.filter { photo.boundCharacterIds.contains($0.id) }.map(\.displayName).joined(separator: " · "))
                    }
                }
                ForEach(cards) { card in
                    ForEach(card.assets.filter(\.isVideo)) { asset in
                        if let url = store.storage.mediaURL(for: asset.localFileName) {
                            VideoPlayer(player: AVPlayer(url: url)).frame(height: 240)
                        }
                    }
                }
            }
            .disabled(preparing)
            .navigationTitle("角色剧情图")
            .toolbar { Button("关闭") { dismiss() } }
            .alert("无法使用图片", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("知道了", role: .cancel) {}
            } message: { Text(error ?? "") }
        }
    }
}
