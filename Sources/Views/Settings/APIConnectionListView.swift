import SwiftUI

struct APIConnectionListView: View {
    @EnvironmentObject private var store: TavernStore
    @State private var editingConnection: APIConnection?

    var body: some View {
        List {
            Section("快捷添加常见平台") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        quickTemplateButton(name: "OpenRouter", provider: .openAICompatible, url: "https://openrouter.ai/api/v1", model: "anthropic/claude-3.7-sonnet")
                        quickTemplateButton(name: "DeepSeek", provider: .openAICompatible, url: "https://api.deepseek.com/v1", model: "deepseek-chat")
                        quickTemplateButton(name: "Claude 原生", provider: .anthropicClaude, url: "https://api.anthropic.com/v1", model: "claude-3-7-sonnet-latest")
                        quickTemplateButton(name: "Gemini 原生", provider: .googleGemini, url: "https://generativelanguage.googleapis.com/v1beta", model: "gemini-2.5-flash")
                        quickTemplateButton(name: "本地 Ollama", provider: .openAICompatible, url: "http://192.168.1.2:11434/v1", model: "qwen2.5:14b")
                    }
                    .padding(.vertical, 4)
                }
            }

            Section("已保存的连接（\(store.workspace.apiConnections.count)）") {
                ForEach(store.workspace.apiConnections) { conn in
                    let isActive = store.workspace.activeConnectionId == conn.id
                    Button {
                        editingConnection = conn
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(conn.name)
                                        .font(.headline)
                                        .foregroundColor(.primary)
                                    if isActive {
                                        Text("当前默认")
                                            .font(.caption2.weight(.bold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.accentColor.opacity(0.18))
                                            .foregroundColor(.accentColor)
                                            .clipShape(Capsule())
                                    }
                                }
                                Text("\(conn.provider.shortLabel) · \(conn.modelName)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Text(conn.apiKey.isEmpty ? "尚未填写 API Key" : "已配置密钥 · \(conn.baseURL)")
                                    .font(.caption2)
                                    .foregroundColor(conn.apiKey.isEmpty ? .orange : .secondary)
                                    .lineLimit(1)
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
                            store.scheduleSave()
                            Haptics.selection()
                        } label: {
                            Label("设为默认", systemImage: "checkmark.circle")
                        }
                        .tint(.accentColor)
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
        .navigationTitle("API 连接")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    editingConnection = APIConnection(name: "自定义接口")
                } label: {
                    Image(systemName: "plus.circle.fill")
                }
            }
        }
        .sheet(item: $editingConnection) { conn in
            APIConnectionEditorSheet(connection: conn)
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
                .background(Color.accentColor.opacity(0.15))
                .foregroundColor(.accentColor)
                .clipShape(Capsule())
        }
        .buttonStyle(ScalePressButtonStyle())
    }
}

private struct APIConnectionEditorSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss

    @State var connection: APIConnection
    @State private var isFetchingModels: Bool = false
    @State private var isTesting: Bool = false
    @State private var statusText: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("基本连接信息") {
                    TextField("连接名称（例如：主力中转 / DeepSeek）", text: $connection.name)
                    Picker("接口协议", selection: $connection.provider) {
                        ForEach(APIProviderType.allCases, id: \.self) { p in
                            Text(p.displayTitle).tag(p)
                        }
                    }
                    .onChange(of: connection.provider) { newProv in
                        if connection.baseURL.isEmpty {
                            connection.baseURL = newProv.defaultBaseURL
                        }
                    }

                    TextField("接口地址 (Base URL)", text: $connection.baseURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    SecureField("API Key（本地加密环境保存，本地模型可留空）", text: $connection.apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section("模型选择") {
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
                            Text(isFetchingModels ? "正在拉取模型列表…" : "从服务器自动拉取可用模型")
                        }
                    }
                    .disabled(isFetchingModels)

                    if !connection.availableModels.isEmpty {
                        Picker("快速选择已拉取模型", selection: $connection.modelName) {
                            ForEach(connection.availableModels, id: \.self) { model in
                                Text(model).tag(model)
                            }
                        }
                    }
                }

                Section("能力与测活") {
                    Toggle("支持多模态图片识别 (Vision)", isOn: $connection.supportsVision)
                    Toggle("保存后设为全局默认连接", isOn: $connection.isDefault)

                    Button {
                        isTesting = true
                        statusText = ""
                        Task {
                            do {
                                statusText = try await LLMClient.testConnection(connection)
                                Haptics.success()
                            } catch {
                                statusText = "测试失败：\(error.localizedDescription)"
                                Haptics.error()
                            }
                            isTesting = false
                        }
                    } label: {
                        HStack {
                            if isTesting { ProgressView().padding(.trailing, 6) }
                            Text(isTesting ? "正在测试连通性…" : "发送测试请求验证连接")
                        }
                    }
                    .disabled(isTesting)

                    if !statusText.isEmpty {
                        Text(statusText)
                            .font(.caption)
                            .foregroundColor(statusText.contains("失败") ? .red : .green)
                    }
                }
            }
            .navigationTitle("配置 API 连接")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        store.upsertConnection(connection)
                        store.showToast("已保存连接「\(connection.name)」")
                        dismiss()
                    }
                    .disabled(connection.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || connection.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
