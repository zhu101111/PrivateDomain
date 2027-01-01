import SwiftUI

enum MainFullScreenRoute: Identifiable {
    case apiConnections
    case characters
    case beautyGallery
    case moreHub

    var id: String {
        switch self {
        case .apiConnections: return "api"
        case .characters: return "characters"
        case .beautyGallery: return "gallery"
        case .moreHub: return "more"
        }
    }
}

struct MainTabView: View {
    @EnvironmentObject private var store: TavernStore

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var canvasStyle: ColorScheme {
        guard !isAnyDrawerOpen, let id = activeSessionId,
              let session = store.workspace.sessions.first(where: { $0.id == id }) else { return .dark }
        return store.resolvedTheme(for: session).canvasIsLight ? .light : .dark
    }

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
                (canvasStyle == .light ? Color.white : TavoPalette.surfaceDark).ignoresSafeArea()

                // Primary chat canvas with subtle physical scale-back when a drawer opens
                Group {
                    if let sid = activeSessionId {
                        ChatRoomView(
                            sessionId: sid,
                            highlightedMessageId: $highlightedMessageId,
                            onOpenLeftDrawer: { openLeftDrawer() },
                            onOpenRightDrawer: { openRightDrawer() }
                        )
                        .id(sid)
                    } else {
                        NavigationStack {
                            EmptyStateCard(
                                icon: "moon.stars.fill",
                                title: "开启新对话",
                                subtitle: "选择一个角色开启对话，或把角色卡放入「文件 › 我的 iPhone › 私人邻域 › 角色卡」一键扫描导入。",
                                actionTitle: "浏览角色库"
                            ) {
                                activeModalRoute = .characters
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background {
                                Color.clear.overlay {
                                    Image("MistHarbor").resizable().scaledToFill()
                                        .overlay(TavoPalette.surfaceDark.opacity(0.62))
                                }.clipped().ignoresSafeArea()
                            }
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
                .scaleEffect(isAnyDrawerOpen && !reduceMotion ? 0.955 : 1.0)
                .blur(radius: isAnyDrawerOpen && !reduceMotion ? 1.6 : 0)
                .accessibilityHidden(isAnyDrawerOpen)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 36, coordinateSpace: .local)
                        .onEnded { value in
                            let dx = value.translation.width
                            let dy = abs(value.translation.height)
                            let screenWidth = geo.size.width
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
                    Color.black.opacity(0.42)
                        .ignoresSafeArea()
                        .onTapGesture { closeDrawers() }
                        .transition(.opacity)
                        .zIndex(10)
                }

                // Left Drawer (Translucent Liquid Glass)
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
                        .background {
                            ZStack {
                                Rectangle().fill(.ultraThinMaterial)
                                TavoPalette.drawerDark.opacity(0.80)
                            }
                            .ignoresSafeArea()
                        }
                        .overlay(alignment: .trailing) {
                            Rectangle()
                                .fill(Color.white.opacity(0.14))
                                .frame(width: 0.6)
                                .ignoresSafeArea()
                        }
                        .shadow(color: .black.opacity(0.42), radius: 24, x: 8, y: 0)
                        Spacer(minLength: 0)
                    }
                    .transition(.move(edge: .leading))
                    .zIndex(20)
                }

                // Right Drawer (Translucent Liquid Glass)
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
                        .background {
                            ZStack {
                                Rectangle().fill(.ultraThinMaterial)
                                TavoPalette.drawerDark.opacity(0.80)
                            }
                            .ignoresSafeArea()
                        }
                        .overlay(alignment: .leading) {
                            Rectangle()
                                .fill(Color.white.opacity(0.14))
                                .frame(width: 0.6)
                                .ignoresSafeArea()
                        }
                        .shadow(color: .black.opacity(0.42), radius: 24, x: -8, y: 0)
                    }
                    .transition(.move(edge: .trailing))
                    .zIndex(20)
                }

                // Refined floating liquid glass toast
                if let toast = store.toast {
                    VStack {
                        HStack(spacing: 9) {
                            Image(systemName: toast.isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                                .font(.subheadline)
                                .foregroundColor(toast.isError ? TavoPalette.lamplight : TavoPalette.champagne)
                            Text(toast.message)
                                .font(.footnote.weight(.medium))
                                .foregroundColor(TavoPalette.textPrimary)
                                .lineLimit(3)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .liquidGlass(in: Capsule(), tint: TavoPalette.cardElevated, tintOpacity: 0.78, shadowRadius: 16)
                        .padding(.top, 10)
                        .padding(.horizontal, 18)
                        Spacer()
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(99)
                }
            }
        }
        .preferredColorScheme(canvasStyle)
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

            case .beautyGallery:
                BeautyGalleryView()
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
        withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.84)) {
            showRightDrawer = false
            showLeftDrawer = true
        }
        Haptics.light()
    }

    private func openRightDrawer() {
        withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.84)) {
            showLeftDrawer = false
            showRightDrawer = true
        }
        Haptics.light()
    }

    private func closeDrawers() {
        withAnimation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.86)) {
            showLeftDrawer = false
            showRightDrawer = false
        }
    }
}

// MARK: - Left Drawer

private enum LeftChatFilter: String, CaseIterable {
    case all = "全部"
    case pinned = "置顶"
    case group = "群聊"
}

struct LeftDrawerView: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var filterTabNS
    @State private var pendingLaunch: ChatLaunch?
    @State private var filter: LeftChatFilter = .all
    @State private var sessionQuery = ""

    let onSelectSession: (UUID) -> Void
    let onNewSingleChat: () -> Void
    let onNewGroupChat: () -> Void
    let onImportHistory: () -> Void
    let onOpenRoute: (MainFullScreenRoute) -> Void

    private var filteredSessions: [ChatSession] {
        let query = sessionQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let matchingCharacters = query.isEmpty ? Set<UUID>() : Set(store.workspace.characters.compactMap {
            $0.displayName.localizedCaseInsensitiveContains(query) ? $0.id : nil
        })
        let base = store.workspace.sessions.filter { session in
            guard query.isEmpty || session.title.localizedCaseInsensitiveContains(query) ||
                    session.characterIds.contains(where: matchingCharacters.contains) else { return false }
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
            HStack(spacing: 10) {
                Image(systemName: "moon.stars.fill")
                    .font(.title2).foregroundColor(TavoPalette.lamplight)
                Text("私人邻域")
                    .font(.system(.title2, design: .serif, weight: .semibold))
                    .foregroundColor(TavoPalette.textPrimary)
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
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundColor(TavoPalette.champagneInk)
                        .frame(width: 36, height: 36)
                        .background(TavoPalette.primaryGradient, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("新建对话或导入")
            }
            .padding(.leading, 19).padding(.trailing, 12)
            .padding(.top, 12).padding(.bottom, 18)
            .background {
                Color.clear.overlay {
                    Image("MistHarbor").resizable().scaledToFill()
                }
                .clipped()
                .overlay(LinearGradient(colors: [TavoPalette.drawerDark.opacity(0.3), TavoPalette.drawerDark],
                                        startPoint: .top, endPoint: .bottom))
                .ignoresSafeArea(edges: .top)
            }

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

            HStack(spacing: 2) {
                ForEach(LeftChatFilter.allCases, id: \.self) { item in
                    let selected = filter == item
                    Button {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.78)) {
                            filter = item
                        }
                        Haptics.selection()
                    } label: {
                        Text(item.rawValue)
                            .font(.subheadline.weight(selected ? .semibold : .medium))
                            .foregroundColor(selected ? .white : TavoPalette.textSecondary)
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .background {
                                if selected {
                                    Capsule()
                                        .fill(Color.white.opacity(0.15))
                                        .overlay(
                                            Capsule()
                                                .strokeBorder(TavoPalette.glassSpecularRim, lineWidth: 0.65)
                                        )
                                        .shadow(color: .black.opacity(0.22), radius: 6, x: 0, y: 2)
                                        .matchedGeometryEffect(id: "leftDrawerFilter", in: filterTabNS)
                                }
                            }
                            .frame(minHeight: 38)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(3)
            .background(Color.white.opacity(0.06), in: Capsule())
            .padding(.horizontal, 14)
            .padding(.bottom, 10)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundColor(TavoPalette.textSecondary)
                TextField("会话标题或角色名", text: $sessionQuery)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.search)
                if !sessionQuery.isEmpty {
                    Button { sessionQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundColor(TavoPalette.textSecondary)
                    }.accessibilityLabel("清除搜索")
                }
            }
            .font(.subheadline).padding(.horizontal, 14).frame(minHeight: 42)
            .background(Color.white.opacity(0.065), in: Capsule())
            .padding(.horizontal, 14).padding(.bottom, 4)

            // Session list
            let rooms = filteredSessions
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 4) {
                    if rooms.isEmpty {
                        Text(!sessionQuery.isEmpty ? "未找到匹配的会话" : (filter == .all ? "点右上角新建对话" : "暂无\(filter.rawValue)会话"))
                            .font(.caption)
                            .foregroundColor(TavoPalette.textTertiary)
                            .padding(.top, 42)
                    } else {
                        ForEach(rooms) { session in
                            let isCurrent = store.currentActiveSessionId == session.id
                            let primaryChar = store.character(for: session.primaryCharacterId)
                            HStack(spacing: 0) {
                                Button {
                                    onSelectSession(session.id)
                                } label: {
                                    HStack(spacing: 10) {
                                        AvatarView(
                                            fileName: primaryChar?.displayPortrait,
                                            fallbackTitle: primaryChar?.displayName ?? session.title,
                                            size: 46,
                                            shape: .circle
                                        )
                                        .overlay(
                                            Circle()
                                                .stroke(isCurrent ? TavoPalette.champagne.opacity(0.85) : .clear, lineWidth: 1.5)
                                        )
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 4) {
                                                if session.isPinned {
                                                    Image(systemName: "pin.fill")
                                                        .font(.system(size: 9))
                                                        .foregroundColor(TavoPalette.lamplight)
                                                }
                                                Text(session.title)
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundColor(isCurrent ? TavoPalette.champagneSoft : TavoPalette.textPrimary)
                                                    .lineLimit(1)
                                            }
                                            SessionPreviewLine(session: session, drafts: store.drafts)
                                        }
                                        Spacer(minLength: 4)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(ScalePressButtonStyle(scale: 0.986))
                                .accessibilityAddTraits(isCurrent ? .isSelected : [])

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
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }
                                .accessibilityLabel("会话操作")
                            }
                            .padding(.leading, 11)
                            .padding(.vertical, 9)
                            .background(isCurrent ? TavoPalette.champagne.opacity(0.13) : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .strokeBorder(
                                        isCurrent ? TavoPalette.glassSpecularRim : LinearGradient(colors: [.clear], startPoint: .top, endPoint: .bottom),
                                        lineWidth: 0.65
                                    )
                            )
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .liquidScrollFade(axis: .vertical, leading: 8, trailing: 14)
            .scrollDismissesKeyboard(.immediately)

            Rectangle().fill(TavoPalette.dividerDark).frame(height: 0.6)

            Button { onOpenRoute(.beautyGallery) } label: {
                HStack {
                    Label("美图库", systemImage: "photo.stack")
                    Spacer()
                    Text(store.workspace.gallery.summary).font(.caption).foregroundColor(TavoPalette.textSecondary)
                    Image(systemName: "chevron.right").font(.caption)
                }
                .font(.subheadline.bold()).foregroundColor(TavoPalette.champagne)
                .padding(.horizontal, 15).frame(minHeight: 44)
                .liquidGlass(in: Capsule(), shadowRadius: 5)
            }.padding(.horizontal, 12).padding(.top, 8)

            // Bottom shortcuts
            HStack(spacing: 8) {
                DrawerShortcut(icon: "cpu", title: "模型") {
                    onOpenRoute(.apiConnections)
                }
                DrawerShortcut(icon: "person.2", title: "角色库") {
                    onOpenRoute(.characters)
                }
                DrawerShortcut(icon: "square.grid.2x2", title: "更多") {
                    onOpenRoute(.moreHub)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .chatLaunchSheet($pendingLaunch)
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
                        AvatarView(fileName: card.displayPortrait, fallbackTitle: card.displayName, size: 44, shape: .rounded)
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
                                    AvatarView(fileName: card.displayPortrait, fallbackTitle: card.displayName, size: 38, shape: .circle)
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
