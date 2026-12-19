import SwiftUI

struct MediaSettingsList: View {
    @EnvironmentObject private var store: TavernStore
    let kind: MediaKind
    let query: String
    @Binding var editing: MediaEndpoint?
    @State private var removing: MediaEndpoint?

    private var items: [MediaEndpoint] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.workspace.mediaServices.items(kind).filter {
            term.isEmpty || $0.name.localizedCaseInsensitiveContains(term) || $0.model.localizedCaseInsensitiveContains(term)
        }
    }

    var body: some View {
        Section {
            ForEach(items) { endpoint in
                let selected = store.workspace.mediaServices.selected(kind)?.id == endpoint.id
                Button { editing = endpoint } label: {
                    HStack(spacing: 12) {
                        GradientIconBadge(systemName: kind.icon, colors: kind == .speech
                                          ? [Color(hex: "#158B84"), Color(hex: "#1370A4")]
                                          : [Color(hex: "#8660D3"), Color(hex: "#BE5687")], size: 38)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(endpoint.name).font(.headline).foregroundColor(.primary)
                            Text(endpoint.activeModel.isEmpty ? (URL(string: endpoint.url)?.host ?? "自定义接口") : endpoint.activeModel)
                                .font(.caption).foregroundColor(.secondary).lineLimit(1)
                        }
                        Spacer()
                        if selected {
                            Text("默认").font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Color.accentColor.opacity(0.12), in: Capsule())
                        }
                        Image(systemName: "chevron.right").font(.caption).foregroundColor(.secondary)
                    }
                }
                .swipeActions(edge: .leading) {
                    Button("设为默认") {
                        store.workspace.mediaServices.save(endpoint, asDefault: true)
                        store.scheduleSave()
                    }.tint(.teal)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button("删除", role: .destructive) { removing = endpoint }
                }
            }
            if items.isEmpty {
                Text(query.isEmpty ? "从下方模板添加第一个\(kind.title)接口。" : "未找到匹配的接口。")
                    .foregroundColor(.secondary).font(.subheadline)
            }
        } header: {
            Text("\(kind.title) API（\(items.count)）")
        } footer: {
            Text(kind == .speech ? "长按角色回复，选择「朗读回复」。可为每个角色记住不同音色。"
                 : "长按回复或点聊天输入框旁的「＋」生图。预览后可加入输入框，或保存到角色剧情素材。")
        }
        .confirmationDialog("删除「\(removing?.name ?? "")」及其设置？",
                            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { item in
            Button("删除接口", role: .destructive) {
                store.workspace.mediaServices.delete(item)
                store.scheduleSave()
            }
        }

        Section("从模板新建") {
            ForEach(MediaTemplate.allCases) { template in
                Button { editing = template.make(kind) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: template == .custom ? "slider.horizontal.3" : (template == .local ? "desktopcomputer" : "network"))
                            .frame(width: 26)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(template.title(kind)).foregroundColor(.primary)
                            Text(template.detail(kind)).font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Image(systemName: "plus.circle")
                    }
                    .padding(.vertical, 3)
                }
            }
        }
    }
}

struct MediaEndpointEditor: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    @State private var endpoint: MediaEndpoint
    @State private var makeDefault = false
    @State private var sample: String
    @State private var advanced: Bool
    @State private var validationError: String?
    @StateObject private var job = MediaRun()
    let onSaved: ((MediaEndpoint) -> Void)?

    init(_ endpoint: MediaEndpoint, onSaved: ((MediaEndpoint) -> Void)? = nil) {
        _endpoint = State(initialValue: endpoint)
        _advanced = State(initialValue: endpoint.url.isEmpty)
        _sample = State(initialValue: endpoint.kind.sample)
        self.onSaved = onSaved
    }

    private var isDefault: Bool {
        let current = store.workspace.mediaServices.selected(endpoint.kind)
        return current == nil || current?.id == endpoint.id
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("接口名称", text: $endpoint.name)
                    if endpoint.isGeminiImage {
                        if let url = endpoint.geminiImageURL {
                            Text((url.host ?? "") + url.path)
                                .font(.subheadline).foregroundColor(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text("请选择 Gemini 生图模型，或关闭原生协议以修改接口地址。")
                                .font(.subheadline).foregroundColor(.orange)
                        }
                    } else {
                        TextField("完整接口地址", text: $endpoint.url, axis: .vertical)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                    if !endpoint.isGeminiImage, let target = endpoint.suggestedImageURL {
                        Button {
                            endpoint.url = target.absoluteString
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "wand.and.stars")
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("补全生图地址").font(.subheadline.weight(.semibold))
                                    Text("OpenAI 兼容 · /v1/images/generations")
                                        .font(.caption).foregroundColor(.secondary)
                                }
                            }
                            .padding(.vertical, 3)
                        }
                        .disabled(job.busy)
                        .accessibilityHint("仅修改上方地址，不会发起请求")
                    }
                    SecureField("API Key（无鉴权时留空）", text: $endpoint.key)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    if endpoint.kind == .image {
                        ImageModelRow(endpoint: endpoint) { endpoint = $0 }
                            .disabled(job.busy)
                    } else if endpoint.usesModel {
                        parameter("模型", "模型 ID", $endpoint.model)
                    }
                    if endpoint.kind == .speech && endpoint.usesVoice {
                        parameter("默认音色", "名称、ID 或服务端路径", $endpoint.voice)
                    } else if endpoint.kind == .image && endpoint.usesSize && !endpoint.isGeminiImage {
                        parameter("图片尺寸", "1024x1024", $endpoint.size)
                    }
                    if !isDefault { Toggle("设为默认\(endpoint.kind.title)接口", isOn: $makeDefault) }
                } header: {
                    Label("\(endpoint.kind.title)服务", systemImage: endpoint.kind.icon)
                } footer: {
                    if endpoint.url.hasPrefix("http://") {
                        Text("HTTP 未加密。连接本地服务时，请把示例 IP 改成电脑的局域网地址。")
                    } else if endpoint.isGeminiImage {
                        Text("沿用密钥和请求头，自动组装 Gemini 请求并提取图片。关闭后恢复原地址和参数。")
                    } else {
                        Text("使用完整地址，不自动追加路径。请按服务商要求填写模型和参数。")
                    }
                }
                if endpoint.isGeminiImage {
                    DisclosureGroup("自定义请求头") {
                        code("请求头 · JSON", $endpoint.headers, height: 68)
                        hint("沿用原接口的鉴权方式。用 {{key}} 引用密钥。")
                    }
                } else {
                    customRequest
                }
                if let validationError { Text(validationError).foregroundColor(.red).font(.footnote) }
                Section(endpoint.kind == .speech ? "试听文本" : "测试提示词") {
                    TextField("输入内容", text: $sample, axis: .vertical).lineLimit(2...5)
                }
                MediaRunSection(job: job, service: endpoint, text: sample, testing: true)
            }
            .scrollContentBackground(.hidden)
            .background(TavoPalette.surfaceDark.ignoresSafeArea())
            .navigationTitle("\(endpoint.kind.title) API")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(TavoPalette.surfaceDark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) { Button("保存", action: save).fontWeight(.semibold) }
            }
            .onChange(of: endpoint) { _ in validationError = nil; job.clear() }
            .onChange(of: endpoint.url) { _ in endpoint.imageModels = [] }
            .onChange(of: endpoint.key) { _ in endpoint.imageModels = [] }
            .onChange(of: endpoint.headers) { _ in endpoint.imageModels = [] }
            .onChange(of: sample) { _ in job.clear() }
            .onDisappear { job.clear() }
        }
    }

    private var customRequest: some View {
        Section {
            DisclosureGroup("自定义请求与返回", isExpanded: $advanced) {
                Picker("请求方法", selection: $endpoint.method) {
                    ForEach(MediaEndpoint.Method.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                code("请求头 · JSON", $endpoint.headers, height: 68)
                hint("用 {{key}} 引用密钥。未填写密钥时，含此变量的请求头会省略。")
                code(endpoint.method == .get ? "查询参数 · JSON" : "请求体 · JSON", $endpoint.parameters, height: 168)
                hint(endpoint.kind == .speech
                     ? "正文 {{text}}，音色 {{voice}}，模型 {{model}}。音色和模型也可写进地址路径。"
                     : "提示词 {{prompt}}，尺寸 {{size}}，模型 {{model}}。变量请放在 JSON 字符串里。")
                TextField("返回字段路径（留空自动识别）", text: $endpoint.responsePath)
                    .font(.system(.subheadline, design: .monospaced))
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                hint("支持直接返回文件，或从 JSON 提取 Base64、完整链接。例如 data[0].url 或 result.audio。")
                TextField("异步任务查询地址（可选）", text: $endpoint.pollURL, axis: .vertical)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                if !endpoint.pollURL.isEmpty {
                    parameter("任务 ID 字段", "id", $endpoint.taskIDPath)
                    parameter("状态字段", "status", $endpoint.statusPath)
                }
                hint("同步接口留空。异步接口填写同一服务的完整 GET 地址，用 {{id}} 代入任务编号。返回字段填最终图片或音频所在的路径。")
            }
        }
    }

    private func parameter(_ title: String, _ placeholder: String, _ value: Binding<String>) -> some View {
        HStack {
            Text(title).fixedSize()
            TextField(placeholder, text: value).multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
        }
    }

    private func code(_ title: String, _ value: Binding<String>, height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.medium))
            TextEditor(text: value).frame(height: height)
                .font(.system(.footnote, design: .monospaced))
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .scrollContentBackground(.hidden).padding(4)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.caption).foregroundColor(.secondary)
    }

    private func save() {
        var item = endpoint
        item.name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        item.url = item.url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !item.name.isEmpty else { validationError = "请填写接口名称。"; return }
        do {
            _ = try MediaClient.request(item, input: item.kind.sample)
            store.workspace.mediaServices.save(item, asDefault: makeDefault)
            store.scheduleSave(immediately: true)
            onSaved?(item)
            dismiss()
        } catch {
            validationError = error.localizedDescription
        }
    }
}
