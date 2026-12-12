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

    var body: some View {
        GeometryReader { geo in
            let leftWidth = min(geo.size.width * 0.80, 320)
            let rightWidth = min(geo.size.width * 0.80, 320)

            ZStack {
                // Center primary chat canvas
                Group {
                    if let sid = activeSessionId {
                        ChatRoomView(
                            sessionId: sid,
                            highlightedMessageId: $highlightedMessageId,
                            onOpenLeftDrawer: {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                                    showRightDrawer = false
                                    showLeftDrawer = true
                                }
                                Haptics.light()
                            },
                            onOpenRightDrawer: {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                                    showLeftDrawer = false
                                    showRightDrawer = true
                                }
                                Haptics.light()
                            }
                        )
                    } else {
                        NavigationStack {
                            EmptyStateCard(
                                icon: "bubble.left.and.bubble.right.fill",
                                title: "欢迎来到私人邻域",
                                subtitle: "选择一个角色开始沉浸式角色扮演，或导入 PNG / JSON / CHARX 角色卡。",
                                actionTitle: "选择角色开聊"
                            ) {
                                activeModalRoute = .characters
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(TavoPalette.surfaceDark.ignoresSafeArea())
                            .navigationTitle("私人邻域")
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .navigationBarLeading) {
                                    Button {
                                        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                                            showLeftDrawer = true
                                        }
                                    } label: {
                                        Image(systemName: "line.3.horizontal")
                                    }
                                }
                            }
                        }
                    }
                }

                // Dim backdrop when either drawer is visible
                if showLeftDrawer || showRightDrawer {
                    Color.black.opacity(0.52)
                        .ignoresSafeArea()
                        .onTapGesture {
                            closeDrawers()
                        }
                        .transition(.opacity)
                        .zIndex(10)
                }

                // Left Drawer (Chats + bottom API / Characters / More bar — mirroring Tavo)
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
                        .frame(width: leftWidth)
                        .background(TavoPalette.drawerDark.ignoresSafeArea())
                        Spacer(minLength: 0)
                    }
                    .transition(.move(edge: .leading))
                    .zIndex(20)
                }

                // Right Drawer (Current Chat Quick Settings + Restart / Stats / Search — mirroring Tavo)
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
                        .frame(width: rightWidth)
                        .background(TavoPalette.drawerDark.ignoresSafeArea())
                    }
                    .transition(.move(edge: .trailing))
                    .zIndex(20)
                }

                // Toast banner overlay
                if let toast = store.toast {
                    VStack {
                        HStack(spacing: 10) {
                            Image(systemName: toast.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                .foregroundColor(toast.isError ? .orange : Color(hex: "#4ADE80"))
                            Text(toast.message)
                                .font(.footnote.weight(.medium))
                                .foregroundColor(.white)
                                .lineLimit(3)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .background(.ultraThinMaterial)
                        .background(Color.black.opacity(0.72))
                        .clipShape(Capsule())
                        .shadow(color: .black.opacity(0.3), radius: 10, x: 0, y: 4)
                        .padding(.top, 10)
                        .padding(.horizontal, 16)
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
                                Button {
                                    activeModalRoute = nil
                                } label: {
                                    Image(systemName: "chevron.left")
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
            DrawerPickCharacterSheet { card in
                _ = store.createSession(for: card)
            }
            .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showingGroupCreator) {
            DrawerCreateGroupSheet { title, cards in
                _ = store.createGroupSession(title: title, characters: cards)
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

    private func closeDrawers() {
        withAnimation(.spring(response: 0.25, dampingFraction: 0.88)) {
            showLeftDrawer = false
            showRightDrawer = false
        }
    }
}

// MARK: - Left Drawer (Tavo Style)

private enum LeftChatFilter: String, CaseIterable {
    case all = "全部聊天"
    case pinned = "置顶聊天"
    case group = "群聊会话"
}

private struct LeftDrawerView: View {
    @EnvironmentObject private var store: TavernStore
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
            // Brand header (mimicking "Tavo v1.16")
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("私人邻域")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(TavoPalette.brandTextGradient)
                Text("v1.1")
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.secondary)
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 12)

            // Filter dropdown + "+" create menu
            HStack {
                Menu {
                    ForEach(LeftChatFilter.allCases, id: \.self) { item in
                        Button {
                            filter = item
                            Haptics.selection()
                        } label: {
                            HStack {
                                Text(item.rawValue)
                                if filter == item {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(filter.rawValue)
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(.primary)
                        Image(systemName: "chevron.down")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }

                Spacer()

                Menu {
                    Button(action: onNewSingleChat) {
                        Label("新建单人对话", systemImage: "plus.bubble")
                    }
                    Button(action: onNewGroupChat) {
                        Label("新建多角色群聊", systemImage: "person.3.fill")
                    }
                    Divider()
                    Button(action: onImportHistory) {
                        Label("导入聊天记录 (.jsonl)", systemImage: "square.and.arrow.down")
                    }
                } label: {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 20))
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 10)

            Divider().overlay(TavoPalette.dividerDark)

            // Session list
            ScrollView {
                LazyVStack(spacing: 4) {
                    if filteredSessions.isEmpty {
                        Text("暂无聊天记录")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.top, 36)
                    } else {
                        ForEach(filteredSessions) { session in
                            let isCurrent = store.currentActiveSessionId == session.id
                            let primaryChar = store.character(for: session.primaryCharacterId)
                            HStack(spacing: 11) {
                                Button {
                                    onSelectSession(session.id)
                                } label: {
                                    HStack(spacing: 11) {
                                        AvatarView(
                                            fileName: primaryChar?.avatarFileName,
                                            fallbackTitle: session.title,
                                            size: 40,
                                            shape: .circle
                                        )
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 4) {
                                                if session.isPinned {
                                                    Image(systemName: "pin.fill")
                                                        .font(.system(size: 9))
                                                        .foregroundColor(.orange)
                                                }
                                                Text(session.title)
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundColor(isCurrent ? Color(hex: "#F59E0B") : .primary)
                                                    .lineLimit(1)
                                            }
                                            Text(session.lastPreviewText)
                                                .font(.caption)
                                                .foregroundColor(.secondary)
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
                                        _ = store.restartSession(session.id)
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
                                        .rotationEffect(.degrees(90))
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .frame(width: 24, height: 32)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(isCurrent ? Color.white.opacity(0.08) : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
            }

            Divider().overlay(TavoPalette.dividerDark)

            // Bottom 3 signature shortcuts: 聊天 API / 角色 / 更多
            HStack(spacing: 0) {
                drawerBottomShortcut(icon: "cube.transparent", title: "聊天 API") {
                    onOpenRoute(.apiConnections)
                }
                drawerBottomShortcut(icon: "person.2.fill", title: "角色") {
                    onOpenRoute(.characters)
                }
                drawerBottomShortcut(icon: "ellipsis.circle.fill", title: "更多") {
                    onOpenRoute(.moreHub)
                }
            }
            .padding(.top, 10)
            .padding(.bottom, 12)
        }
    }

    private func drawerBottomShortcut(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .semibold))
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

private struct DrawerPickCharacterSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let onSelect: (CharacterCard) -> Void

    var body: some View {
        NavigationStack {
            List(store.workspace.characters) { card in
                Button {
                    dismiss()
                    onSelect(card)
                } label: {
                    HStack(spacing: 12) {
                        AvatarView(fileName: card.avatarFileName, fallbackTitle: card.displayName, size: 44, shape: .rounded)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(card.displayName)
                                .font(.headline)
                                .foregroundColor(.primary)
                            Text(card.personality.isEmpty ? card.description : card.personality)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(2)
                        }
                    }
                }
            }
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
    let onCreate: (String, [CharacterCard]) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("群聊名称") {
                    TextField("例如：雾港酒馆夜谈（留空自动命名）", text: $groupTitle)
                }
                Section("选择参与角色（至少 2 位）") {
                    ForEach(store.workspace.characters) { card in
                        let isSelected = selectedIds.contains(card.id)
                        Button {
                            if isSelected { selectedIds.remove(card.id) } else { selectedIds.insert(card.id) }
                            Haptics.selection()
                        } label: {
                            HStack(spacing: 12) {
                                AvatarView(fileName: card.avatarFileName, fallbackTitle: card.displayName, size: 38, shape: .circle)
                                Text(card.displayName)
                                    .foregroundColor(.primary)
                                Spacer()
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .foregroundColor(isSelected ? Color(hex: "#A855F7") : .secondary)
                            }
                        }
                    }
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
                        dismiss()
                        onCreate(groupTitle, chosen)
                    }
                    .disabled(selectedIds.count < 2)
                }
            }
        }
    }
}
