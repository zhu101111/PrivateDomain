import SwiftUI
import AVKit

struct WebSearchView: View {
    @EnvironmentObject private var store: TavernStore
    @State private var query = ""
    @State private var configID: UUID?
    @State private var model = ""
    @State private var deepSeekTools = false
    @State private var task: Task<Void, Never>?
    @State private var runID = UUID()

    private var connections: [APIConnection] {
        store.workspace.apiConnections.filter { $0.provider == .openAICompatible }
    }

    private var config: APIConnection? { connections.first { $0.id == configID } }
    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    @State private var settings = false
    @State private var turns: [SearchTurn] = []
    @State private var started = Date()
    @FocusState private var writing: Bool
    @Environment(\.colorScheme) private var scheme
    private var blue: Color { scheme == .dark ? Color(hex: "#92AFFF") : Color(hex: "#365FCC") }
    private var panel: Color { scheme == .dark ? Color(hex: "#242630") : Color(hex: "#F3F5FA") }
    private var ready: Bool { config != nil && !term.isEmpty && !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            if turns.isEmpty {
                Spacer()
                VStack(spacing: 14) {
                    Image(systemName: "globe.asia.australia.fill").font(.system(size: 48)).foregroundStyle(blue)
                    Text("今天想了解什么？").font(.title2.weight(.semibold))
                    if connections.isEmpty {
                        Text("请先到「模型与服务」添加搜索连接。").font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        Button { settings = true } label: {
                            Label(config?.name ?? "选择模型", systemImage: "slider.horizontal.3")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
            } else {
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 28) {
                            ForEach(turns) { turn in
                                SearchExchange(turn: turn, blue: blue, panel: panel,
                                    busy: turn.id == runID && task != nil, started: started,
                                    retry: { query = turn.question; writing = true })
                                .id(turn.id)
                            }
                        }.padding(18)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: turns.count) { _ in
                        if let id = turns.last?.id { reader.scrollTo(id, anchor: .top) }
                    }
                }
            }
            composer
        }
        .background((scheme == .dark ? Color(hex: "#171821") : Color.white).ignoresSafeArea())
        .navigationTitle("联网搜索")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button { settings = true } label: { Image(systemName: "slider.horizontal.3") }.accessibilityLabel("搜索设置")
                Button { turns = []; query = "" } label: { Image(systemName: "square.and.pencil") }
                    .accessibilityLabel("新对话").disabled(task != nil)
            }
        }
        .sheet(isPresented: $settings) {
            NavigationStack {
                Form {
                    Section {
                        Picker("连接", selection: $configID) {
                            ForEach(connections) { c in Text(c.name).tag(Optional(c.id)) }
                        }
                        TextField("模型名称", text: $model).textInputAutocapitalization(.never).autocorrectionDisabled()
                        Toggle("DeepSeek 联网工具", isOn: $deepSeekTools)
                    } header: { Text("搜索服务") } footer: {
                        Text("开启后需要支持 deepseek_web_search。关闭时由模型自行决定能否联网。追问会附带本页最近三轮问答，切换服务会清空本页记录。接口可能收费。")
                    }.disabled(task != nil)
                }
                .navigationTitle("搜索设置").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { settings = false } } }
            }.presentationDetents([.medium,.large])
        }
        .onAppear {
            if config == nil { configID = (connections.first { $0.isOfficialDeepSeek } ?? connections.first)?.id }
        }
        .onChange(of: configID) { _ in
            guard let config else { return }
            model = config.resolvedModel(config.modelName)
            deepSeekTools = config.isOfficialDeepSeek
            turns = []
        }
        .onDisappear { if task != nil { cancel() } }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField(turns.isEmpty ? "输入问题，搜索资料" : "追问将附带最近三轮问答", text: $query, axis: .vertical)
                .focused($writing).lineLimit(1...6).padding(.horizontal, 5)
            HStack {
                Button { deepSeekTools.toggle() } label: {
                    Label("联网搜索", systemImage: "globe")
                        .font(.subheadline.weight(.medium)).foregroundStyle(deepSeekTools ? blue : Color.secondary)
                        .padding(.horizontal,12).padding(.vertical,8)
                        .background(blue.opacity(deepSeekTools ? 0.12 : 0), in: Capsule())
                        .overlay(Capsule().stroke((deepSeekTools ? blue : Color.secondary).opacity(0.45)))
                }.disabled(task != nil).accessibilityValue(deepSeekTools ? "开启" : "关闭")
                Spacer()
                Button {
                    if task != nil { cancel() } else if let config { search(config) }
                } label: {
                    Image(systemName: task == nil ? "arrow.up" : "stop.fill")
                        .font(.headline).foregroundStyle(.white).frame(width: 38,height: 38)
                        .background(Color(hex: "#496EDA").opacity(ready || task != nil ? 1 : 0.38), in: Circle())
                }.disabled(task == nil && !ready).accessibilityLabel(task == nil ? "发送" : "停止搜索")
            }
        }
        .padding(15).background(panel, in: RoundedRectangle(cornerRadius: 24))
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    private func cancel() {
        runID = UUID()
        task?.cancel()
        task = nil
        if !turns.isEmpty { turns[turns.count-1].status = "已停止搜索" }
    }

    @MainActor private func search(_ connection: APIConnection) {
        let id = UUID()
        runID = id
        let question = term
        let prompt = SearchTurn.prompt(question, after: turns)
        let index = turns.count
        turns.append(SearchTurn(id: id, question: question))
        started = Date()
        query = ""
        writing = false
        task = Task { @MainActor in
            defer { if runID == id { task = nil } }
            do {
                let request = try StudioResearch.request(connection, model: model.trimmingCharacters(in: .whitespacesAndNewlines), prompt: prompt, deepSeekTools: deepSeekTools)
                let data = try await StudioStream.read(request, partial: { text in
                    if runID == id { turns[index].answer = text }
                }) { update in
                    guard runID == id else { return }
                    turns[index].status = update
                    if !update.hasPrefix("正在整理回复"), turns[index].activity.last != update {
                        turns[index].activity.append(update)
                    }
                }
                guard runID == id else { return }
                let (text, result, _) = try StudioResearch.unpack(data)
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw StudioResearch.Failure.format }
                turns[index].answer = text
                turns[index].pages = result.pages
                turns[index].status = result.evidence
                turns[index].complete = true
            } catch {
                if runID == id { turns[index].status = error.localizedDescription }
            }
        }
    }
}

struct SearchTurn: Identifiable {
    static func prompt(_ question: String, after turns: [SearchTurn]) -> String {
        let history = turns.lazy.filter { $0.complete }.suffix(3).map {
            "此前问题：\($0.question.prefix(1000))\n此前回答：\($0.answer.prefix(2500))"
        }.joined(separator: "\n")
        return history.isEmpty ? question : history + "\n本次问题：" + question
    }

    let id: UUID
    let question: String
    var answer = ""
    var status = "正在连接…"
    var activity: [String] = []
    var pages: [URL] = []
    var complete = false
}

private struct SearchExchange: View {
    let turn: SearchTurn
    let blue: Color
    let panel: Color
    let busy: Bool
    let started: Date
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text(verbatim: turn.question).textSelection(.enabled).padding(13)
                .background(blue.opacity(0.13), in: RoundedRectangle(cornerRadius: 17))
                .padding(.leading, 36).frame(maxWidth: .infinity, alignment: .trailing)
            HStack(alignment: .top) {
                if busy { ProgressView().controlSize(.small) }
                else { Image(systemName: "globe.asia.australia.fill").foregroundStyle(blue) }
                Text(verbatim: turn.status)
                if busy { Text(started, style: .timer).monospacedDigit().fixedSize() }
            }.font(.footnote).foregroundStyle(.secondary)
            if !turn.activity.isEmpty || !turn.pages.isEmpty {
                DisclosureGroup("搜索过程 · \(turn.pages.count) 个来源") {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(turn.activity.indices, id: \.self) { i in
                            Text(verbatim: turn.activity[i]).foregroundStyle(.secondary)
                        }
                        ForEach(turn.pages, id: \.self) { url in
                            Link(destination: url) {
                                Label(url.host ?? url.absoluteString, systemImage: "arrow.up.right.square")
                                Text(verbatim: url.path).lineLimit(1)
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                }.font(.subheadline).tint(blue).padding(12).background(panel, in: RoundedRectangle(cornerRadius: 14))
            }
            if !turn.answer.isEmpty { Text(verbatim: turn.answer).lineSpacing(5).textSelection(.enabled) }
            if !busy {
                HStack(spacing: 24) {
                    if !turn.answer.isEmpty {
                        Button { UIPasteboard.general.string = turn.answer; Haptics.selection() } label: { Image(systemName: "doc.on.doc") }.accessibilityLabel("复制回答")
                    }
                    Button(action: retry) { Label("重新编辑", systemImage: "pencil") }
                }.font(.footnote).foregroundStyle(.secondary)
            }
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
