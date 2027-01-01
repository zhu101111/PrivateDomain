import SwiftUI

struct MoreHubView: View {
    @EnvironmentObject private var store: TavernStore
    let onDismiss: () -> Void
    let onStartSession: (ChatSession) -> Void

    @State private var showingGallery = false
    @State private var showingUniversalImporter: Bool = false

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    if store.pendingFolderImportCount > 0 { DedicatedFolderCard() }
                    section("对话", tint: TavoPalette.champagne) {
                        navRow(icon: "cpu", title: "模型与服务", detail: "聊天 · 语音 · 生图") {
                            APIConnectionListView()
                        }
                        hairline
                        navRow(icon: "globe", title: "联网搜索", detail: "对话与来源") {
                            WebSearchView()
                        }
                        hairline
                        navRow(icon: "wand.and.stars", title: "新对话默认设置", detail: "") {
                            GlobalSessionDefaultsView()
                        }
                        hairline
                        navRow(icon: "paintpalette", title: "主题与样式", detail: store.resolvedTheme().name) {
                            ThemeListView()
                        }
                    }

                    section("角色与创作", tint: Color(hex: "#AEBFFA")) {
                        Button { showingGallery = true } label: {
                            HStack {
                                Label("美图库", systemImage: "photo.stack").foregroundColor(TavoPalette.champagne)
                                Spacer()
                                Text(store.workspace.gallery.summary).font(.caption).foregroundColor(TavoPalette.textSecondary)
                                Image(systemName: "chevron.right").font(.caption)
                            }.padding(16).contentShape(Rectangle())
                        }
                        .fullScreenCover(isPresented: $showingGallery) { BeautyGalleryView() }
                        hairline
                        navRow(icon: "person.crop.rectangle.stack", title: "联网制卡", detail: "预设与历史对话") {
                            WebSearchView(mode: .card)
                        }
                        hairline
                        navRow(icon: "person.2", title: "角色库", detail: "\(store.workspace.characters.count) 位") {
                            CharacterLibraryView(onStartSession: onStartSession)
                        }
                        hairline
                        navRow(icon: "person.text.rectangle", title: "用户身份", detail: store.resolvedPersona().name) {
                            PersonaListView()
                        }
                        hairline
                        navRow(icon: "slider.horizontal.3", title: "聊天预设", detail: store.resolvedPreset().name) {
                            PresetListView()
                        }
                        hairline
                        navRow(icon: "book.closed", title: "世界书", detail: "\(store.workspace.lorebooks.count) 本") {
                            LorebookListView()
                        }
                        hairline
                        navRow(icon: "chevron.left.forwardslash.chevron.right", title: "正则脚本", detail: "\(store.workspace.regexScripts.count) 条") {
                            RegexListView()
                        }
                        hairline
                        navRow(icon: "bolt", title: "快捷短语", detail: "\(store.workspace.quickPhrases.count) 条") {
                            QuickPhrasesEditorView()
                        }
                    }

                    section("数据与设置", tint: TavoPalette.lamplight) {
                        navRow(icon: "gearshape", title: "设置、备份与最近删除", detail: "") {
                            AppSettingsSubView()
                        }
                        hairline
                        navRow(icon: "terminal", title: "运行日志", detail: "\(AppLogStore.shared.snapshotEntries().count) 条") {
                            RuntimeLogConsoleView()
                        }
                        hairline
                        Button { showingUniversalImporter = true } label: {
                            row(icon: "tray.and.arrow.down", title: "从文件导入", detail: "选择文件")
                        }.buttonStyle(ScalePressButtonStyle(scale: 0.986))
                    }

                    if store.pendingFolderImportCount == 0 { DedicatedFolderCard() }
                }
                .padding(16)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .background(TavoPalette.ambientCanvasGradient.ignoresSafeArea())
            .navigationTitle("更多")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(TavoPalette.surfaceDark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(action: onDismiss) {
                        Image(systemName: "chevron.left")
                            .foregroundColor(TavoPalette.textPrimary)
                    }
                    .accessibilityLabel("返回对话")
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showingUniversalImporter = true } label: {
                        Label("导入", systemImage: "tray.and.arrow.down")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(TavoPalette.champagne)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(TavoPalette.champagne.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(ScalePressButtonStyle(scale: 0.94))
                    .accessibilityLabel("从文件导入")
                }
            }
            .sheet(isPresented: $showingUniversalImporter) {
                TavernFilePicker(allowsMultipleSelection: true) { urls in
                    Task {
                        for u in urls {
                            await store.handleIncomingFileURL(u)
                        }
                    }
                }
            }
            .onAppear {
                store.refreshPendingFolderCount()
            }
        }
    }

    private func section<Content: View>(_ title: String, tint: Color, @ViewBuilder rows: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold))
                .foregroundColor(TavoPalette.textSecondary)
                .padding(.leading, 5)
                .accessibilityAddTraits(.isHeader)
            let content = rows()
            VelvetCard(padding: 0) {
                VStack(spacing: 0) { content }
                    .foregroundColor(tint)
            }
        }
    }

    private var hairline: some View {
        Rectangle().fill(TavoPalette.dividerDark).frame(height: 0.6).padding(.leading, 51)
    }

    private func navRow<Destination: View>(
        icon: String, title: String, detail: String,
        @ViewBuilder destination: @escaping () -> Destination
    ) -> some View {
        NavigationLink(destination: destination) {
            row(icon: icon, title: title, detail: detail)
        }
        .buttonStyle(ScalePressButtonStyle(scale: 0.986))
    }

    private func row(icon: String, title: String, detail: String) -> some View {
        HStack(spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(title)
                .font(.body)
                .foregroundColor(TavoPalette.textPrimary)
                .layoutPriority(1)
            Spacer(minLength: 0)
            if !detail.isEmpty {
                Text(detail)
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundColor(TavoPalette.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(TavoPalette.textTertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .frame(minHeight: 50)
        .contentShape(Rectangle())
    }
}

// MARK: - Dedicated iOS Files App Folder Card

struct DedicatedFolderCard: View {
    @EnvironmentObject private var store: TavernStore
    @State private var showDirectoryGuide: Bool = false

    var body: some View {
        VelvetCard(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(TavoPalette.champagne.opacity(0.14))
                            .frame(width: 42, height: 42)
                        Image(systemName: "folder.fill")
                            .font(.title3)
                            .foregroundColor(TavoPalette.champagne)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("私人邻域 · 专属文件夹")
                            .font(.headline)
                            .foregroundColor(TavoPalette.textPrimary)
                        Text("文件 App › 我的 iPhone › 私人邻域")
                            .font(.caption)
                            .foregroundColor(TavoPalette.champagneSoft)
                    }
                    Spacer()
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showDirectoryGuide.toggle()
                        }
                    } label: {
                        Image(systemName: showDirectoryGuide ? "chevron.up" : "info.circle")
                            .foregroundColor(TavoPalette.textSecondary)
                    }
                }

                if showDirectoryGuide {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(DedicatedSubfolder.allCases, id: \.self) { sub in
                            HStack(spacing: 8) {
                                Text(sub.rawValue + "/")
                                    .font(.caption.monospaced().weight(.semibold))
                                    .foregroundColor(TavoPalette.champagne)
                                    .frame(width: 78, alignment: .leading)
                                Text(sub.hintDescription)
                                    .font(.caption2)
                                    .foregroundColor(TavoPalette.textSecondary)
                            }
                        }
                    }
                    .padding(10)
                    .background(Color.black.opacity(0.24))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                HStack(spacing: 10) {
                    ChampagnePillButton(
                        title: store.pendingFolderImportCount > 0 ? "导入 \(store.pendingFolderImportCount) 个新文件" : "扫描专属文件夹",
                        icon: "arrow.triangle.2.circlepath",
                        fullWidth: true,
                        subdued: true
                    ) {
                        _ = store.scanDedicatedFolders()
                    }
                }
            }
        }
    }
}

struct AppSettingsSubView: View {
    @EnvironmentObject private var store: TavernStore

    private var appVersionText: String {
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.2.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "3"
        return "v\(ver) (Build \(build))"
    }

    var body: some View {
        List {
            Section("通用") {
                NavigationLink {
                    ThinkingEffectSettings()
                } label: {
                    Label("思考动效", systemImage: "sparkles")
                }
                Toggle("自动折叠 <think> 思考过程", isOn: $store.workspace.autoCollapseThinking)
                    .onChange(of: store.workspace.autoCollapseThinking) { _ in store.scheduleSave() }
                Toggle("聊天顶栏显示模型与 Token 估算", isOn: $store.workspace.showTokenCounter)
                    .onChange(of: store.workspace.showTokenCounter) { _ in store.scheduleSave() }
            }

            Section("专属文件夹与数据") {
                Button {
                    _ = store.scanDedicatedFolders(forceRescan: false)
                } label: {
                    HStack {
                        Label("扫描「我的 iPhone › 私人邻域」新文件", systemImage: "folder.badge.plus")
                        Spacer()
                        if store.pendingFolderImportCount > 0 {
                            Text("\(store.pendingFolderImportCount)")
                                .font(.caption.bold())
                                .foregroundColor(TavoPalette.champagne)
                        }
                    }
                }

                NavigationLink {
                    GlobalUsageStatsView()
                } label: {
                    Text("使用统计")
                }

                NavigationLink {
                    BackupStorageView()
                } label: {
                    HStack {
                        Text("存储空间与备份恢复")
                        Spacer()
                        Text(store.storageStats.formattedTotal)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                NavigationLink {
                    TrashBinView()
                } label: {
                    HStack {
                        Text("最近删除")
                        Spacer()
                        let trashCount = store.workspace.deletedSessions.count + store.workspace.deletedCharacters.count
                        if trashCount > 0 {
                            Text("\(trashCount)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }

            Section("支持导入与渲染格式") {
                formatLine("HTML / CSS / SVG / Markdown", "支持状态栏卡片、表格、<details> 折叠面板、代码块与自定义主题 CSS 实时渲染")
                formatLine("Agent 多次请求长文续写", "自动按目标字数多轮请求并去重无缝拼接，支持自定义目标字数与最大轮次")
                formatLine("PNG / JSON / CHARX / ZIP", "CCv1 / CCv2 / CCv3 角色卡（含内嵌世界书与多开场白）")
                formatLine("世界书 / 预设 / 正则 / JSONL / THM", "完整兼容 SillyTavern 与 Tavo 生态配置文件双向导入导出")
            }

            Section("关于私人邻域") {
                HStack {
                    Text("版本号")
                    Spacer()
                    Text(appVersionText)
                        .foregroundColor(.secondary)
                }
                HStack {
                    Text("专属文件夹路径")
                    Spacer()
                    Text("我的 iPhone › 私人邻域")
                        .font(.caption)
                        .foregroundColor(TavoPalette.champagne)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func formatLine(_ tag: String, _ desc: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(tag)
                .font(.caption.weight(.bold))
                .foregroundColor(TavoPalette.champagne)
            Text(desc)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 2)
    }
}

private struct GlobalUsageStatsView: View {
    @EnvironmentObject private var store: TavernStore

    var body: some View {
        let totalMessages = store.workspace.sessions.reduce(0) { $0 + $1.messages.count }
        let totalChars = store.workspace.sessions.reduce(0) { acc, s in
            acc + s.messages.reduce(0) { $0 + $1.content.count }
        }

        List {
            Section("总览") {
                statRow("角色总数", "\(store.workspace.characters.count)")
                statRow("活跃对话", "\(store.workspace.sessions.count)")
                statRow("累计消息数", "\(totalMessages) 条")
                statRow("累计互动字数", "\(totalChars) 字")
                statRow("世界书 / 预设 / 正则", "\(store.workspace.lorebooks.count) / \(store.workspace.presets.count) / \(store.workspace.regexScripts.count)")
                statRow("聊天 API / 智能路由", "\(store.workspace.apiConnections.count) / \(store.workspace.apiRoutes.count)")
                statRow("语音 API / 生图 API", "\(store.workspace.mediaServices.items(.speech).count) / \(store.workspace.mediaServices.items(.image).count)")
                statRow("专属文件夹文件数", "\(store.storageStats.dropFolderFileCount) 个")
            }
        }
        .navigationTitle("使用统计")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func statRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundColor(.secondary)
                .monospacedDigit()
        }
    }
}

private struct TrashBinView: View {
    @EnvironmentObject private var store: TavernStore
    @State private var confirmEmpty: Bool = false

    var body: some View {
        List {
            if store.workspace.deletedSessions.isEmpty && store.workspace.deletedCharacters.isEmpty {
                EmptyStateCard(
                    icon: "trash.slash",
                    title: "最近删除为空",
                    subtitle: "删除的会话与角色会暂时保留在这里，方便随时误删找回。"
                )
                .listRowBackground(Color.clear)
            } else {
                if !store.workspace.deletedSessions.isEmpty {
                    Section("已删除的对话（\(store.workspace.deletedSessions.count)）") {
                        ForEach(store.workspace.deletedSessions) { session in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(session.title).font(.subheadline.weight(.semibold))
                                    Text("\(session.messages.count) 条消息").font(.caption2).foregroundColor(.secondary)
                                }
                                Spacer()
                                Button("还原") {
                                    store.restoreDeletedSession(id: session.id)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                }

                if !store.workspace.deletedCharacters.isEmpty {
                    Section("已删除的角色（\(store.workspace.deletedCharacters.count)）") {
                        ForEach(store.workspace.deletedCharacters) { card in
                            HStack {
                                AvatarView(fileName: card.displayPortrait, fallbackTitle: card.displayName, size: 36, shape: .circle)
                                Text(card.displayName).font(.subheadline.weight(.semibold))
                                Spacer()
                                Button("还原") {
                                    store.restoreDeletedCharacter(id: card.id)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("最近删除")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !store.workspace.deletedSessions.isEmpty || !store.workspace.deletedCharacters.isEmpty {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("清空", role: .destructive) {
                        confirmEmpty = true
                    }
                }
            }
        }
        .alert("确认永久清空最近删除？", isPresented: $confirmEmpty) {
            Button("取消", role: .cancel) {}
            Button("永久清空", role: .destructive) {
                store.emptyTrash()
            }
        }
    }
}

struct GlobalSessionDefaultsView: View {
    @EnvironmentObject private var store: TavernStore

    private let contextChoices: [(label: String, tokens: Int?)] = [
        ("跟随预设", nil),
        ("16K", 16384),
        ("32K", 32768),
        ("64K", 65536),
        ("128K", 131072),
        ("200K", 200000),
        ("256K", 262144),
        ("512K", ChatPreset.defaultContextTokens)
    ]

    var body: some View {
        Form {
            Section {
                Picker("剧情生成默认 API", selection: Binding(
                    get: { store.workspace.activeConnectionId },
                    set: {
                        store.workspace.activeConnectionId = $0
                        store.workspace.activeRouteId = nil
                        store.scheduleSave()
                    }
                )) {
                    Text("自动选择首个可用").tag(UUID?.none)
                    ForEach(store.workspace.apiConnections) { conn in
                        Text("\(conn.name) (\(conn.modelName))").tag(Optional(conn.id))
                    }
                }

                Picker("默认聊天预设", selection: Binding(
                    get: { store.workspace.activePresetId },
                    set: {
                        store.workspace.activePresetId = $0
                        store.scheduleSave()
                    }
                )) {
                    Text("默认预设").tag(UUID?.none)
                    ForEach(store.workspace.presets) { preset in
                        Text(preset.name).tag(Optional(preset.id))
                    }
                }

                Picker("默认叙事人称", selection: $store.workspace.defaultSessionConfig.narrativePOV) {
                    ForEach(NarrativePOV.allCases, id: \.self) { pov in
                        Text(pov.displayTitle).tag(pov)
                    }
                }
            } header: {
                Text("剧情生成与人称默认配置")
            } footer: {
                Text("新开任意单聊或群聊都会自动套用下方全套配置；在聊天右侧抽屉中调整模型、导演、HTML 或长记忆时也会自动同步记住。")
            }

            Section {
                Picker("导演仲裁默认模型", selection: $store.workspace.defaultSessionConfig.directorConnectionId) {
                    Text("跟随剧情主模型").tag(UUID?.none)
                    ForEach(store.workspace.apiConnections) { conn in
                        Text("\(conn.name) (\(conn.modelName))").tag(Optional(conn.id))
                    }
                }

                Picker("群聊默认发言模式", selection: $store.workspace.defaultSessionConfig.speakingMode) {
                    ForEach(GroupSpeakingMode.allCases, id: \.self) { mode in
                        Text(mode.displayTitle).tag(mode)
                    }
                }

                Stepper(
                    "单轮最大 AI 连续接话：\(store.workspace.defaultSessionConfig.maxAutoTurns) 轮",
                    value: $store.workspace.defaultSessionConfig.maxAutoTurns,
                    in: 1...8
                )
            } header: {
                Text("群聊导演默认配置")
            }

            Section {
                Picker("HTML 渲染默认模型", selection: $store.workspace.defaultSessionConfig.htmlRendererConnectionId) {
                    Text("不启用独立模型").tag(UUID?.none)
                    ForEach(store.workspace.apiConnections) { conn in
                        Text("\(conn.name) (\(conn.modelName))").tag(Optional(conn.id))
                    }
                }

                if store.workspace.defaultSessionConfig.htmlRendererConnectionId != nil {
                    Toggle("仅检测到客观场景线索时才请求", isOn: $store.workspace.defaultSessionConfig.htmlAutoPreFilterEnabled)
                    Toggle("HTML 输出完毕后激发剧情模型继续写", isOn: $store.workspace.defaultSessionConfig.htmlTriggersStoryContinue)
                }

                Toggle("高级前端渲染（HTML / 状态栏）", isOn: $store.workspace.defaultSessionConfig.enableRichHTMLRendering)
                Toggle("剥离历史 HTML 保护主模型上下文", isOn: $store.workspace.defaultSessionConfig.stripHTMLFromStoryContext)
            } header: {
                Text("HTML 渲染默认配置")
            }

            Section {
                Toggle("默认启用长记忆", isOn: $store.workspace.defaultSessionConfig.longMemoryEnabled)
                Picker("长记忆总结模型来源", selection: $store.workspace.defaultSessionConfig.memorySummaryModelSource) {
                    ForEach(MemorySummaryModelSource.allCases, id: \.self) { src in
                        Text(src.displayTitle).tag(src)
                    }
                }
                if store.workspace.defaultSessionConfig.memorySummaryModelSource == .customConnection {
                    Picker("指定长记忆 API", selection: $store.workspace.defaultSessionConfig.memorySummaryConnectionId) {
                        Text("跟随剧情生成模型").tag(UUID?.none)
                        ForEach(store.workspace.apiConnections) { conn in
                            Text("\(conn.name) (\(conn.modelName))").tag(Optional(conn.id))
                        }
                    }
                }
                MemoryTimingView(first: $store.workspace.defaultSessionConfig.firstSummaryTurn,
                                 interval: $store.workspace.defaultSessionConfig.autoSummaryInterval)
            } header: {
                Text("长记忆默认配置")
            }

            Section {
                Picker("默认上下文窗口上限", selection: $store.workspace.defaultSessionConfig.maxContextTokensOverride) {
                    ForEach(contextChoices, id: \.label) { item in
                        Text(item.label).tag(item.tokens)
                    }
                }

                Stepper(
                    "默认长文目标字数：\((store.workspace.defaultSessionConfig.targetMinWordCountOverride ?? 0) == 0 ? "跟随预设/不限" : "\(store.workspace.defaultSessionConfig.targetMinWordCountOverride ?? 0) 字")",
                    value: Binding(
                        get: { store.workspace.defaultSessionConfig.targetMinWordCountOverride ?? 0 },
                        set: { store.workspace.defaultSessionConfig.targetMinWordCountOverride = ($0 == 0 ? nil : $0) }
                    ),
                    in: 0...100000,
                    step: 500
                )
            } header: {
                Text("上下文与长文默认配置")
            }
        }
        .navigationTitle("新对话默认配置")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            store.scheduleSave()
        }
    }
}
