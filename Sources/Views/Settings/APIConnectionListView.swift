import SwiftUI

struct APIConnectionListView: View {
    @EnvironmentObject private var store: TavernStore
    @State private var searchText: String = ""
    @State private var showingCreateMenu: Bool = false
    @State private var editingConnection: APIConnection?
    @State private var editingRoute: APIRoute?
    @State private var mediaKind: MediaKind?
    @State private var editingMedia: MediaEndpoint?

    init(mediaKind: MediaKind? = nil) {
        _mediaKind = State(initialValue: mediaKind)
    }

    private var filteredConnections: [APIConnection] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return store.workspace.apiConnections }
        return store.workspace.apiConnections.filter {
            $0.name.localizedCaseInsensitiveContains(q) || $0.modelName.localizedCaseInsensitiveContains(q)
        }
    }

    @ViewBuilder private var chatSections: some View {
        Group {
            Section("快捷模板") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        quickTemplateButton(name: "OpenRouter", provider: .openAICompatible, url: "https://openrouter.ai/api/v1", model: "anthropic/claude-3.7-sonnet")
                        quickTemplateButton(name: "DeepSeek Flash", provider: .openAICompatible, url: "https://api.deepseek.com", model: "deepseek-flash")
                        quickTemplateButton(name: "DeepSeek Pro", provider: .openAICompatible, url: "https://api.deepseek.com", model: "deepseek-v4-pro")
                        quickTemplateButton(name: "自定义接口", provider: .openAICompatible, url: "", model: "")
                        quickTemplateButton(name: "Claude 原生", provider: .anthropicClaude, url: "https://api.anthropic.com/v1", model: "claude-3-7-sonnet-latest")
                        quickTemplateButton(name: "Gemini 原生", provider: .googleGemini, url: "https://generativelanguage.googleapis.com/v1beta", model: "gemini-2.5-flash")
                        quickTemplateButton(name: "本地 Ollama", provider: .openAICompatible, url: "http://192.168.1.2:11434/v1", model: "qwen2.5:14b")
                    }
                    .padding(.vertical, 4)
                }
            }

            if !store.workspace.apiRoutes.isEmpty {
                Section("智能路由（\(store.workspace.apiRoutes.count)）") {
                    ForEach(store.workspace.apiRoutes) { route in
                        let isActive = store.workspace.activeRouteId == route.id
                        Button {
                            editingRoute = route
                        } label: {
                            HStack(spacing: 12) {
                                GradientIconBadge(systemName: "arrow.triangle.branch", colors: [Color(hex: "#7C3AED"), Color(hex: "#F59E0B")], size: 36)
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(route.name)
                                            .font(.headline)
                                            .foregroundColor(.primary)
                                        if isActive {
                                            Text("默认")
                                                .font(.caption2.bold())
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Color.white.opacity(0.14))
                                                .clipShape(Capsule())
                                        }
                                    }
                                    Text("\(route.strategy.displayTitle) · \(route.connectionIds.count) 个 API · 重试 \(route.retryCount) 次")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .swipeActions(edge: .leading) {
                            Button {
                                store.workspace.activeRouteId = route.id
                                store.scheduleSave()
                                store.showToast("已设为默认智能路由")
                            } label: {
                                Label("设为默认", systemImage: "checkmark.circle")
                            }
                            .tint(Color(hex: "#7C3AED"))
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                store.deleteRoute(id: route.id)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }
            }

            Section("聊天 API（\(filteredConnections.count)）") {
                ForEach(filteredConnections) { conn in
                    let isActive = store.workspace.activeRouteId == nil && store.workspace.activeConnectionId == conn.id
                    Button {
                        editingConnection = conn
                    } label: {
                        HStack(spacing: 12) {
                            GradientIconBadge(systemName: "link", colors: [Color(hex: "#6366F1"), Color(hex: "#8B5CF6")], size: 36)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(conn.name)
                                        .font(.headline)
                                        .foregroundColor(.primary)
                                    if isActive {
                                        Text("默认")
                                            .font(.caption2.weight(.bold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.white.opacity(0.14))
                                            .clipShape(Capsule())
                                    }
                                }
                                Text("\(conn.provider.shortLabel): \(conn.modelName)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                                if conn.apiKey.isEmpty {
                                    Text("尚未填写 API Key")
                                        .font(.caption2)
                                        .foregroundColor(.orange)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .swipeActions(edge: .leading) {
                        Button {
                            store.workspace.activeConnectionId = conn.id
                            store.workspace.activeRouteId = nil
                            store.scheduleSave()
                            Haptics.selection()
                        } label: {
                            Label("设为默认", systemImage: "checkmark.circle")
                        }
                        .tint(Color(hex: "#7C3AED"))
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            store.deleteConnection(id: conn.id)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            }
        }
    }

    var body: some View {
        List {
            Picker("接口类型", selection: $mediaKind) {
                Text("聊天").tag(nil as MediaKind?)
                ForEach(MediaKind.allCases, id: \.self) { kind in
                    Text(kind.title).tag(Optional(kind))
                }
            }
            .pickerStyle(.segmented)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            if let kind = mediaKind {
                MediaSettingsList(kind: kind, query: searchText, editing: $editingMedia)
            } else {
                chatSections
            }
        }
        .scrollContentBackground(.hidden)
        .background(TavoPalette.surfaceDark.ignoresSafeArea())
        .onChange(of: mediaKind) { _ in searchText = "" }
        .searchable(text: $searchText, prompt: "搜索接口名或模型")
        .navigationTitle("模型与服务")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(TavoPalette.surfaceDark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    if let kind = mediaKind {
                        editingMedia = MediaTemplate.custom.make(kind)
                    } else {
                        showingCreateMenu = true
                    }
                    Haptics.light()
                } label: {
                    Text("+ 新建")
                        .font(.caption.weight(.bold))
                        .foregroundColor(TavoPalette.champagneInk)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 6)
                        .background(TavoPalette.primaryGradient)
                        .clipShape(Capsule())
                }
                .buttonStyle(ScalePressButtonStyle())
            }
        }
        .sheet(isPresented: $showingCreateMenu) {
            CreateAPIChoiceSheet(
                onNewAPI: {
                    showingCreateMenu = false
                    editingConnection = APIConnection(name: "API \(store.workspace.apiConnections.count + 1)")
                },
                onNewRoute: {
                    showingCreateMenu = false
                    editingRoute = APIRoute(name: "路由 \(store.workspace.apiRoutes.count + 1)")
                }
            )
            .presentationDetents([.height(250)])
        }
        .sheet(item: $editingConnection) { conn in
            APIConnectionEditorSheet(connection: conn)
        }
        .sheet(item: $editingRoute) { route in
            APIRouteEditorSheet(route: route)
        }
        .sheet(item: $editingMedia) { item in
            MediaEndpointEditor(item)
        }
    }

    private func quickTemplateButton(name: String, provider: APIProviderType, url: String, model: String) -> some View {
        Button {
            editingConnection = APIConnection(
                name: name,
                provider: provider,
                baseURL: url,
                apiKey: "",
                modelName: model,
                isDefault: true
            )
            Haptics.selection()
        } label: {
            Text("+ \(name)")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(TavoPalette.champagne.opacity(0.14))
                .foregroundColor(TavoPalette.champagneSoft)
                .clipShape(Capsule())
        }
        .buttonStyle(ScalePressButtonStyle())
    }
}

private struct CreateAPIChoiceSheet: View {
    let onNewAPI: () -> Void
    let onNewRoute: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("创建聊天 API")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.top, 10)

            Button(action: onNewAPI) {
                HStack(spacing: 12) {
                    GradientIconBadge(systemName: "plus.circle.fill", colors: [Color(hex: "#6366F1"), Color(hex: "#8B5CF6")], size: 38)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("新建聊天 API")
                            .font(.headline)
                            .foregroundColor(.primary)
                        Text("创建一个直连模型的聊天 API")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                }
                .padding(14)
                .background(TavoPalette.cardDark)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(ScalePressButtonStyle())

            Button(action: onNewRoute) {
                HStack(spacing: 12) {
                    GradientIconBadge(systemName: "arrow.triangle.branch", colors: [Color(hex: "#EC4899"), Color(hex: "#F59E0B")], size: 38)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("新建路由")
                            .font(.headline)
                            .foregroundColor(.primary)
                        Text("以轮询、故障转移等方式访问多个聊天 API")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                }
                .padding(14)
                .background(TavoPalette.cardDark)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(ScalePressButtonStyle())

            Spacer()
        }
        .padding(.horizontal, 18)
        .background(TavoPalette.drawerDark.ignoresSafeArea())
    }
}

private struct APIRouteEditorSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss

    @State var route: APIRoute

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Form {
                    Section("名称") {
                        TextField("例如：主力高可用路由", text: $route.name)
                    }

                    Section("分发策略") {
                        Picker("分发策略", selection: $route.strategy) {
                            ForEach(APIRouteStrategy.allCases, id: \.self) { s in
                                Text(s.displayTitle).tag(s)
                            }
                        }
                    }

                    Section("选项") {
                        Stepper("重试次数：\(route.retryCount)", value: $route.retryCount, in: 1...10)
                        Stepper("日志长度：\(route.logLength)", value: $route.logLength, in: 20...500, step: 20)
                    }

                    Section("勾选路由包含的聊天 API（按序生效）") {
                        if store.workspace.apiConnections.isEmpty {
                            Text("请先至少创建一个聊天 API。")
                                .foregroundColor(.secondary)
                        } else {
                            ForEach(store.workspace.apiConnections) { conn in
                                let included = route.connectionIds.contains(conn.id)
                                Toggle(isOn: Binding(
                                    get: { included },
                                    set: { on in
                                        if on {
                                            if !route.connectionIds.contains(conn.id) {
                                                route.connectionIds.append(conn.id)
                                            }
                                        } else {
                                            route.connectionIds.removeAll { $0 == conn.id }
                                        }
                                    }
                                )) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(conn.name)
                                        Text("\(conn.provider.shortLabel): \(conn.modelName)")
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }

                ChampagnePillButton(
                    title: "保存路由",
                    isDisabled: route.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || route.connectionIds.isEmpty
                ) {
                    store.upsertRoute(route)
                    store.showToast("已保存智能路由「\(route.name)」")
                    dismiss()
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 10)
            }
            .navigationTitle("编辑路由")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }
}

struct APIConnectionEditorSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss

    @State var connection: APIConnection
    @State private var isFetchingModels: Bool = false
    @State private var isTesting: Bool = false
    @State private var statusText: String = ""

    private func testConnection(completing endpoint: URL? = nil) {
        if let endpoint { connection.baseURL = endpoint.absoluteString }
        let candidate = connection
        isTesting = true
        statusText = ""
        Task {
            defer { isTesting = false }
            do {
                let result = try await LLMClient.testConnection(candidate)
                guard connection == candidate else { return }
                statusText = result
                Haptics.success()
            } catch {
                guard connection == candidate else { return }
                statusText = "测试失败：\(error.localizedDescription)"
                Haptics.error()
            }
        }
    }

    @ViewBuilder private var addressHelp: some View {
        if let suggested = connection.suggestedChatEndpoint {
            VStack(alignment: .leading, spacing: 8) {
                Label("这里填的像是基础地址", systemImage: "exclamationmark.triangle")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.orange)
                Text("完整地址模式会直接向上面的地址发送请求。若服务商给的是基础地址，可关闭此模式或补全路径。")
                    .font(.caption).foregroundStyle(.secondary)
                Button {
                    connection.baseURL = suggested.absoluteString
                    statusText = ""
                } label: {
                    Label("补全为 \(suggested.path)", systemImage: "wand.and.stars")
                        .font(.subheadline)
                }
                .buttonStyle(.borderless)
                .disabled(isTesting || isFetchingModels)
            }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Form {
                    Section("基本连接信息") {
                        TextField("连接名称（例如：DeepSeek / 反代）", text: $connection.name)
                        Picker("服务提供方 / 协议", selection: $connection.provider) {
                            ForEach(APIProviderType.allCases, id: \.self) { p in
                                Text(p.displayTitle).tag(p)
                            }
                        }
                        .onChange(of: connection.provider) { newProv in
                            if connection.baseURL.isEmpty {
                                connection.baseURL = newProv.defaultBaseURL
                            }
                        }

                        if connection.provider == .openAICompatible {
                            Toggle("使用完整请求地址", isOn: $connection.exactChatEndpoint)
                            Text(connection.exactChatEndpoint ? "按原地址发送所选 OpenAI 协议请求，非标准路径请手填模型。" : "填写基础地址，例如 https://example.org/v1，自动补齐所选 OpenAI 协议路径。")
                                .font(.caption).foregroundStyle(.secondary)
                            Picker("OpenAI 请求协议", selection: $connection.openAIProtocol) {
                                ForEach(OpenAICompatibleProtocol.allCases, id: \.self) { protocolType in
                                    Text(protocolType.displayTitle).tag(protocolType)
                                }
                            }
                            Text(connection.openAIProtocol.hint)
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        TextField(connection.provider == .openAICompatible && connection.exactChatEndpoint ? "完整请求地址" : "接口地址 (Base URL)", text: $connection.baseURL)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        addressHelp

                        SecureField("API 密钥（本地模型可留空）", text: $connection.apiKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }

                    Section("模型") {
                        TextField("模型名称 (Model ID)", text: $connection.modelName)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        Button {
                            isFetchingModels = true
                            statusText = ""
                            Task {
                                do {
                                    let models = try await LLMClient.fetchModels(connection: connection)
                                    connection.availableModels = models
                                    if let first = models.first, connection.modelName.isEmpty {
                                        connection.modelName = first
                                    }
                                    statusText = "成功拉取 \(models.count) 个可用模型"
                                    Haptics.success()
                                } catch {
                                    statusText = "拉取失败：\(error.localizedDescription)"
                                    Haptics.error()
                                }
                                isFetchingModels = false
                            }
                        } label: {
                            HStack {
                                if isFetchingModels { ProgressView().padding(.trailing, 6) }
                                Text(isFetchingModels ? "正在加载模型列表…" : "从服务器自动拉取可用模型")
                            }
                        }
                        .disabled(isFetchingModels || (connection.provider == .openAICompatible && (try? connection.modelsURL()) == nil))

                        if !connection.availableModels.isEmpty {
                            Picker("快速选择模型", selection: $connection.modelName) {
                                ForEach(connection.availableModels, id: \.self) { model in
                                    Text(model).tag(model)
                                }
                            }
                        }
                    }

                    Section("能力与测活") {
                        Toggle("支持多模态图片识别 (Vision)", isOn: $connection.supportsVision)
                        Toggle("设为全局默认 API", isOn: $connection.isDefault)

                        if let suggested = connection.suggestedChatEndpoint {
                            Button("补全地址并测试连接") {
                                testConnection(completing: suggested)
                            }
                            .disabled(isTesting || isFetchingModels)
                        }
                        Button {
                            testConnection()
                        } label: {
                            HStack {
                                if isTesting { ProgressView().padding(.trailing, 6) }
                                Text(isTesting ? "正在测试连通性…" : (connection.suggestedChatEndpoint == nil ? "发送测试请求验证连接" : "按原地址测试"))
                            }
                        }
                        .disabled(isTesting || isFetchingModels)

                        if !statusText.isEmpty {
                            Text(statusText)
                                .font(.caption)
                                .foregroundColor(statusText.contains("失败") ? .red : .green)
                        }
                    }
                }

                ChampagnePillButton(
                    title: "保存连接",
                    isDisabled: connection.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || connection.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (connection.provider == .openAICompatible && (try? connection.chatURL()) == nil)
                ) {
                    store.upsertConnection(connection)
                    store.showToast("已保存聊天 API「\(connection.name)」")
                    dismiss()
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 10)
            }
            .navigationTitle("新建 / 编辑聊天 API")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }
}
