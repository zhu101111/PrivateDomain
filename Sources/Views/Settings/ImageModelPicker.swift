import SwiftUI

/// Both the endpoint editor and the scene composer use this row, including legacy custom templates.
struct ImageModelRow: View {
    let endpoint: MediaEndpoint
    let save: (MediaEndpoint) -> Void
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            HStack(spacing: 10) {
                Text("生图模型").foregroundColor(.primary).fixedSize()
                Spacer(minLength: 0)
                Text(endpoint.activeModel.isEmpty ? "拉取或填写模型" : endpoint.activeModel)
                    .font(.subheadline).multilineTextAlignment(.trailing)
                    .lineLimit(2).truncationMode(.middle)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
            }
            .contentShape(Rectangle())
        }
        .accessibilityHint("从服务器拉取、搜索或手动填写生图模型")
        .sheet(isPresented: $showing) {
            ImageModelPicker(endpoint: endpoint, save: save)
        }
        if endpoint.isGeminiImage || endpoint.geminiImageURL != nil {
            Toggle(isOn: Binding(get: { endpoint.isGeminiImage }, set: { enabled in
                var updated = endpoint
                updated.useGeminiImage = enabled
                save(updated)
            })) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Gemini 原生协议")
                    Text(endpoint.isGeminiImage ? "非流式 · generateContent" : "密钥分组要求 Gemini 协议时开启")
                        .font(.caption).foregroundColor(.secondary)
                }
                .padding(.vertical, 2)
            }
            .tint(Color(hex: "#158B84"))
        }
    }
}

struct ImageModelPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: MediaEndpoint
    @State private var search = ""
    @State private var imageOnly = true
    @State private var loading = false
    @State private var error: String?
    @State private var revision = 0
    @State private var showAddress = false
    let fetch: (URLRequest) async throws -> Data
    let save: (MediaEndpoint) -> Void

    init(endpoint: MediaEndpoint, fetch: @escaping (URLRequest) async throws -> Data = MediaClient.download,
         save: @escaping (MediaEndpoint) -> Void) {
        _draft = State(initialValue: endpoint)
        self.fetch = fetch
        self.save = save
    }

    private var term: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var candidates: [ImageModelOption] { draft.imageModels.filter(\.likelyImage) }
    private var matches: [ImageModelOption] {
        if !term.isEmpty { return draft.imageModels.filter { $0.id.localizedCaseInsensitiveContains(term) } }
        return imageOnly && !candidates.isEmpty ? candidates : draft.imageModels
    }
    private var destination: String {
        guard let url = try? MediaClient.imageModelsRequest(draft).url else { return "自动识别列表地址" }
        return (url.host ?? "") + url.path
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                        TextField("搜索全部模型或输入完整 ID", text: $search)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        if !search.isEmpty {
                            Button { search = "" } label: {
                                Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                            }.buttonStyle(.plain).accessibilityLabel("清除")
                        }
                    }
                    if !term.isEmpty {
                        Button { select(term) } label: {
                            Label("使用输入的 ID「\(term)」", systemImage: "keyboard").lineLimit(2)
                        }
                    } else if !draft.activeModel.isEmpty {
                        LabeledContent("已选", value: draft.activeModel)
                            .font(.subheadline).lineLimit(2)
                    }
                    if !draft.usesModel && !draft.isGeminiImage {
                        Button("使用接口原设置") { select("") }
                    }
                } footer: {
                    Text(explanation)
                }

                Section {
                    Button { revision += 1 } label: {
                        HStack {
                            Label(loading ? "正在拉取模型…" : "从服务器拉取模型", systemImage: "arrow.clockwise")
                            Spacer()
                            if loading { ProgressView() }
                        }
                    }.disabled(loading)
                    DisclosureGroup(isExpanded: $showAddress) {
                        TextField("完整模型列表地址（留空自动识别）", text: $draft.modelListURL, axis: .vertical)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .onChange(of: draft.modelListURL) { _ in
                                draft.imageModels = []
                                error = nil
                            }
                        Text("须与生图接口同源。修改后点上方按钮重新拉取。")
                            .font(.caption).foregroundColor(.secondary)
                    } label: {
                        Text(destination).font(.footnote).foregroundColor(.secondary).lineLimit(2)
                    }
                    .disabled(loading)
                } footer: {
                    if let error { Text(error).foregroundColor(.orange) }
                }
                results
            }
            .navigationTitle("选择生图模型")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { save(draft); dismiss() }
                        .disabled(!term.isEmpty)
                }
            }
            .task(id: revision) { await refresh() }
        }
    }

    @ViewBuilder private var results: some View {
        if !draft.imageModels.isEmpty {
            Section {
                if term.isEmpty && !candidates.isEmpty && candidates.count < draft.imageModels.count {
                    Picker("模型筛选", selection: $imageOnly) {
                        Text("可能支持生图 \(candidates.count)").tag(true)
                        Text("全部 \(draft.imageModels.count)").tag(false)
                    }.pickerStyle(.segmented)
                }
                ForEach(matches) { option in
                    Button { select(option.id) } label: {
                        HStack(spacing: 10) {
                            Text(option.id).foregroundColor(.primary).multilineTextAlignment(.leading)
                            Spacer()
                            if option.id == draft.activeModel {
                                Image(systemName: "checkmark.circle.fill")
                            }
                        }
                        .padding(.vertical, 3)
                    }
                }
                if matches.isEmpty { Text("没有找到匹配项，可直接使用输入的 ID。").foregroundColor(.secondary) }
            } header: {
                Text(error == nil ? "服务器模型" : "上次保存的模型")
            } footer: {
                Text("部分服务未标注模型用途。筛选参考名称和服务端标签，实际生图权限以服务商为准。")
            }
        }
    }

    private var explanation: String {
        if draft.isGeminiImage { return "模型 ID 用于 Gemini 原生生图地址。要使用其他协议，请先关闭「Gemini 原生协议」。" }
        if draft.usesModel { return "选中的 ID 会替换模板中的 {{model}}。选择后会记住此接口的模型。" }
        if draft.isWebUI { return "选择的 checkpoint 只用于本次生图请求，不修改 SD WebUI 的全局设置。" }
        return "选择后会写入 model 参数。若服务使用其他字段，请把 {{model}} 放进对应的请求参数。"
    }

    private func select(_ id: String) {
        draft.chooseImageModel(id)
        save(draft)
        dismiss()
    }

    private func refresh() async {
        guard !draft.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            error = "请先填写生图接口地址，或直接输入模型 ID。"
            return
        }
        loading = true
        error = nil
        defer { loading = false }
        do {
            let list = try await MediaClient.fetchImageModels(draft, fetch: fetch)
            try Task.checkCancellation()
            draft.imageModels = list
        } catch {
            if !Task.isCancelled {
                self.error = (error as? MediaFailure)?.errorDescription ?? "拉取失败，请检查网络或手动输入模型 ID。"
            }
        }
    }
}
