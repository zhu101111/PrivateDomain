import SwiftUI
import AVKit

struct WebSearchView: View {
    @EnvironmentObject private var store: TavernStore
    @State private var query = ""
    @State private var configID: UUID?
    @State private var model = ""
    @State private var deepSeekTools = false
    @State private var answer = ""
    @State private var status = ""
    @State private var pages: [URL] = []
    @State private var task: Task<Void, Never>?
    @State private var runID = UUID()

    private var connections: [APIConnection] {
        store.workspace.apiConnections.filter { $0.provider == .openAICompatible }
    }

    private var config: APIConnection? { connections.first { $0.id == configID } }
    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            Section {
                if connections.isEmpty {
                    Text("请先到「模型与服务」添加支持联网搜索的连接。")
                } else {
                    Picker("连接", selection: $configID) {
                        ForEach(connections) { c in Text(c.name).tag(Optional(c.id)) }
                    }
                    Toggle("DeepSeek 联网工具", isOn: $deepSeekTools)
                    TextField("模型名称", text: $model).textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("想查什么？", text: $query, axis: .vertical).lineLimit(1...6)
                }
            } footer: {
                Text(deepSeekTools ? "仅发送本次问题。需支持 deepseek_web_search，可能产生接口费用。" : "使用 HTTPS 兼容接口。需模型自带搜索能力，普通回答不代表已联网。可能产生接口费用。")
            }
            .disabled(task != nil)

            if task != nil {
                Button("停止搜索") { cancel() }
            } else if let config {
                Button("联网搜索") { search(config) }
                    .disabled(term.isEmpty || model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if !status.isEmpty {
                Text(status).font(.footnote).foregroundStyle(.secondary)
            }
            if !answer.isEmpty {
                Section("回答") { Text(verbatim: answer).textSelection(.enabled) }
            }
            if !pages.isEmpty {
                Section("来源") {
                    ForEach(pages, id: \.self) { url in
                        Link(destination: url) { Text(verbatim: url.absoluteString).lineLimit(3) }
                    }
                }
            }
        }
        .navigationTitle("联网搜索")
        .onAppear {
            if config == nil {
                configID = (connections.first { URL(string: $0.baseURL)?.host == "api.deepseek.com" } ?? connections.first)?.id
            }
        }
        .onChange(of: configID) { _ in
            guard let config else { return }
            model = config.resolvedModel(config.modelName)
            deepSeekTools = config.isOfficialDeepSeek
            answer = ""
            pages = []
            status = ""
        }
        .onDisappear { if task != nil { cancel() } }
    }

    private func cancel() {
        runID = UUID()
        task?.cancel()
        task = nil
        status = "已停止搜索"
    }

    @MainActor private func search(_ connection: APIConnection) {
        let id = UUID()
        runID = id
        answer = ""
        pages = []
        status = "正在连接…"
        task = Task { @MainActor in
            defer { if runID == id { task = nil } }
            do {
                let request = try StudioResearch.request(connection, model: model.trimmingCharacters(in: .whitespacesAndNewlines), prompt: term, deepSeekTools: deepSeekTools)
                let data = try await StudioStream.read(request) { update in
                    if runID == id { status = update }
                }
                guard runID == id else { return }
                let (text, result, _) = try StudioResearch.unpack(data)
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw StudioResearch.Failure.format
                }
                answer = text
                pages = result.pages
                status = result.evidence
            } catch {
                if runID == id { status = error.localizedDescription }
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
