import SwiftUI

private enum RightDrawerSheet: Identifiable {
    case personaPicker
    case apiPicker
    case presetPicker
    case lorebookMultiPicker
    case regexMultiPicker
    case themeOverride
    case longMemory
    case addMember
    case statsDialog
    case searchHistory
    case advancedConfig

    var id: String {
        switch self {
        case .personaPicker: return "persona"
        case .apiPicker: return "api"
        case .presetPicker: return "preset"
        case .lorebookMultiPicker: return "lorebook"
        case .regexMultiPicker: return "regex"
        case .themeOverride: return "theme"
        case .longMemory: return "memory"
        case .addMember: return "addMember"
        case .statsDialog: return "stats"
        case .searchHistory: return "search"
        case .advancedConfig: return "advanced"
        }
    }
}

struct RightSessionDrawerView: View {
    @EnvironmentObject private var store: TavernStore
    let sessionId: UUID
    let onCloseDrawer: () -> Void
    let onJumpToMessage: (UUID) -> Void

    @State private var activeSheet: RightDrawerSheet?

    private var sessionIndex: Int? {
        store.workspace.sessions.firstIndex(where: { $0.id == sessionId })
    }

    var body: some View {
        Group {
            if let idx = sessionIndex {
                let session = store.workspace.sessions[idx]
                let primaryChar = store.character(for: session.primaryCharacterId)
                let persona = store.resolvedPersona(for: session)
                let preset = store.resolvedPreset(for: session)
                let theme = store.resolvedTheme(for: session)
                let activeLoreCount = store.activeLorebooks(for: session).count
                let activeRegexCount = store.activeRegexScripts(for: session).count

                VStack(spacing: 0) {
                    // Header: character avatar + title + "+" add character to group
                    HStack(spacing: 12) {
                        AvatarView(
                            fileName: primaryChar?.avatarFileName,
                            fallbackTitle: session.title,
                            size: 40,
                            shape: .circle
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text(session.title)
                                .font(.headline)
                                .lineLimit(1)
                            if session.isGroupChat {
                                Text("群聊 · \(session.characterIds.count) 位角色")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                        Spacer()
                        Button {
                            activeSheet = .addMember
                        } label: {
                            Image(systemName: "plus.circle")
                                .font(.title3)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 16)
                    .padding(.bottom, 14)

                    Divider().overlay(TavoPalette.dividerDark)

                    // 7 Tavo right-drawer rows
                    ScrollView {
                        VStack(spacing: 2) {
                            drawerItemRow(title: "用户身份", value: persona.name) {
                                activeSheet = .personaPicker
                            }
                            drawerItemRow(title: "聊天 API", value: store.resolvedAPIDisplayLabel(for: session)) {
                                activeSheet = .apiPicker
                            }
                            drawerItemRow(title: "预设", value: preset.name) {
                                activeSheet = .presetPicker
                            }
                            drawerItemRow(title: "世界书", value: activeLoreCount > 0 ? "\(activeLoreCount) 本" : "") {
                                activeSheet = .lorebookMultiPicker
                            }
                            drawerItemRow(title: "正则", value: activeRegexCount > 0 ? "\(activeRegexCount) 条" : "") {
                                activeSheet = .regexMultiPicker
                            }
                            drawerItemRow(title: "主题", value: theme.name) {
                                activeSheet = .themeOverride
                            }
                            drawerItemRow(title: "长记忆", value: session.longMemoryEnabled ? "已开启" : "已关闭") {
                                activeSheet = .longMemory
                            }
                            drawerItemRow(title: "作者注释与导出", value: "") {
                                activeSheet = .advancedConfig
                            }
                        }
                        .padding(.vertical, 8)
                    }

                    Divider().overlay(TavoPalette.dividerDark)

                    // Bottom 3 Tavo action icons: 重启 / 统计 / 搜索
                    HStack(spacing: 0) {
                        bottomAction(icon: "text.bubble.fill", title: "重启") {
                            _ = store.restartSession(sessionId)
                            onCloseDrawer()
                        }
                        bottomAction(icon: "chart.bar.doc.horizontal.fill", title: "统计") {
                            activeSheet = .statsDialog
                        }
                        bottomAction(icon: "magnifyingglass", title: "搜索") {
                            activeSheet = .searchHistory
                        }
                    }
                    .padding(.top, 12)
                    .padding(.bottom, 14)
                }
                .sheet(item: $activeSheet) { sheet in
                    switch sheet {
                    case .personaPicker:
                        SessionPersonaPickerSheet(sessionId: sessionId)
                            .presentationDetents([.medium, .large])
                    case .apiPicker:
                        SessionAPIPickerSheet(sessionId: sessionId)
                            .presentationDetents([.medium, .large])
                    case .presetPicker:
                        SessionPresetPickerSheet(sessionId: sessionId)
                            .presentationDetents([.medium, .large])
                    case .lorebookMultiPicker:
                        SessionLorebookMultiPickerSheet(sessionId: sessionId)
                            .presentationDetents([.medium, .large])
                    case .regexMultiPicker:
                        SessionRegexMultiPickerSheet(sessionId: sessionId)
                            .presentationDetents([.medium, .large])
                    case .themeOverride:
                        SessionThemeOverrideSheet(sessionId: sessionId)
                    case .longMemory:
                        SessionLongMemorySheet(sessionId: sessionId)
                    case .addMember:
                        AddCharacterToSessionSheet(sessionId: sessionId)
                            .presentationDetents([.medium])
                    case .statsDialog:
                        SessionStatsSheet(sessionId: sessionId)
                            .presentationDetents([.medium])
                    case .searchHistory:
                        SessionSearchSheet(sessionId: sessionId) { msgId in
                            activeSheet = nil
                            onJumpToMessage(msgId)
                        }
                    case .advancedConfig:
                        ChatSessionConfigSheet(sessionId: sessionId)
                    }
                }
            }
        }
    }

    private func drawerItemRow(title: String, value: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            HStack {
                Text(title)
                    .font(.body)
                    .foregroundColor(.primary)
                Spacer()
                if !value.isEmpty {
                    Text(value)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary.opacity(0.7))
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func bottomAction(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white.opacity(0.9))
                Text(title)
                    .font(.caption2.weight(.medium))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
        }
        .buttonStyle(ScalePressButtonStyle())
    }
}

// MARK: - 1. Half-Sheet Persona Picker

private struct SessionPersonaPickerSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let sessionId: UUID
    @State private var query: String = ""

    var body: some View {
        NavigationStack {
            List {
                ForEach(filteredPersonas) { persona in
                    let isSelected = currentPersonaId == persona.id
                    Button {
                        if let idx = store.workspace.sessions.firstIndex(where: { $0.id == sessionId }) {
                            store.workspace.sessions[idx].personaId = persona.id
                            store.scheduleSave()
                        }
                        Haptics.selection()
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            AvatarView(fileName: persona.avatarFileName, fallbackTitle: persona.name, size: 42, shape: .circle)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(persona.name)
                                        .font(.headline)
                                        .foregroundColor(.primary)
                                    if store.workspace.activePersonaId == persona.id {
                                        Text("默认")
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.orange.opacity(0.22))
                                            .foregroundColor(.orange)
                                            .clipShape(Capsule())
                                    }
                                }
                                Text(persona.description.isEmpty ? "暂无人设描述" : persona.description)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(Color(hex: "#A855F7"))
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "搜索用户身份")
            .navigationTitle("用户身份")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var currentPersonaId: UUID? {
        guard let s = store.workspace.sessions.first(where: { $0.id == sessionId }) else { return nil }
        return store.resolvedPersona(for: s).id
    }

    private var filteredPersonas: [UserPersona] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return store.workspace.personas }
        return store.workspace.personas.filter { $0.name.localizedCaseInsensitiveContains(q) || $0.description.localizedCaseInsensitiveContains(q) }
    }
}

// MARK: - 2. Half-Sheet Chat API & Route Picker

private struct SessionAPIPickerSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let sessionId: UUID
    @State private var query: String = ""

    var body: some View {
        NavigationStack {
            List {
                if !store.workspace.apiRoutes.isEmpty {
                    Section("智能路由（自动轮询 / 故障重试）") {
                        ForEach(store.workspace.apiRoutes) { route in
                            let selected = currentSession?.apiRouteId == route.id
                            Button {
                                if let idx = store.workspace.sessions.firstIndex(where: { $0.id == sessionId }) {
                                    store.workspace.sessions[idx].apiRouteId = route.id
                                    store.workspace.sessions[idx].apiConnectionId = nil
                                    store.scheduleSave()
                                }
                                Haptics.selection()
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    GradientIconBadge(systemName: "arrow.triangle.branch", colors: [Color(hex: "#7C3AED"), Color(hex: "#F59E0B")], size: 36)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(route.name)
                                            .font(.headline)
                                            .foregroundColor(.primary)
                                        Text("\(route.strategy.displayTitle) · \(route.connectionIds.count) 个接口 · 重试 \(route.retryCount) 次")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    if selected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(Color(hex: "#A855F7"))
                                    }
                                }
                            }
                        }
                    }
                }

                Section("直连聊天 API") {
                    ForEach(filteredConnections) { conn in
                        let selected = currentSession?.apiRouteId == nil && store.resolvedConnection(for: currentSession)?.id == conn.id
                        Button {
                            if let idx = store.workspace.sessions.firstIndex(where: { $0.id == sessionId }) {
                                store.workspace.sessions[idx].apiConnectionId = conn.id
                                store.workspace.sessions[idx].apiRouteId = nil
                                store.scheduleSave()
                            }
                            Haptics.selection()
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                GradientIconBadge(systemName: "link", colors: [Color(hex: "#6366F1"), Color(hex: "#8B5CF6")], size: 36)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(conn.name)
                                            .font(.headline)
                                            .foregroundColor(.primary)
                                        if store.workspace.activeConnectionId == conn.id {
                                            Text("默认")
                                                .font(.caption2.bold())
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
                                }
                                Spacer()
                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(Color(hex: "#A855F7"))
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "搜索聊天 API")
            .navigationTitle("聊天 API")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var currentSession: ChatSession? {
        store.workspace.sessions.first(where: { $0.id == sessionId })
    }

    private var filteredConnections: [APIConnection] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return store.workspace.apiConnections }
        return store.workspace.apiConnections.filter {
            $0.name.localizedCaseInsensitiveContains(q) || $0.modelName.localizedCaseInsensitiveContains(q)
        }
    }
}

// MARK: - 3. Half-Sheet Preset Picker

private struct SessionPresetPickerSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let sessionId: UUID
    @State private var query: String = ""

    var body: some View {
        NavigationStack {
            List {
                ForEach(filteredPresets) { preset in
                    let isSelected = currentPresetId == preset.id
                    Button {
                        if let idx = store.workspace.sessions.firstIndex(where: { $0.id == sessionId }) {
                            store.workspace.sessions[idx].presetId = preset.id
                            store.scheduleSave()
                        }
                        Haptics.selection()
                        dismiss()
                    } label: {
                        HStack(spacing: 10) {
                            Text("</>")
                                .font(.caption2.bold().monospaced())
                                .padding(6)
                                .background(Color.white.opacity(0.1))
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(.primary)
                                Text(String(format: "温度 %.2f · 上下文 %d", preset.temperature, preset.maxContextTokens))
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(Color(hex: "#A855F7"))
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "搜索预设")
            .navigationTitle("预设")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var currentPresetId: UUID? {
        guard let s = store.workspace.sessions.first(where: { $0.id == sessionId }) else { return nil }
        return store.resolvedPreset(for: s).id
    }

    private var filteredPresets: [ChatPreset] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return store.workspace.presets }
        return store.workspace.presets.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }
}

// MARK: - 4. Multi-Select Lorebook Picker with "应用"

private struct SessionLorebookMultiPickerSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let sessionId: UUID

    @State private var selectedIds: Set<UUID> = []
    @State private var query: String = ""

    var body: some View {
        NavigationStack {
            List {
                ForEach(filteredBooks) { book in
                    let checked = selectedIds.contains(book.id)
                    Button {
                        if checked { selectedIds.remove(book.id) } else { selectedIds.insert(book.id) }
                        Haptics.selection()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: checked ? "checkmark.square.fill" : "square")
                                .foregroundColor(checked ? Color(hex: "#A855F7") : .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(book.name)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundColor(.primary)
                                Text("\(book.entries.count) 条条目\(book.isGlobalActive ? " · 全局已启" : "")")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "搜索世界书")
            .navigationTitle("世界书")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("应用") {
                        if let idx = store.workspace.sessions.firstIndex(where: { $0.id == sessionId }) {
                            store.workspace.sessions[idx].attachedLorebookIds = Array(selectedIds)
                            store.scheduleSave()
                        }
                        store.showToast("已应用 \(selectedIds.count) 本世界书")
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                if let s = store.workspace.sessions.first(where: { $0.id == sessionId }) {
                    selectedIds = Set(s.attachedLorebookIds)
                }
            }
        }
    }

    private var filteredBooks: [Lorebook] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return store.workspace.lorebooks }
        return store.workspace.lorebooks.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }
}

// MARK: - 5. Multi-Select Regex Picker with "应用"

private struct SessionRegexMultiPickerSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let sessionId: UUID

    @State private var selectedIds: Set<UUID> = []
    @State private var query: String = ""

    var body: some View {
        NavigationStack {
            List {
                ForEach(filteredScripts) { script in
                    let checked = selectedIds.contains(script.id)
                    Button {
                        if checked { selectedIds.remove(script.id) } else { selectedIds.insert(script.id) }
                        Haptics.selection()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: checked ? "checkmark.square.fill" : "square")
                                .foregroundColor(checked ? Color(hex: "#A855F7") : .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(script.scriptName)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundColor(.primary)
                                Text(script.findRegex)
                                    .font(.caption2.monospaced())
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "搜索正则")
            .navigationTitle("正则")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("应用") {
                        if let idx = store.workspace.sessions.firstIndex(where: { $0.id == sessionId }) {
                            store.workspace.sessions[idx].attachedRegexIds = Array(selectedIds)
                            store.scheduleSave()
                        }
                        store.showToast("已为当前对话应用 \(selectedIds.count) 条正则")
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                if let s = store.workspace.sessions.first(where: { $0.id == sessionId }) {
                    if let existing = s.attachedRegexIds {
                        selectedIds = Set(existing)
                    } else {
                        selectedIds = Set(store.workspace.regexScripts.filter { !$0.disabled }.map(\.id))
                    }
                }
            }
        }
    }

    private var filteredScripts: [RegexScript] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return store.workspace.regexScripts }
        return store.workspace.regexScripts.filter { $0.scriptName.localizedCaseInsensitiveContains(q) }
    }
}

// MARK: - 6. Theme & Per-Chat Style Override (Mirroring Tavo 00:14)

private struct SessionThemeOverrideSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let sessionId: UUID

    var body: some View {
        NavigationStack {
            if let idx = store.workspace.sessions.firstIndex(where: { $0.id == sessionId }) {
                Form {
                    Section {
                        Picker("主题", selection: $store.workspace.sessions[idx].themeId) {
                            Text("跟随全局默认").tag(UUID?.none)
                            ForEach(store.workspace.themes) { t in
                                Text(t.name).tag(Optional(t.id))
                            }
                        }
                    }

                    Section {
                        HStack {
                            Text("字体大小")
                            Spacer()
                            HStack(spacing: 14) {
                                Button {
                                    store.workspace.sessions[idx].fontScalePercent = max(70, store.workspace.sessions[idx].fontScalePercent - 10)
                                    Haptics.selection()
                                } label: {
                                    Image(systemName: "minus")
                                        .frame(width: 28, height: 28)
                                        .background(Color.white.opacity(0.1))
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)

                                Text("\(store.workspace.sessions[idx].fontScalePercent)%")
                                    .font(.subheadline.monospacedDigit().weight(.semibold))
                                    .frame(width: 48)

                                Button {
                                    store.workspace.sessions[idx].fontScalePercent = min(160, store.workspace.sessions[idx].fontScalePercent + 10)
                                    Haptics.selection()
                                } label: {
                                    Image(systemName: "plus")
                                        .frame(width: 28, height: 28)
                                        .background(Color.white.opacity(0.1))
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        Toggle("列表样式（沉浸全宽排版）", isOn: $store.workspace.sessions[idx].useListStyle)
                        Toggle("显示背景", isOn: $store.workspace.sessions[idx].enableBackground)
                    } header: {
                        Text("当前聊天样式")
                    } footer: {
                        Text("开启后将会覆盖主题默认设置，仅作用于当前聊天。")
                    }
                }
                .navigationTitle("主题")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("完成") {
                            store.scheduleSave()
                            dismiss()
                        }
                    }
                }
            }
        }
    }
}

// MARK: - 7. Long Memory Sheet (Mirroring Tavo 00:16)

private struct SessionLongMemorySheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let sessionId: UUID

    @State private var isSummarizing: Bool = false

    var body: some View {
        NavigationStack {
            if let idx = store.workspace.sessions.firstIndex(where: { $0.id == sessionId }) {
                let userTurns = store.workspace.sessions[idx].messages.filter { $0.role == .user }.count
                let interval = max(1, store.workspace.sessions[idx].autoSummaryInterval)
                let progress = userTurns % interval

                VStack(spacing: 0) {
                    Form {
                        Section {
                            Toggle("启用长记忆", isOn: $store.workspace.sessions[idx].longMemoryEnabled)
                        }

                        Section {
                            Stepper("自动总结间隔：每 \(interval) 轮", value: $store.workspace.sessions[idx].autoSummaryInterval, in: 3...50)
                            Button {
                                isSummarizing = true
                                Task {
                                    await store.generateMemorySummary(for: sessionId)
                                    isSummarizing = false
                                }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("立即总结长记忆")
                                            .foregroundColor(.primary)
                                        Text("每 \(interval) 轮聊天将自动总结记忆（当前进度 \(progress)/\(interval)）")
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    if isSummarizing {
                                        ProgressView()
                                    } else {
                                        Image(systemName: "sparkles")
                                            .foregroundColor(Color(hex: "#F59E0B"))
                                    }
                                }
                            }
                            .disabled(isSummarizing)
                        }

                        Section {
                            TextEditor(text: $store.workspace.sessions[idx].memorySummary)
                                .frame(minHeight: 180)
                        } header: {
                            Text("长记忆内容")
                        } footer: {
                            let lineCount = store.workspace.sessions[idx].memorySummary
                                .components(separatedBy: .newlines)
                                .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                                .count
                            Text("可以在此编辑记忆内容，每行为一条记忆，共 \(lineCount) 条。")
                        }
                    }

                    Button {
                        store.scheduleSave()
                        store.showToast("长记忆已保存")
                        dismiss()
                    } label: {
                        Text("保存")
                            .font(.headline)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(TavoPalette.primaryGradient)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(ScalePressButtonStyle())
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                }
                .navigationTitle("长记忆")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("关闭") { dismiss() }
                    }
                }
            }
        }
    }
}

// MARK: - 8. Add Character to Turn Single Chat into Group Chat

private struct AddCharacterToSessionSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let sessionId: UUID

    var body: some View {
        NavigationStack {
            let existing = Set(store.workspace.sessions.first(where: { $0.id == sessionId })?.characterIds ?? [])
            let candidates = store.workspace.characters.filter { !existing.contains($0.id) }
            List {
                if candidates.isEmpty {
                    Text("所有角色都已在当前对话中。")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(candidates) { card in
                        Button {
                            store.addCharacterToSession(sessionId: sessionId, character: card)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                AvatarView(fileName: card.avatarFileName, fallbackTitle: card.displayName, size: 40, shape: .circle)
                                Text(card.displayName)
                                    .foregroundColor(.primary)
                                Spacer()
                                Image(systemName: "plus.circle.fill")
                                    .foregroundColor(Color(hex: "#A855F7"))
                            }
                        }
                    }
                }
            }
            .navigationTitle("邀请角色加入群聊")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - 9. Chat Stats Dialog (Mirroring Tavo 00:19)

private struct SessionStatsSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let sessionId: UUID

    var body: some View {
        if let session = store.workspace.sessions.first(where: { $0.id == sessionId }) {
            let stats = session.computeStats()
            let persona = store.resolvedPersona(for: session)
            let primaryChar = store.character(for: session.primaryCharacterId)

            VStack(spacing: 20) {
                Text(session.title)
                    .font(.headline)
                    .padding(.top, 10)

                HStack(spacing: 16) {
                    AvatarView(fileName: persona.avatarFileName, fallbackTitle: persona.name, size: 58, shape: .circle)
                    Image(systemName: "waveform.path.ecg")
                        .font(.title3)
                        .foregroundStyle(TavoPalette.brandTextGradient)
                    AvatarView(fileName: primaryChar?.avatarFileName, fallbackTitle: session.title, size: 58, shape: .circle)
                }

                VStack(spacing: 12) {
                    statRow(icon: "calendar", title: "陪伴天数", value: "\(stats.companionDays) 天")
                    statRow(icon: "bubble.left.and.bubble.right", title: "双方消息", value: "\(stats.messageCount) 条")
                    statRow(icon: "character.textbox", title: "聊天字数", value: "\(stats.totalCharacters)")
                }
                .padding(16)
                .background(TavoPalette.cardDark)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                Button {
                    dismiss()
                } label: {
                    Text("确定")
                        .font(.headline)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(TavoPalette.primaryGradient)
                        .clipShape(Capsule())
                }
                .buttonStyle(ScalePressButtonStyle())
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(TavoPalette.drawerDark.ignoresSafeArea())
        }
    }

    private func statRow(icon: String, title: String, value: String) -> some View {
        HStack {
            Label(title, systemImage: icon)
                .font(.subheadline)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundColor(.primary)
        }
    }
}

// MARK: - 10. Full-Screen Chat Record Search (Mirroring Tavo 00:21)

private struct SessionSearchSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let sessionId: UUID
    let onSelectMessage: (UUID) -> Void

    @State private var query: String = ""

    private var matchingMessages: [ChatMessage] {
        guard let session = store.workspace.sessions.first(where: { $0.id == sessionId }) else { return [] }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        return session.messages.filter { $0.content.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        NavigationStack {
            List {
                if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("输入关键词搜索本会话的所有历史消息")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                } else if matchingMessages.isEmpty {
                    Text("没有找到包含「\(query)」的消息")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(matchingMessages) { msg in
                        Button {
                            onSelectMessage(msg.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(msg.senderName)
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(Color(hex: "#F59E0B"))
                                    Spacer()
                                    Text(msg.createdAt, style: .time)
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                                Text(msg.content)
                                    .font(.subheadline)
                                    .foregroundColor(.primary)
                                    .lineLimit(3)
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索聊天记录")
            .navigationTitle("搜索聊天记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }
}
