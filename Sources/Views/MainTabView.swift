import SwiftUI

enum MainFullScreenRoute: Identifiable {
    case apiConnections
    case characters
    case moreHub

    var id: String {
        switch self {
        case .apiConnections: return "api"
        case .characters: return "characters"
        case .moreHub: return "more"
        }
    }
}

struct MainTabView: View {
    @EnvironmentObject private var store: TavernStore

    @State private var showLeftDrawer: Bool = false
    @State private var showRightDrawer: Bool = false
    @State private var activeModalRoute: MainFullScreenRoute?
    @State private var highlightedMessageId: UUID?
    @State private var showingNewChatPicker: Bool = false
    @State private var showingGroupCreator: Bool = false
    @State private var showingJSONLImporter: Bool = false

    private var activeSessionId: UUID? {
        store.currentActiveSessionId
    }

    private var isAnyDrawerOpen: Bool {
        showLeftDrawer || showRightDrawer
    }

    var body: some View {
        GeometryReader { geo in
            let drawerWidth = min(geo.size.width * 0.82, 326)

            ZStack {
                TavoPalette.surfaceDark.ignoresSafeArea()

                // Primary chat canvas with subtle physical scale-back when a drawer opens
                Group {
                    if let sid = activeSessionId {
                        ChatRoomView(
                            sessionId: sid,
                            highlightedMessageId: $highlightedMessageId,
                            onOpenLeftDrawer: { openLeftDrawer() },
                            onOpenRightDrawer: { openRightDrawer() }
                        )
                    } else {
                        NavigationStack {
                            EmptyStateCard(
                                icon: "sparkles",
                                title: "私人邻域",
                                subtitle: "选择一个角色开启对话，或把角色卡放入「文件 › 我的 iPhone › 私人邻域 › 角色卡」一键扫描导入。",
                                actionTitle: "浏览角色库"
                            ) {
                                activeModalRoute = .characters
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(TavoPalette.ambientCanvasGradient.ignoresSafeArea())
                            .navigationTitle("私人邻域")
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .navigationBarLeading) {
                                    Button(action: openLeftDrawer) {
                                        Image(systemName: "line.3.horizontal")
                                            .foregroundColor(TavoPalette.textPrimary)
                                    }
                                }
                            }
                        }
                    }
                }
                .scaleEffect(isAnyDrawerOpen ? 0.96 : 1.0)
                .clipShape(RoundedRectangle(cornerRadius: isAnyDrawerOpen ? 24 : 0, style: .continuous))
                .animation(.spring(response: 0.30, dampingFraction: 0.86), value: isAnyDrawerOpen)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 36, coordinateSpace: .local)
                        .onEnded { value in
                            let dx = value.translation.width
                            let dy = abs(value.translation.height)
                            let screenWidth = UIScreen.main.bounds.width
                            let startedAtLeftEdge = value.startLocation.x < 44
                            let startedAtRightEdge = value.startLocation.x > screenWidth - 44
                            guard abs(dx) > 64 && abs(dx) > dy * 2.0 else { return }
                            if dx > 0 && startedAtLeftEdge && !showLeftDrawer && !showRightDrawer {
                                openLeftDrawer()
                            } else if dx < 0 && startedAtRightEdge && !showLeftDrawer && !showRightDrawer && activeSessionId != nil {
                                openRightDrawer()
                            }
                        }
                )

                // Soft dim backdrop
                if isAnyDrawerOpen {
                    Color.black.opacity(0.56)
                        .ignoresSafeArea()
                        .onTapGesture { closeDrawers() }
                        .transition(.opacity)
                        .zIndex(10)
                }

                // Left Drawer
                if showLeftDrawer {
                    HStack(spacing: 0) {
                        LeftDrawerView(
                            onSelectSession: { sid in
                                store.selectSession(sid)
                                closeDrawers()
                            },
                            onNewSingleChat: {
                                closeDrawers()
                                showingNewChatPicker = true
                            },
                            onNewGroupChat: {
                                closeDrawers()
                                showingGroupCreator = true
                            },
                            onImportHistory: {
                                closeDrawers()
                                showingJSONLImporter = true
                            },
                            onOpenRoute: { route in
                                closeDrawers()
                                activeModalRoute = route
                            }
                        )
                        .frame(width: drawerWidth)
                        .background(TavoPalette.drawerDark.ignoresSafeArea())
                        .overlay(alignment: .trailing) {
                            Rectangle()
                                .fill(TavoPalette.hairline)
                                .frame(width: 0.6)
                                .ignoresSafeArea()
                        }
                        Spacer(minLength: 0)
                    }
                    .transition(.move(edge: .leading))
                    .zIndex(20)
                }

                // Right Drawer
                if showRightDrawer, let sid = activeSessionId {
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        RightSessionDrawerView(
                            sessionId: sid,
                            onCloseDrawer: { closeDrawers() },
                            onJumpToMessage: { msgId in
                                highlightedMessageId = msgId
                                closeDrawers()
                            }
                        )
                        .frame(width: drawerWidth)
                        .background(TavoPalette.drawerDark.ignoresSafeArea())
                        .overlay(alignment: .leading) {
                            Rectangle()
                                .fill(TavoPalette.hairline)
                                .frame(width: 0.6)
                                .ignoresSafeArea()
                        }
                    }
                    .transition(.move(edge: .trailing))
                    .zIndex(20)
                }

                // Refined dark glass toast
                if let toast = store.toast {
                    VStack {
                        HStack(spacing: 9) {
                            Image(systemName: toast.isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                                .font(.subheadline)
                                .foregroundColor(toast.isError ? Color(hex: "#F59E0B") : TavoPalette.champagne)
                            Text(toast.message)
                                .font(.footnote.weight(.medium))
                                .foregroundColor(TavoPalette.textPrimary)
                                .lineLimit(3)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .background(TavoPalette.cardElevated.opacity(0.96))
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .stroke(TavoPalette.champagne.opacity(toast.isError ? 0.25 : 0.35), lineWidth: 0.7)
                        )
                        .shadow(color: .black.opacity(0.45), radius: 14, x: 0, y: 6)
                        .padding(.top, 10)
                        .padding(.horizontal, 18)
                        Spacer()
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(99)
                }
            }
        }
        .preferredColorScheme(.dark)
        .fullScreenCover(item: $activeModalRoute) { route in
            switch route {
            case .apiConnections:
                NavigationStack {
                    APIConnectionListView()
                        .toolbar {
                            ToolbarItem(placement: .navigationBarLeading) {
                                Button { activeModalRoute = nil } label: {
                                    Image(systemName: "chevron.left")
                                        .foregroundColor(TavoPalette.textPrimary)
                                }
                            }
                        }
                }
                .preferredColorScheme(.dark)

            case .characters:
                CharacterLibraryView(
                    onDismiss: { activeModalRoute = nil },
                    onStartSession: { newSession in
                        store.selectSession(newSession.id)
                        activeModalRoute = nil
                    }
                )
                .preferredColorScheme(.dark)

            case .moreHub:
                MoreHubView(
                    onDismiss: { activeModalRoute = nil },
                    onStartSession: { newSession in
                        store.selectSession(newSession.id)
                        activeModalRoute = nil
                    }
                )
                .preferredColorScheme(.dark)
            }
        }
        .sheet(isPresented: $showingNewChatPicker) {
            DrawerPickCharacterSheet { card, start in
                _ = store.createSession(for: card, start: start)
            }
            .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showingGroupCreator) {
            DrawerCreateGroupSheet { title, cards, initialPresentIds, start in
                _ = store.createGroupSession(
                    title: title,
                    characters: cards,
                    initiallyPresentCharacterIds: initialPresentIds, start: start
                )
            }
            .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showingJSONLImporter) {
            TavernFilePicker(allowsMultipleSelection: true) { urls in
                Task {
                    for u in urls {
                        await store.handleIncomingFileURL(u)
                    }
                }
            }
        }
    }

    private func openLeftDrawer() {
        store.refreshPendingFolderCount()
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            showRightDrawer = false
            showLeftDrawer = true
        }
        Haptics.light()
    }

    private func openRightDrawer() {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            showLeftDrawer = false
            showRightDrawer = true
        }
        Haptics.light()
    }

    private func closeDrawers() {
        withAnimation(.spring(response: 0.25, dampingFraction: 0.88)) {
            showLeftDrawer = false
            showRightDrawer = false
        }
    }
}

// MARK: - Left Drawer

private enum LeftChatFilter: String, CaseIterable {
    case all = "全部聊天"
    case pinned = "置顶聊天"
    case group = "群聊会话"
}

private struct LeftDrawerView: View {
    @EnvironmentObject private var store: TavernStore
    @State private var pendingLaunch: ChatLaunch?
    @State private var filter: LeftChatFilter = .all

    let onSelectSession: (UUID) -> Void
    let onNewSingleChat: () -> Void
    let onNewGroupChat: () -> Void
    let onImportHistory: () -> Void
    let onOpenRoute: (MainFullScreenRoute) -> Void

    private var filteredSessions: [ChatSession] {
        let base = store.workspace.sessions.filter { session in
            switch filter {
            case .all: return true
            case .pinned: return session.isPinned
            case .group: return session.isGroupChat
            }
        }
        return base.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Editorial serif brand header
            HStack(alignment: .center, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(TavoPalette.champagne.opacity(0.14))
                        .frame(width: 32, height: 32)
                    Image(systemName: "moon.stars.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(TavoPalette.champagne)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("私人邻域")
                        .font(.system(size: 20, weight: .semibold, design: .serif))
                        .foregroundStyle(TavoPalette.brandTextGradient)
                    Text("v2.0 · 本地私密酒馆")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(TavoPalette.textTertiary)
                }
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 14)

            // Quick notification banner when new files are dropped into Files › 私人邻域
            if store.pendingFolderImportCount > 0 {
                Button {
                    _ = store.scanDedicatedFolders()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "folder.badge.plus")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(TavoPalette.champagne)
                        Text("专属文件夹发现 \(store.pendingFolderImportCount) 个新文件")
                            .font(.caption.weight(.medium))
                            .foregroundColor(TavoPalette.textPrimary)
                        Spacer()
                        Text("导入")
                            .font(.caption2.weight(.bold))
                            .foregroundColor(TavoPalette.champagneInk)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(TavoPalette.primaryGradient)
                            .clipShape(Capsule())
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(TavoPalette.champagne.opacity(0.10))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(TavoPalette.champagne.opacity(0.28), lineWidth: 0.6)
                    )
                }
                .buttonStyle(ScalePressButtonStyle())
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
            }

            // Filter & New chat bar
            HStack {
                Menu {
                    ForEach(LeftChatFilter.allCases, id: \.self) { item in
                        Button {
                            filter = item
                            Haptics.selection()
                        } label: {
                            HStack {
                                Text(item.rawValue)
                                if filter == item { Image(systemName: "checkmark") }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(filter.rawValue)
                            .font(.footnote.weight(.semibold))
                            .foregroundColor(TavoPalette.textSecondary)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(TavoPalette.textTertiary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(TavoPalette.cardDark)
                    .clipShape(Capsule())
                }

                Spacer()

                Menu {
                    Button(action: onNewSingleChat) {
                        Label("新建单人对话", systemImage: "plus.bubble")
                    }
                    Button(action: onNewGroupChat) {
                        Label("新建多角色群聊", systemImage: "person.3")
                    }
                    Divider()
                    Button(action: onImportHistory) {
                        Label("导入聊天记录 (.jsonl)", systemImage: "square.and.arrow.down")
                    }
                    Button {
                        _ = store.scanDedicatedFolders()
                    } label: {
                        Label("扫描「私人邻域」专属文件夹", systemImage: "folder.badge.gearshape")
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(TavoPalette.champagne)
                        .frame(width: 30, height: 30)
                        .background(TavoPalette.cardDark)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(TavoPalette.hairline, lineWidth: 0.6))
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)

            Divider().overlay(TavoPalette.dividerDark)

            // Session list
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 6) {
                    if filteredSessions.isEmpty {
                        Text("暂无会话")
                            .font(.caption)
                            .foregroundColor(TavoPalette.textTertiary)
                            .padding(.top, 42)
                    } else {
                        ForEach(filteredSessions) { session in
                            let isCurrent = store.currentActiveSessionId == session.id
                            let primaryChar = store.character(for: session.primaryCharacterId)
                            HStack(spacing: 11) {
                                // Subtle warm gold bar for active session
                                Capsule()
                                    .fill(isCurrent ? TavoPalette.champagne : Color.clear)
                                    .frame(width: 3, height: 26)

                                Button {
                                    onSelectSession(session.id)
                                } label: {
                                    HStack(spacing: 10) {
                                        AvatarView(
                                            fileName: primaryChar?.avatarFileName,
                                            fallbackTitle: session.title,
                                            size: 40,
                                            shape: .rounded
                                        )
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 4) {
                                                if session.isPinned {
                                                    Image(systemName: "pin.fill")
                                                        .font(.system(size: 9))
                                                        .foregroundColor(TavoPalette.champagne)
                                                }
                                                Text(session.title)
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundColor(isCurrent ? TavoPalette.champagneSoft : TavoPalette.textPrimary)
                                                    .lineLimit(1)
                                            }
                                            Text(session.lastPreviewText)
                                                .font(.caption)
                                                .foregroundColor(TavoPalette.textSecondary)
                                                .lineLimit(1)
                                        }
                                        Spacer(minLength: 4)
                                    }
                                }
                                .buttonStyle(.plain)

                                Menu {
                                    Button {
                                        store.togglePinSession(id: session.id)
                                    } label: {
                                        Label(session.isPinned ? "取消置顶" : "置顶会话", systemImage: session.isPinned ? "pin.slash" : "pin")
                                    }
                                    Button {
                                        pendingLaunch = ChatLaunch { start in
                                            if let created = store.restartSession(session.id, start: start) { onSelectSession(created.id) }
                                        }
                                    } label: {
                                        Label("重开一轮对话", systemImage: "arrow.counterclockwise")
                                    }
                                    Divider()
                                    Button(role: .destructive) {
                                        store.deleteSession(id: session.id)
                                    } label: {
                                        Label("移至最近删除", systemImage: "trash")
                                    }
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .font(.caption)
                                        .foregroundColor(TavoPalette.textTertiary)
                                        .frame(width: 26, height: 30)
                                }
                            }
                            .padding(.trailing, 8)
                            .padding(.leading, 6)
                            .padding(.vertical, 8)
                            .background(isCurrent ? TavoPalette.cardDark : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(isCurrent ? TavoPalette.hairline : Color.clear, lineWidth: 0.6)
                            )
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 10)
            }

            Divider().overlay(TavoPalette.dividerDark)

            // Bottom 3 clean shortcuts
            HStack(spacing: 8) {
                drawerBottomShortcut(icon: "link", title: "聊天 API") {
                    onOpenRoute(.apiConnections)
                }
                drawerBottomShortcut(icon: "person.2", title: "角色") {
                    onOpenRoute(.characters)
                }
                drawerBottomShortcut(icon: "square.grid.2x2", title: "更多") {
                    onOpenRoute(.moreHub)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .chatLaunchSheet($pendingLaunch)
    }

    private func drawerBottomShortcut(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(TavoPalette.textPrimary)
                Text(title)
                    .font(.caption2.weight(.medium))
                    .foregroundColor(TavoPalette.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(TavoPalette.cardDark)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(TavoPalette.hairline, lineWidth: 0.5)
            )
        }
        .buttonStyle(ScalePressButtonStyle())
    }
}

private struct DrawerPickCharacterSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    @State private var pendingLaunch: ChatLaunch?
    let onSelect: (CharacterCard, ChatStart) -> Void

    var body: some View {
        NavigationStack {
            List(store.workspace.characters) { card in
                Button {
                    pendingLaunch = ChatLaunch { start in
                        dismiss()
                        onSelect(card, start)
                    }
                } label: {
                    HStack(spacing: 12) {
                        AvatarView(fileName: card.avatarFileName, fallbackTitle: card.displayName, size: 44, shape: .rounded)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(card.displayName)
                                .font(.headline)
                                .foregroundColor(TavoPalette.textPrimary)
                            Text(card.personality.isEmpty ? card.description : card.personality)
                                .font(.caption)
                                .foregroundColor(TavoPalette.textSecondary)
                                .lineLimit(2)
                            let loreCount = card.allBoundLorebookIds.count
                            let regexCount = store.regexScripts(ownedBy: card.id).count
                            if loreCount > 0 || regexCount > 0 {
                                Text("自动绑定：\(loreCount > 0 ? "\(loreCount) 本世界书" : "")\(loreCount > 0 && regexCount > 0 ? " · " : "")\(regexCount > 0 ? "\(regexCount) 条专属正则" : "")")
                                    .font(.caption2.weight(.medium))
                                    .foregroundColor(TavoPalette.champagne)
                            }
                        }
                    }
                }
            }
            .chatLaunchSheet($pendingLaunch)
            .navigationTitle("选择角色开聊")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }
}

private struct DrawerCreateGroupSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss

    @State private var groupTitle: String = ""
    @State private var selectedIds: Set<UUID> = []
    @State private var offStageIds: Set<UUID> = []
    @State private var pendingLaunch: ChatLaunch?
    let onCreate: (String, [CharacterCard], Set<UUID>, ChatStart) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("群聊名称") {
                    TextField("例如：雾港酒馆夜谈（留空自动命名）", text: $groupTitle)
                }
                Section {
                    let presentCount = selectedIds.subtracting(offStageIds).count
                    if !selectedIds.isEmpty {
                        HStack {
                            Text("开场默认场景人数")
                                .font(.caption.weight(.semibold))
                            Spacer()
                            Text("共 \(presentCount + 1) 人（\(presentCount) 角色 + 你）")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(TavoPalette.champagne)
                        }
                    }

                    ForEach(store.workspace.characters) { card in
                        let isSelected = selectedIds.contains(card.id)
                        let isOffStage = offStageIds.contains(card.id)
                        let loreCount = card.allBoundLorebookIds.count
                        let regexCount = store.regexScripts(ownedBy: card.id).count
                        HStack(spacing: 12) {
                            Button {
                                if isSelected {
                                    selectedIds.remove(card.id)
                                    offStageIds.remove(card.id)
                                } else {
                                    selectedIds.insert(card.id)
                                }
                                Haptics.selection()
                            } label: {
                                HStack(spacing: 12) {
                                    AvatarView(fileName: card.avatarFileName, fallbackTitle: card.displayName, size: 38, shape: .circle)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(card.displayName)
                                            .foregroundColor(TavoPalette.textPrimary)
                                        if loreCount > 0 || regexCount > 0 {
                                            Text("自动绑定并隔离：\(loreCount) 本世界书 · \(regexCount) 条正则")
                                                .font(.caption2)
                                                .foregroundColor(TavoPalette.champagne)
                                        }
                                    }
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)

                            if isSelected {
                                Button {
                                    if isOffStage {
                                        offStageIds.remove(card.id)
                                    } else {
                                        offStageIds.insert(card.id)
                                    }
                                    Haptics.selection()
                                } label: {
                                    Text(isOffStage ? "初始场外" : "初始在场")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundColor(isOffStage ? TavoPalette.textSecondary : TavoPalette.champagneInk)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(isOffStage ? Color.white.opacity(0.08) : TavoPalette.champagne)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }

                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .foregroundColor(isSelected ? TavoPalette.champagne : TavoPalette.textTertiary)
                                .onTapGesture {
                                    if isSelected {
                                        selectedIds.remove(card.id)
                                        offStageIds.remove(card.id)
                                    } else {
                                        selectedIds.insert(card.id)
                                    }
                                    Haptics.selection()
                                }
                        }
                    }
                } header: {
                    Text("选择参与角色与开场在场状态（至少 2 位）")
                } footer: {
                    Text("标记为「初始场外」的角色不会听见开场白及入场前的全部对话；各角色绑定的专属世界书与正则将按发言角色严格隔离。")
                }
            }
            .navigationTitle("新建多角色群聊")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("创建") {
                        let chosen = store.workspace.characters.filter { selectedIds.contains($0.id) }
                        let initialPresent = selectedIds.subtracting(offStageIds)
                        pendingLaunch = ChatLaunch { start in
                            dismiss()
                            onCreate(groupTitle, chosen, initialPresent, start)
                        }
                    }
                    .disabled(selectedIds.count < 2)
                }
            }
            .chatLaunchSheet($pendingLaunch)
        }
    }
}
