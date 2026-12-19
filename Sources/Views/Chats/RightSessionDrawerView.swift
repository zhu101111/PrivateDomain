import SwiftUI

private enum RightDrawerSheet: Identifiable {
    case personaPicker
    case apiPicker
    case presetPicker
    case lorebookMultiPicker
    case regexMultiPicker
    case themeOverride
    case longMemory
    case longOutputAndRender
    case groupDirectorControl
    case contextInspector
    case addMember
    case statsDialog
    case searchHistory
    case runtimeLogs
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
        case .longOutputAndRender: return "longOutput"
        case .groupDirectorControl: return "groupDirector"
        case .contextInspector: return "contextInspector"
        case .addMember: return "addMember"
        case .statsDialog: return "stats"
        case .searchHistory: return "search"
        case .runtimeLogs: return "runtimeLogs"
        case .advancedConfig: return "advanced"
        }
    }
}

struct RightSessionDrawerView: View {
    @EnvironmentObject private var store: TavernStore
    let sessionId: UUID
    let onCloseDrawer: () -> Void
    let onJumpToMessage: (UUID) -> Void

    @State private var pendingLaunch: ChatLaunch?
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
                    // Refined character header card
                    HStack(spacing: 12) {
                        AvatarView(
                            fileName: primaryChar?.displayPortrait,
                            fallbackTitle: primaryChar?.displayName ?? session.title,
                            size: 46,
                            shape: .circle
                        )
                        VStack(alignment: .leading, spacing: 3) {
                            Text(session.title)
                                .font(.headline)
                                .foregroundColor(TavoPalette.textPrimary)
                                .lineLimit(1)
                            Text(session.isGroupChat ? "群聊 · \(session.characterIds.count) 位角色" : "\(session.activeBranchMessages().count) 条对话记录")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundColor(TavoPalette.textSecondary)
                        }
                        Spacer()
                        Button {
                            activeSheet = .addMember
                        } label: {
                            Image(systemName: "person.badge.plus")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(TavoPalette.champagne)
                                .frame(width: 36, height: 36)
                                .liquidGlass(in: Circle(), tint: TavoPalette.champagne, tintOpacity: 0.14, shadowRadius: 6)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("添加角色")
                        .buttonStyle(ScalePressButtonStyle(scale: 0.93))
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 12)

                    // Grouped translucent glass cards with clean section headers
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 14) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("对话核心")
                                    .font(.caption.weight(.medium))
                                    .foregroundColor(TavoPalette.textTertiary)
                                    .padding(.leading, 8)
                                VelvetCard(padding: 0) {
                                    VStack(spacing: 0) {
                                        drawerItemRow(icon: "person", title: "用户身份", value: persona.name) {
                                            activeSheet = .personaPicker
                                        }
                                        hairlineInset
                                        drawerItemRow(icon: "cpu", title: "聊天 API", value: store.resolvedAPIDisplayLabel(for: session)) {
                                            activeSheet = .apiPicker
                                        }
                                        hairlineInset
                                        drawerItemRow(icon: "slider.horizontal.3", title: "预设", value: preset.name) {
                                            activeSheet = .presetPicker
                                        }
                                        hairlineInset
                                        deviceTimeToggle(enabled: session.deviceTimeEnabled)
                                    }
                                }
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("世界与风格")
                                    .font(.caption.weight(.medium))
                                    .foregroundColor(TavoPalette.textTertiary)
                                    .padding(.leading, 8)
                                VelvetCard(padding: 0) {
                                    VStack(spacing: 0) {
                                        drawerItemRow(icon: "book.closed", title: "世界书", value: activeLoreCount > 0 ? "\(activeLoreCount) 本" : "未挂载") {
                                            activeSheet = .lorebookMultiPicker
                                        }
                                        hairlineInset
                                        drawerItemRow(icon: "chevron.left.forwardslash.chevron.right", title: "正则", value: activeRegexCount > 0 ? "\(activeRegexCount) 条" : "全部") {
                                            activeSheet = .regexMultiPicker
                                        }
                                        hairlineInset
                                        drawerItemRow(icon: "paintpalette", title: "主题样式", value: theme.name) {
                                            activeSheet = .themeOverride
                                        }
                                        hairlineInset
                                        drawerItemRow(icon: "brain.head.profile", title: "长记忆", value: session.longMemoryEnabled ? "开启" : "关闭") {
                                            activeSheet = .longMemory
                                        }
                                        hairlineInset
                                        drawerItemRow(
                                            icon: "text.badge.plus",
                                            title: "续写与渲染",
                                            value: {
                                                let target = session.targetMinWordCountOverride ?? (preset.autoContinueEnabled ? preset.targetMinWordCount : 0)
                                                return target > 0 ? "\(target) 字" : (session.enableRichHTMLRendering ? "HTML 开启" : "基础")
                                            }()
                                        ) {
                                            activeSheet = .longOutputAndRender
                                        }
                                    }
                                }
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("导演与诊断")
                                    .font(.caption.weight(.medium))
                                    .foregroundColor(TavoPalette.textTertiary)
                                    .padding(.leading, 8)
                                VelvetCard(padding: 0) {
                                    VStack(spacing: 0) {
                                        drawerItemRow(
                                            icon: "theatermasks",
                                            title: session.isGroupChat ? "人称与导演" : "叙事人称",
                                            value: {
                                                if session.isGroupChat {
                                                    let alive = session.sessionCharacters.filter { $0.isActive && $0.status == .alive }.count
                                                    return "\(session.narrativePOV == .firstPerson ? "第一人称" : "限知") · \(alive) 活"
                                                }
                                                return String(session.narrativePOV.displayTitle.prefix { $0 != "（" })
                                            }()
                                        ) {
                                            activeSheet = .groupDirectorControl
                                        }
                                        hairlineInset
                                        drawerItemRow(
                                            icon: "text.alignleft",
                                            title: "上下文与视角",
                                            value: "\(max(8192, session.maxContextTokensOverride ?? preset.maxContextTokens) / 1024)K"
                                        ) {
                                            activeSheet = .contextInspector
                                        }
                                        hairlineInset
                                        drawerItemRow(icon: "doc.text", title: "作者注释与导出", value: "") {
                                            activeSheet = .advancedConfig
                                        }
                                        hairlineInset
                                        drawerItemRow(icon: "terminal", title: "运行日志", value: "\(AppLogStore.shared.snapshotEntries().count) 条") {
                                            activeSheet = .runtimeLogs
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                    }
                    .liquidScrollFade(axis: .vertical, leading: 6, trailing: 14)

                    Rectangle().fill(TavoPalette.dividerDark).frame(height: 0.6)

                    // Bottom 3 structured action tiles
                    HStack(spacing: 8) {
                        DrawerShortcut(icon: "arrow.counterclockwise", title: "重启") {
                            pendingLaunch = ChatLaunch { start in
                                _ = store.restartSession(sessionId, start: start)
                                onCloseDrawer()
                            }
                        }
                        DrawerShortcut(icon: "chart.bar", title: "统计") {
                            activeSheet = .statsDialog
                        }
                        DrawerShortcut(icon: "magnifyingglass", title: "搜索") {
                            activeSheet = .searchHistory
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
                .chatLaunchSheet($pendingLaunch)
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
                    case .longOutputAndRender:
                        SessionLongOutputRenderSheet(sessionId: sessionId)
                    case .groupDirectorControl:
                        SessionGroupDirectorSheet(sessionId: sessionId)
                    case .contextInspector:
                        SessionContextInspectorSheet(sessionId: sessionId)
                    case .addMember:
                        AddCharacterToSessionSheet(sessionId: sessionId)
                            .presentationDetents([.medium])
                    case .statsDialog:
                        SessionStatsSheet(sessionId: sessionId)
                            .presentationDetents([.height(380)])
                    case .searchHistory:
                        SessionSearchSheet(sessionId: sessionId) { msgId in
                            activeSheet = nil
                            onJumpToMessage(msgId)
                        }
                    case .runtimeLogs:
                        NavigationStack {
                            RuntimeLogConsoleView()
                        }
                    case .advancedConfig:
                        ChatSessionConfigSheet(sessionId: sessionId)
                    }
                }
            }
        }
    }

    private func deviceTimeToggle(enabled: Bool) -> some View {
        Toggle(isOn: Binding(get: { enabled }, set: { value in
            guard let index = sessionIndex else { return }
            store.workspace.sessions[index].deviceTimeEnabled = value
            store.scheduleSave(immediately: true)
            Haptics.selection()
        })) {
            HStack(spacing: 10) {
                Image(systemName: "clock")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(TavoPalette.champagne).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text("读取系统时间").font(.subheadline.weight(.medium)).foregroundColor(TavoPalette.textPrimary)
                    Text("仅此对话向模型发送本地时间").font(.caption2).foregroundColor(TavoPalette.textSecondary)
                }
            }
        }
        .tint(TavoPalette.champagne)
        .padding(.horizontal, 14).padding(.vertical, 9)
    }

    private var hairlineInset: some View {
        Rectangle()
            .fill(TavoPalette.dividerDark)
            .frame(height: 0.6)
            .padding(.leading, 46)
    }

    private func drawerItemRow(icon: String, title: String, value: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundColor(TavoPalette.champagne)
                    .frame(width: 22)
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(TavoPalette.textPrimary)
                    .layoutPriority(1)
                Spacer(minLength: 6)
                if !value.isEmpty {
                    Text(value)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundColor(TavoPalette.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(TavoPalette.textTertiary)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(ScalePressButtonStyle(scale: 0.986))
    }

}

// MARK: - 1. Persona Picker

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
                            store.workspace.activePersonaId = persona.id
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
                                        .foregroundColor(TavoPalette.textPrimary)
                                    if store.workspace.activePersonaId == persona.id {
                                        Text("默认")
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(TavoPalette.champagne.opacity(0.18))
                                            .foregroundColor(TavoPalette.champagne)
                                            .clipShape(Capsule())
                                    }
                                }
                                Text(persona.description.isEmpty ? "暂无人设描述" : persona.description)
                                    .font(.caption)
                                    .foregroundColor(TavoPalette.textSecondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(TavoPalette.champagne)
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

// MARK: - 2. API & Route Picker

private struct SessionAPIPickerSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let sessionId: UUID
    @State private var query: String = ""

    var body: some View {
        NavigationStack {
            List {
                if !store.workspace.apiRoutes.isEmpty {
                    Section("智能路由") {
                        ForEach(store.workspace.apiRoutes) { route in
                            let selected = currentSession?.apiRouteId == route.id
                            Button {
                                if let idx = store.workspace.sessions.firstIndex(where: { $0.id == sessionId }) {
                                    store.workspace.sessions[idx].apiRouteId = route.id
                                    store.workspace.sessions[idx].apiConnectionId = nil
                                    store.workspace.activeRouteId = route.id
                                    store.scheduleSave()
                                }
                                Haptics.selection()
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "arrow.triangle.branch")
                                        .foregroundColor(TavoPalette.champagne)
                                        .frame(width: 30)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(route.name)
                                            .font(.headline)
                                            .foregroundColor(TavoPalette.textPrimary)
                                        Text("\(route.strategy.displayTitle) · \(route.connectionIds.count) 个接口 · 重试 \(route.retryCount) 次")
                                            .font(.caption)
                                            .foregroundColor(TavoPalette.textSecondary)
                                    }
                                    Spacer()
                                    if selected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(TavoPalette.champagne)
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
                                store.workspace.activeConnectionId = conn.id
                                store.workspace.activeRouteId = nil
                                store.scheduleSave()
                            }
                            Haptics.selection()
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                Circle()
                                    .fill(conn.apiKey.isEmpty ? Color.orange : Color(hex: "#4ADE80"))
                                    .frame(width: 8, height: 8)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(conn.name)
                                            .font(.headline)
                                            .foregroundColor(TavoPalette.textPrimary)
                                        if store.workspace.activeConnectionId == conn.id {
                                            Text("默认")
                                                .font(.caption2.bold())
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(TavoPalette.champagne.opacity(0.18))
                                                .foregroundColor(TavoPalette.champagne)
                                                .clipShape(Capsule())
                                        }
                                    }
                                    Text("\(conn.provider.shortLabel): \(conn.modelName)")
                                        .font(.caption)
                                        .foregroundColor(TavoPalette.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(TavoPalette.champagne)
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

// MARK: - 3. Preset Picker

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
                            store.workspace.activePresetId = preset.id
                            store.scheduleSave()
                        }
                        Haptics.selection()
                        dismiss()
                    } label: {
                        HStack(spacing: 10) {
                            Text("</>")
                                .font(.caption2.bold().monospaced())
                                .foregroundColor(TavoPalette.champagne)
                                .padding(6)
                                .background(TavoPalette.champagne.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(TavoPalette.textPrimary)
                                Text(String(format: "温度 %.2f · 上下文 %d", preset.temperature, preset.maxContextTokens))
                                    .font(.caption2)
                                    .foregroundColor(TavoPalette.textSecondary)
                            }
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(TavoPalette.champagne)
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

// MARK: - 4. Multi-Select Lorebook Picker

private struct SessionLorebookMultiPickerSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let sessionId: UUID

    @State private var selectedIds: Set<UUID> = []
    @State private var query: String = ""

    var body: some View {
        NavigationStack {
            let session = store.workspace.sessions.first(where: { $0.id == sessionId })
            let sessionCharIds = Set(session?.characterIds ?? [])
            let boundLoreIds: Set<UUID> = {
                guard let s = session else { return [] }
                return Set(store.characters(for: s).flatMap(\.allBoundLorebookIds))
            }()
            let otherCharExclusiveLoreIds: Set<UUID> = {
                var otherIds = Set<UUID>()
                for card in store.workspace.characters where !sessionCharIds.contains(card.id) {
                    for lid in card.allBoundLorebookIds where !boundLoreIds.contains(lid) {
                        otherIds.insert(lid)
                    }
                }
                return otherIds
            }()
            let sessionBoundBooks = filteredBooks.filter { boundLoreIds.contains($0.id) }
            let sharedBooks = filteredBooks.filter { !boundLoreIds.contains($0.id) && ($0.isGlobalActive || !otherCharExclusiveLoreIds.contains($0.id)) }

            List {
                if !sessionBoundBooks.isEmpty {
                    Section {
                        ForEach(sessionBoundBooks) { book in
                            HStack(spacing: 10) {
                                Image(systemName: "checkmark.seal.fill")
                                    .foregroundColor(TavoPalette.champagne)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(book.name)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundColor(TavoPalette.textPrimary)
                                        Text("角色专属·自动生效")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundColor(TavoPalette.champagne)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(TavoPalette.champagne.opacity(0.14))
                                            .clipShape(Capsule())
                                    }
                                    Text("\(book.entries.count) 条条目 · 随当前角色自动加载，群聊按角色独立隔离")
                                        .font(.caption2)
                                        .foregroundColor(TavoPalette.textSecondary)
                                }
                            }
                        }
                    } header: {
                        Text("当前角色专属世界书（\(sessionBoundBooks.count) 本）")
                    }
                }

                Section {
                    if sharedBooks.isEmpty {
                        Text("暂无额外的公共世界书（其他无关角色的专属世界书已自动隔离隐藏）。")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(sharedBooks) { book in
                            let checked = selectedIds.contains(book.id)
                            Button {
                                if checked { selectedIds.remove(book.id) } else { selectedIds.insert(book.id) }
                                Haptics.selection()
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: checked ? "checkmark.square.fill" : "square")
                                        .foregroundColor(checked ? TavoPalette.champagne : TavoPalette.textTertiary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(book.name)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundColor(TavoPalette.textPrimary)
                                        Text("\(book.entries.count) 条条目\(book.isGlobalActive ? " · 全局生效" : "")")
                                            .font(.caption2)
                                            .foregroundColor(TavoPalette.textSecondary)
                                    }
                                }
                            }
                        }
                    }
                } header: {
                    Text("公共 / 会话附加世界书")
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

// MARK: - 5. Multi-Select Regex Picker

private struct SessionRegexMultiPickerSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let sessionId: UUID

    @State private var selectedIds: Set<UUID> = []
    @State private var query: String = ""

    var body: some View {
        NavigationStack {
            let session = store.workspace.sessions.first(where: { $0.id == sessionId })
            let charIds = Set(session?.characterIds ?? [])
            let allBoundToAnyChar: Set<UUID> = {
                var set = Set<UUID>()
                for c in store.workspace.characters {
                    for rid in c.embeddedRegexIds { set.insert(rid) }
                }
                return set
            }()
            let sessionCharScripts = filteredScripts.filter { script in
                if let oid = script.ownerCharacterId, charIds.contains(oid) { return true }
                return store.workspace.characters.contains(where: { charIds.contains($0.id) && $0.embeddedRegexIds.contains(script.id) })
            }
            let globalOnlyScripts = filteredScripts.filter { script in
                script.ownerCharacterId == nil && !allBoundToAnyChar.contains(script.id)
            }

            List {
                if !sessionCharScripts.isEmpty {
                    Section {
                        ForEach(sessionCharScripts) { script in
                            HStack(spacing: 10) {
                                Toggle("", isOn: Binding(
                                    get: { !script.disabled },
                                    set: { enabled in
                                        var copy = script
                                        copy.disabled = !enabled
                                        store.upsertRegex(copy)
                                    }
                                ))
                                .labelsHidden()
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(script.scriptName)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundColor(script.disabled ? TavoPalette.textTertiary : TavoPalette.textPrimary)
                                        if let oid = script.ownerCharacterId, let owner = store.character(for: oid) {
                                            Text("专属 · \(owner.displayName)")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundColor(TavoPalette.champagne)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(TavoPalette.champagne.opacity(0.14))
                                                .clipShape(Capsule())
                                        }
                                    }
                                    Text(script.findRegex)
                                        .font(.caption2.monospaced())
                                        .foregroundColor(TavoPalette.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    } header: {
                        Text("当前角色专属正则（\(sessionCharScripts.count) 条 · 自动隔离生效）")
                    } footer: {
                        Text("仅展示当前对话角色的专属正则，其他无关角色的专属正则已完全隔离隐藏。")
                    }
                }

                Section {
                    if globalOnlyScripts.isEmpty {
                        Text("暂无全局共享正则（其他角色的专属正则不会串入当前对话）。")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(globalOnlyScripts) { script in
                            let checked = selectedIds.contains(script.id)
                            Button {
                                if checked { selectedIds.remove(script.id) } else { selectedIds.insert(script.id) }
                                Haptics.selection()
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: checked ? "checkmark.square.fill" : "square")
                                        .foregroundColor(checked ? TavoPalette.champagne : TavoPalette.textTertiary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(script.scriptName)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundColor(TavoPalette.textPrimary)
                                        Text(script.findRegex)
                                            .font(.caption2.monospaced())
                                            .foregroundColor(TavoPalette.textSecondary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }
                    }
                } header: {
                    Text("全局共享正则")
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
                        store.showToast("已保存当前对话的全局正则设置")
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                if let s = store.workspace.sessions.first(where: { $0.id == sessionId }) {
                    let globalIds = Set(store.activeGlobalRegexScripts(for: s).map(\.id))
                    if let existing = s.attachedRegexIds {
                        let anyCharOwned = Set(store.workspace.characters.flatMap(\.embeddedRegexIds))
                        let cleaned = existing.filter { id in
                            guard let sc = store.workspace.regexScripts.first(where: { $0.id == id }) else { return false }
                            return sc.ownerCharacterId == nil && !anyCharOwned.contains(id)
                        }
                        selectedIds = Set(cleaned)
                    } else {
                        selectedIds = globalIds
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

// MARK: - 6. Theme & Per-Chat Style Override

private struct SessionThemeOverrideSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let sessionId: UUID

    var body: some View {
        NavigationStack {
            if let idx = store.workspace.sessions.firstIndex(where: { $0.id == sessionId }) {
                Form {
                    Section {
                        if store.workspace.sessions[idx].instantChat {
                            Label("④ 即时聊天 · 本对话已锁定", systemImage: "lock.fill")
                        } else {
                            NavigationLink("主题搭配") { ThemeMixer(sessionID: sessionId) }
                            Picker("主题", selection: $store.workspace.sessions[idx].themeId) {
                                Text("跟随全局默认").tag(UUID?.none)
                                ForEach(store.regularThemes) { t in
                                    Text(t.name).tag(Optional(t.id))
                                }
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
                                        .background(Color.white.opacity(0.08))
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
                                        .background(Color.white.opacity(0.08))
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if store.resolvedTheme(for: store.workspace.sessions[idx]).mix?.bubbles == .blue {
                            Label("即时聊天已锁定气泡样式", systemImage: "lock.fill")
                        } else {
                            Toggle("列表样式（沉浸全宽排版）", isOn: $store.workspace.sessions[idx].useListStyle)
                        }
                        Toggle("显示背景", isOn: $store.workspace.sessions[idx].enableBackground)
                    } header: {
                        Text("当前聊天样式")
                    } footer: {
                        Text("开启后将会覆盖主题默认设置，仅作用于当前聊天。")
                    }
                }
                .navigationTitle("主题样式")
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

// MARK: - 7. Long Memory Sheet

private struct SessionLongMemorySheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let sessionId: UUID

    @State private var isSummarizing: Bool = false

    var body: some View {
        NavigationStack {
            if let idx = store.workspace.sessions.firstIndex(where: { $0.id == sessionId }) {
                let plan = MemoryPlan(store.workspace.sessions[idx])
                let busy = isSummarizing || store.summarizingSessions.contains(sessionId)
                VStack(spacing: 0) {
                    Form {
                        Section {
                            Toggle("启用长记忆", isOn: $store.workspace.sessions[idx].longMemoryEnabled)
                        }

                        Section {
                            Picker("总结模型来源", selection: $store.workspace.sessions[idx].memorySummaryModelSource) {
                                ForEach(MemorySummaryModelSource.allCases, id: \.self) { src in
                                    Text(src.displayTitle).tag(src)
                                }
                            }

                            if store.workspace.sessions[idx].memorySummaryModelSource == .customConnection {
                                Picker("指定总结 API", selection: $store.workspace.sessions[idx].memorySummaryConnectionId) {
                                    Text("跟随剧情生成模型").tag(UUID?.none)
                                    ForEach(store.workspace.apiConnections) { conn in
                                        Text("\(conn.name) (\(conn.modelName))").tag(Optional(conn.id))
                                    }
                                }
                            }

                            if let activeSummaryConn = store.resolvedMemorySummaryConnection(for: store.workspace.sessions[idx]) {
                                HStack {
                                    Text("当前生效模型")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    Spacer()
                                    Text("\(activeSummaryConn.name) · \(activeSummaryConn.modelName)")
                                        .font(.caption)
                                        .foregroundColor(TavoPalette.champagne)
                                        .lineLimit(1)
                                }
                            }
                        } header: {
                            Text("长记忆总结模型")
                        } footer: {
                            Text("可自由选择复用剧情生成模型、复用 HTML 渲染模型，或单独指定一个高速便宜的长上下文模型专门做记忆提炼。")
                        }

                        Section {
                            MemoryTimingView(first: $store.workspace.sessions[idx].firstSummaryTurn,
                                             interval: $store.workspace.sessions[idx].autoSummaryInterval)
                            Text("每次发言、上帝模式的场景事件或发送认知修改计一轮。群聊接话和重新生成不重复计数。首次提取只对还没有摘要的分支生效。")
                                .font(.caption).foregroundStyle(.secondary)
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
                                            .foregroundColor(TavoPalette.textPrimary)
                                        Text(busy ? "正在提取…" : (!store.workspace.sessions[idx].longMemoryEnabled ? "自动提取已关闭" : (plan.due ? "已达提取条件，关闭设置后检查" : "本分支进度 \(plan.progress)/\(plan.threshold) 轮")))
                                            .font(.caption2)
                                            .foregroundColor(TavoPalette.textSecondary)
                                    }
                                    Spacer()
                                    if busy {
                                        ProgressView()
                                    } else {
                                        Image(systemName: "sparkles")
                                            .foregroundColor(TavoPalette.champagne)
                                    }
                                }
                            }
                            .disabled(busy || store.isGeneratingSessionIds.contains(sessionId))
                        }

                        Section {
                            TextEditor(text: Binding(
                                get: { store.workspace.sessions[idx].branchMemorySummary },
                                set: { store.saveManualMemorySummary(in: sessionId, content: $0) }
                            ))
                                .frame(minHeight: 170)
                        } header: {
                            Text("长记忆内容")
                        } footer: {
                            let lineCount = store.workspace.sessions[idx].branchMemorySummary
                                .components(separatedBy: .newlines)
                                .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                                .count
                            let snapshotCount = store.workspace.sessions[idx].memoryRecords.count
                            Text("可随时手改记忆内容，每行一条，共 \(lineCount) 条（已绑定 \(snapshotCount) 个楼层溯源快照，删楼回溯时自动级联清理）。")
                        }

                        Section {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("总结系统提示词（支持自定义高包容度模板）")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    Spacer()
                                    Button("恢复默认") {
                                        store.workspace.sessions[idx].memorySummaryPrompt = ChatSession.defaultMemorySummaryPrompt
                                        Haptics.selection()
                                    }
                                    .font(.caption2)
                                }
                                TextEditor(text: $store.workspace.sessions[idx].memorySummaryPrompt)
                                    .font(.caption)
                                    .frame(minHeight: 130)
                            }
                        } header: {
                            Text("总结提示词配置")
                        } footer: {
                            Text("默认采用客观中立的虚构文学档案员视角，面对亲密、冲突或高张力剧情以中性大纲方式如实记录进展，减少模型拒答。")
                        }
                    }

                    ChampagnePillButton(title: "保存长记忆（同步设为新对话默认）") {
                        store.syncGlobalDefaults(from: sessionId)
                        store.showToast("长记忆已保存，模型与间隔已记住为新对话默认")
                        dismiss()
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                }
                .onChange(of: store.workspace.sessions[idx].autoSummaryInterval) { _ in store.scheduleSave() }
                .onChange(of: store.workspace.sessions[idx].firstSummaryTurn) { _ in store.scheduleSave() }
                .onDisappear {
                    store.scheduleSave()
                    store.requestDueMemory(sessionId)
                }
                .navigationTitle("长记忆")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("关闭") {
                            store.syncGlobalDefaults(from: sessionId)
                            dismiss()
                        }
                    }
                }
            }
        }
    }
}

// MARK: - 8. Add Character to Group Chat

private struct AddCharacterToSessionSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let sessionId: UUID

    @State private var enterCurrentSceneImmediately: Bool = true

    var body: some View {
        NavigationStack {
            let existing = Set(store.workspace.sessions.first(where: { $0.id == sessionId })?.characterIds ?? [])
            let candidates = store.workspace.characters.filter { !existing.contains($0.id) }
            List {
                Section {
                    Picker("加入后初始位置", selection: $enterCurrentSceneImmediately) {
                        Text("立即进入当前场景").tag(true)
                        Text("先放场外（未入场）").tag(false)
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text("物理隔离保证：新加入的角色绝不会看到加入前的任何历史对话与长记忆总结，仅从入场后的新消息开始可见。")
                }

                if candidates.isEmpty {
                    Text("所有角色都已在当前对话中。")
                        .foregroundColor(.secondary)
                } else {
                    Section("选择要邀请的角色") {
                        ForEach(candidates) { card in
                            Button {
                                let targetScene: String? = enterCurrentSceneImmediately ? nil : ChatSession.offStageSceneId
                                store.addCharacterToSession(sessionId: sessionId, character: card, initialScene: targetScene)
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    AvatarView(fileName: card.displayPortrait, fallbackTitle: card.displayName, size: 40, shape: .circle)
                                    Text(card.displayName)
                                        .foregroundColor(TavoPalette.textPrimary)
                                    Spacer()
                                    Image(systemName: "plus.circle.fill")
                                        .foregroundColor(TavoPalette.champagne)
                                }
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

// MARK: - 9. Chat Stats Dialog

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
                    .font(.system(size: 18, weight: .semibold, design: .serif))
                    .foregroundColor(TavoPalette.textPrimary)
                    .padding(.top, 8)

                HStack(spacing: 18) {
                    AvatarView(fileName: persona.avatarFileName, fallbackTitle: persona.name, size: 58, shape: .circle)
                    Image(systemName: "sparkles")
                        .font(.title3)
                        .foregroundColor(TavoPalette.champagne)
                    AvatarView(fileName: primaryChar?.displayPortrait, fallbackTitle: primaryChar?.displayName ?? session.title, size: 58, shape: .circle)
                }

                VelvetCard {
                    VStack(spacing: 13) {
                        statRow(icon: "calendar", title: "陪伴天数", value: "\(stats.companionDays) 天")
                        Divider().overlay(TavoPalette.dividerDark)
                        statRow(icon: "bubble.left.and.bubble.right", title: "双方消息", value: "\(stats.messageCount) 条")
                        Divider().overlay(TavoPalette.dividerDark)
                        statRow(icon: "character.textbox", title: "互动字数", value: "\(stats.totalCharacters)")
                    }
                }

                ChampagnePillButton(title: "确定") {
                    dismiss()
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(TavoPalette.drawerDark.ignoresSafeArea())
        }
    }

    private func statRow(icon: String, title: String, value: String) -> some View {
        HStack {
            Label(title, systemImage: icon)
                .font(.subheadline)
                .foregroundColor(TavoPalette.textSecondary)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundColor(TavoPalette.textPrimary)
        }
    }
}

// MARK: - 10. Search History Sheet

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
        return session.activeBranchMessages().filter { $0.content.localizedCaseInsensitiveContains(q) }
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
                                        .foregroundColor(TavoPalette.champagne)
                                    Spacer()
                                    Text(msg.createdAt, style: .time)
                                        .font(.caption2)
                                        .foregroundColor(TavoPalette.textTertiary)
                                }
                                Text(msg.content)
                                    .font(.subheadline)
                                    .foregroundColor(TavoPalette.textPrimary)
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

// MARK: - 11. Agent Multi-Request Word Count & Rich HTML Rendering Sheet

private struct SessionLongOutputRenderSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let sessionId: UUID

    private let quickTargets: [(label: String, count: Int)] = [
        ("关闭", 0),
        ("1500 字", 1500),
        ("3000 字", 3000),
        ("5000 字", 5000),
        ("8000 字", 8000),
        ("1 万字", 10000),
        ("5 万字", 50000),
        ("10 万字", 100000)
    ]

    var body: some View {
        NavigationStack {
            if let idx = store.workspace.sessions.firstIndex(where: { $0.id == sessionId }) {
                let preset = store.resolvedPreset(for: store.workspace.sessions[idx])
                let effectiveTarget = store.workspace.sessions[idx].targetMinWordCountOverride
                    ?? (preset.autoContinueEnabled ? preset.targetMinWordCount : 0)
                let effectiveRounds = AutoContinueMerger.roundLimit(
                    target: effectiveTarget, override: store.workspace.sessions[idx].maxAutoContinueRoundsOverride,
                    presetLimit: preset.maxAutoContinueRounds,
                    usePresetLimit: store.workspace.sessions[idx].targetMinWordCountOverride == nil
                )

                VStack(spacing: 0) {
                    Form {
                        Section {
                            Toggle("高级前端渲染（HTML / CSS / SVG / 表格）", isOn: $store.workspace.sessions[idx].enableRichHTMLRendering)
                            Toggle("剥离历史 HTML，严防占用主模型上下文", isOn: $store.workspace.sessions[idx].stripHTMLFromStoryContext)
                        } header: {
                            Text("输出格式渲染与上下文零污染")
                        } footer: {
                            Text("开启上下文保护后，发给写剧情主模型的历史记录会自动过滤 HTML/CSS 代码，只保留纯剧情与最新 1 条极简状态摘要，避免 Token 膨胀。")
                        }

                        Section {
                            Picker("HTML 渲染专用模型", selection: $store.workspace.sessions[idx].htmlRendererConnectionId) {
                                Text("不启用独立模型").tag(UUID?.none)
                                ForEach(store.workspace.apiConnections) { conn in
                                    Text("\(conn.name) (\(conn.modelName))").tag(Optional(conn.id))
                                }
                            }

                            if store.workspace.sessions[idx].htmlRendererConnectionId != nil {
                                Toggle("仅检测到客观场景线索时才请求（强烈推荐）", isOn: $store.workspace.sessions[idx].htmlAutoPreFilterEnabled)
                                Toggle("HTML 输出完毕后激发剧情模型继续写故事", isOn: $store.workspace.sessions[idx].htmlTriggersStoryContinue)

                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text("客观场景渲染提示词")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                        Spacer()
                                        Button("恢复默认") {
                                            store.workspace.sessions[idx].htmlRendererPrompt = ChatSession.defaultHTMLRendererPrompt
                                            Haptics.selection()
                                        }
                                        .font(.caption2)
                                    }
                                    TextEditor(text: $store.workspace.sessions[idx].htmlRendererPrompt)
                                        .font(.caption)
                                        .frame(minHeight: 130)
                                }
                            }
                        } header: {
                            Text("双模型 Agent 协同（客观场景 HTML ↔ 剧情模型）")
                        } footer: {
                            Text("仅在剧情涉及时间表盘、房间布局缩略图、方位位置、无图纯文字艺术字菜单等客观道具时按需生成（日常聊天或亲密尺度自动 <skip/> 静默）；角色卡自带的正则/MVU 状态栏由前端自动渲染，不会与此处的客观视觉卡片重复。")
                        }

                        Section {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(quickTargets, id: \.count) { item in
                                        let active = effectiveTarget == item.count
                                        Button {
                                            store.workspace.sessions[idx].targetMinWordCountOverride = item.count
                                            Haptics.selection()
                                        } label: {
                                            Text(item.label)
                                                .font(.caption.weight(.semibold))
                                                .foregroundColor(active ? TavoPalette.champagneInk : TavoPalette.textPrimary)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 7)
                                                .background(
                                                    Group {
                                                        if active {
                                                            TavoPalette.primaryGradient
                                                        } else {
                                                            TavoPalette.cardElevated
                                                        }
                                                    }
                                                )
                                                .clipShape(Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.vertical, 4)
                            }

                            Stepper(
                                "目标最少字数：\(effectiveTarget == 0 ? "不限制" : "\(effectiveTarget) 字")",
                                value: Binding(
                                    get: { effectiveTarget },
                                    set: { store.workspace.sessions[idx].targetMinWordCountOverride = $0 }
                                ),
                                in: 0...100000,
                                step: 500
                            )

                            Stepper(
                                "最大连续请求轮数：\(effectiveRounds) 轮",
                                value: Binding(
                                    get: { effectiveRounds },
                                    set: { store.workspace.sessions[idx].maxAutoContinueRoundsOverride = $0 }
                                ),
                                in: 1...100
                            )
                            if store.workspace.sessions[idx].maxAutoContinueRoundsOverride != nil {
                                Button("恢复自动分配轮数") {
                                    store.workspace.sessions[idx].maxAutoContinueRoundsOverride = nil
                                }
                            }
                        } header: {
                            Text("Agent 式多次请求长文续写")
                        } footer: {
                            Text("在聊天中输入“输出5万字”可单次指定目标，优先于默认字数。按正文进度自动续写，最多 100 轮。手动设置的会话轮数优先。每次请求可能产生费用，可随时停止。")
                        }
                    }

                    ChampagnePillButton(title: "保存并同步为新对话默认") {
                        store.syncGlobalDefaults(from: sessionId)
                        store.showToast("已更新并记住为新对话默认渲染/长文配置")
                        dismiss()
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                }
                .navigationTitle("长文续写与 HTML 渲染")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("关闭") {
                            store.syncGlobalDefaults(from: sessionId)
                            dismiss()
                        }
                    }
                }
            }
        }
    }
}

// MARK: - 12. Context Window Config & Live Prompt Inspector (Per-Character Perspective)

private struct SessionContextInspectorSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let sessionId: UUID

    @State private var selectedCharacterId: UUID? = nil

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
        NavigationStack {
            if let idx = store.workspace.sessions.firstIndex(where: { $0.id == sessionId }) {
                let session = store.workspace.sessions[idx]
                let groupChars = store.characters(for: session)
                let effectiveCharId = selectedCharacterId ?? groupChars.first?.id
                let preview = store.previewAssembledContext(for: sessionId, asCharacterId: effectiveCharId)
                let normalized = preview.map { LLMClient.normalizeMessages($0.messages, ensureLeadingUserTurn: true) }

                List {
                    if groupChars.count > 1 {
                        Section {
                            Picker("查看角色视角", selection: Binding(
                                get: { effectiveCharId ?? groupChars[0].id },
                                set: { selectedCharacterId = $0 }
                            )) {
                                ForEach(groupChars) { card in
                                    let st = session.characterState(for: card.id)
                                    let sceneTag = ChatSession.displayName(forScene: st.currentScene)
                                    Text("\(card.displayName)（\(st.status.displayTitle) · \(sceneTag)）").tag(card.id)
                                }
                            }
                        } header: {
                            Text("群聊物理视角隔离验证")
                        } footer: {
                            Text("切换不同角色可实时验证：跨房间消息已被物理剔除，且其他角色的 <thought> 内心独白完全不可见。")
                        }
                    }

                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(contextChoices, id: \.label) { item in
                                    let active = store.workspace.sessions[idx].maxContextTokensOverride == item.tokens
                                    Button {
                                        store.workspace.sessions[idx].maxContextTokensOverride = item.tokens
                                        store.workspace.defaultSessionConfig.maxContextTokensOverride = item.tokens
                                        store.scheduleSave()
                                        Haptics.selection()
                                    } label: {
                                        Text(item.label)
                                            .font(.caption.weight(.semibold))
                                            .foregroundColor(active ? TavoPalette.champagneInk : TavoPalette.textPrimary)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 7)
                                            .background(
                                                Group {
                                                    if active {
                                                        TavoPalette.primaryGradient
                                                    } else {
                                                        TavoPalette.cardElevated
                                                    }
                                                }
                                            )
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 4)
                        }

                        if let preview = preview {
                            HStack {
                                Text("历史记录携带情况")
                                Spacer()
                                Text("\(preview.includedHistoryCount) / \(preview.totalHistoryCount) 条")
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                    .foregroundColor(TavoPalette.champagne)
                            }
                            HStack {
                                Text("预估本次请求 Token")
                                Spacer()
                                Text("~\(preview.estimatedPromptTokens) / \(preview.effectiveContextLimit)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundColor(.secondary)
                            }
                        }
                    } header: {
                        Text("上下文窗口上限")
                    } footer: {
                        Text("已启用单条 System 合并与角色交替规范化，并设历史保底预算，确保 DeepSeek / Claude / Gemini 及各类中转接口完整接收对话上下文。")
                    }

                    if let normalized = normalized {
                        if !normalized.systemPrompt.isEmpty {
                            Section("实际发送 · SYSTEM（合并为 1 条）") {
                                Text(normalized.systemPrompt)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(12)
                            }
                        }

                        Section("实际发送 · 对话上下文（共 \(normalized.dialogue.count) 轮）") {
                            ForEach(Array(normalized.dialogue.enumerated()), id: \.offset) { index, msg in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text("#\(index + 1) · \(msg.role.rawValue.uppercased())")
                                            .font(.caption2.bold().monospaced())
                                            .foregroundColor(msg.role == .user ? TavoPalette.champagne : TavoPalette.plumMuted)
                                        Spacer()
                                        Text("~\(LorebookMatcher.estimateTokens(msg.content)) tok")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundColor(.secondary)
                                    }
                                    Text(msg.content)
                                        .font(.caption)
                                        .foregroundColor(TavoPalette.textPrimary)
                                        .lineLimit(6)
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                }
                .navigationTitle("上下文与视角透视")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("完成") { dismiss() }
                    }
                }
            }
        }
    }
}

// MARK: - 13. Group Chat Director, Live Roster States, Scenes & Variables Console

private struct SessionGroupDirectorSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let sessionId: UUID

    @State private var newSceneDraft: String = ""

    var body: some View {
        NavigationStack {
            if let idx = store.workspace.sessions.firstIndex(where: { $0.id == sessionId }) {
                let session = store.workspace.sessions[idx]
                let groupChars = store.characters(for: session)

                Form {
                    Section {
                        Picker("叙事人称模式", selection: $store.workspace.sessions[idx].narrativePOV) {
                            ForEach(NarrativePOV.allCases, id: \.self) { pov in
                                Text(pov.displayTitle).tag(pov)
                            }
                        }
                    } header: {
                        Text("角色代入人称（单聊与群聊通用）")
                    } footer: {
                        Text("默认「第一人称（我 / 你）」会在系统指令最顶部与回复末尾双向强制锁定，即使角色卡开场白或预设是第三人称，也会强行让角色以「我」自称、「你」称呼玩家，杜绝第三人称旁白感。")
                    }

                    Section {
                        Picker("发言驱动模式", selection: $store.workspace.sessions[idx].speakingMode) {
                            ForEach(GroupSpeakingMode.allCases, id: \.self) { mode in
                                Text(mode.displayTitle).tag(mode)
                            }
                        }

                        Stepper(
                            "单轮最大 AI 连续接话：\(store.workspace.sessions[idx].maxAutoTurns) 轮",
                            value: $store.workspace.sessions[idx].maxAutoTurns,
                            in: 1...8
                        )

                        Picker("导演仲裁专用模型", selection: $store.workspace.sessions[idx].directorConnectionId) {
                            Text("跟随剧情主模型").tag(UUID?.none)
                            ForEach(store.workspace.apiConnections) { conn in
                                Text("\(conn.name) (\(conn.modelName))").tag(Optional(conn.id))
                            }
                        }
                    } header: {
                        Text("导演模型与发言编排")
                    } footer: {
                        Text("导演模型负责判定角色生死/昏迷/禁言、房间移动与下一位发言人；后端代码层会对非存活或不在场角色实施硬拦截，绝不诈尸发言。")
                    }

                    Section {
                        let headcount = session.sceneHeadcount()
                        let presentNames = groupChars.filter { card in
                            let st = session.characterState(for: card.id)
                            return st.isActive && st.status == .alive && st.currentScene == session.userCurrentScene
                        }.map(\.displayName)
                        let absentDescriptions = groupChars.compactMap { card -> String? in
                            let st = session.characterState(for: card.id)
                            if st.isActive && st.status == .alive && st.currentScene == session.userCurrentScene {
                                return nil
                            }
                            let tag = !st.isActive ? "停用" : (st.status != .alive ? st.status.displayTitle : ChatSession.displayName(forScene: st.currentScene))
                            return "\(card.displayName)（\(tag)）"
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("当前场景精确人数")
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Text(session.observing ? "共 \(headcount.total) 位角色" : "共 \(headcount.total) 人（\(headcount.characters) 角色 + 你）")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(TavoPalette.champagne)
                            }
                            Text(session.observing ? "在场名单：" + presentNames.joined(separator: "、") : "在场名单：你\(presentNames.isEmpty ? "（当前独自一人）" : "、" + presentNames.joined(separator: "、"))")
                                .font(.caption)
                                .foregroundColor(TavoPalette.textSecondary)
                            if !absentDescriptions.isEmpty {
                                Text("不在场（物理隔离）：\(absentDescriptions.joined(separator: "、"))")
                                    .font(.caption2)
                                    .foregroundColor(TavoPalette.textTertiary)
                            }
                        }
                        .padding(.vertical, 2)

                        Picker("玩家当前所在场景", selection: Binding(
                            get: { store.workspace.sessions[idx].userCurrentScene },
                            set: { store.setUserScene(in: sessionId, scene: $0) }
                        )) {
                            ForEach(session.knownScenes, id: \.self) { scene in
                                let cnt = session.sceneHeadcount(inScene: scene)
                                Text("\(ChatSession.displayName(forScene: scene))（\(cnt.characters) 角色在场）").tag(scene)
                            }
                        }

                        HStack(spacing: 8) {
                            TextField("新增房间/场景名（如：卧室、地下室）", text: $newSceneDraft)
                            Button("添加") {
                                let name = newSceneDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !name.isEmpty else { return }
                                store.addScene(in: sessionId, sceneName: name)
                                newSceneDraft = ""
                            }
                            .disabled(newSceneDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    } header: {
                        Text("当前场景人数与空间隔离")
                    } footer: {
                        Text("不同场景与「场外（未入场）」中的消息物理隔离：只有发话瞬间处于同一场景且存活的角色才会收到该消息；后续进入场景的角色也绝不会看见入场前的对话。")
                    }

                    Section {
                        if groupChars.isEmpty {
                            Text("当前会话尚未添加角色。")
                                .foregroundColor(.secondary)
                        } else {
                            ForEach(groupChars) { card in
                                let st = session.characterState(for: card.id)
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(spacing: 10) {
                                        AvatarView(fileName: card.displayPortrait, fallbackTitle: card.displayName, size: 34, shape: .circle)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(card.displayName)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundColor(TavoPalette.textPrimary)
                                            if !st.lastStatusReason.isEmpty {
                                                Text(st.lastStatusReason)
                                                    .font(.caption2)
                                                    .foregroundColor(TavoPalette.textSecondary)
                                                    .lineLimit(2)
                                            }
                                        }
                                        Spacer()
                                        Toggle("启用", isOn: Binding(
                                            get: { st.isActive },
                                            set: { store.updateCharacterState(in: sessionId, characterId: card.id, isActive: $0) }
                                        ))
                                        .labelsHidden()
                                    }

                                    HStack(spacing: 10) {
                                        Picker("状态", selection: Binding(
                                            get: { st.status },
                                            set: { store.updateCharacterState(in: sessionId, characterId: card.id, status: $0) }
                                        )) {
                                            ForEach(CharacterLifeStatus.allCases, id: \.self) { status in
                                                Text(status.displayTitle).tag(status)
                                            }
                                        }
                                        .pickerStyle(.menu)

                                        Spacer()

                                        Picker("所在场景", selection: Binding(
                                            get: { st.currentScene },
                                            set: { store.updateCharacterState(in: sessionId, characterId: card.id, scene: $0) }
                                        )) {
                                            Text("场外（未入场）").tag(ChatSession.offStageSceneId)
                                            ForEach(session.knownScenes, id: \.self) { scene in
                                                Text(ChatSession.displayName(forScene: scene)).tag(scene)
                                            }
                                        }
                                        .pickerStyle(.menu)
                                    }
                                    .font(.caption)
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    } header: {
                        Text("全员实时状态（支持随删楼/分支回溯）")
                    }

                    Section {
                        Button {
                            WebViewScriptDiagStore.shared.clear()
                            store.ensureMVUInitialized(forSessionId: sessionId, forceRecompute: true)
                            store.showToast("已重新解析 [InitVar] 并回放全楼层变量更新")
                        } label: {
                            Label("重新解析 [InitVar] 与状态栏变量", systemImage: "arrow.triangle.2.circlepath")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(TavoPalette.champagne)
                        }

                        let diagSummary = store.mvuDiagnosticsSummary(for: sessionId)
                        if !diagSummary.isEmpty {
                            Text(diagSummary)
                                .font(.caption2.monospaced())
                                .foregroundColor(TavoPalette.textSecondary)
                        }

                        let jsLogs = WebViewScriptDiagStore.shared.recentLogs()
                        if !jsLogs.isEmpty {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("最近前端状态栏脚本诊断：")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundColor(.orange)
                                ForEach(jsLogs.suffix(3), id: \.self) { line in
                                    Text("• \(line)")
                                        .font(.caption2.monospaced())
                                        .foregroundColor(.orange.opacity(0.9))
                                }
                            }
                        }

                        if session.chatVariables.isEmpty {
                            Text("当前暂无会话变量（使用 {{setvar::key::value}} 或 MVU [InitVar]/<UpdateVariable> 写入后会随楼层快照自动回溯）。")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        } else {
                            ForEach(session.chatVariables.keys.sorted(), id: \.self) { key in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(key)
                                        .font(.caption.monospaced())
                                        .foregroundColor(TavoPalette.champagne)
                                    Text(session.chatVariables[key] ?? "")
                                        .font(.caption2.monospaced())
                                        .foregroundColor(TavoPalette.textPrimary)
                                        .lineLimit(8)
                                }
                            }
                        }
                    } header: {
                        Text("当前会话变量快照（MVU stat_data / 好感度）")
                    }
                }
                .navigationTitle("群聊导演与状态台")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("完成") {
                            store.syncGlobalDefaults(from: sessionId)
                            dismiss()
                        }
                    }
                }
                .onDisappear {
                    store.syncGlobalDefaults(from: sessionId)
                }
            }
        }
    }
}
