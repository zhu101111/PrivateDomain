import SwiftUI

struct ChatListView: View {
    @EnvironmentObject private var store: TavernStore
    @Binding var externalOpenSessionId: UUID?

    @State private var searchText: String = ""
    @State private var navigationPath: [UUID] = []
    @State private var showingNewChatSheet: Bool = false
    @State private var showingGroupSheet: Bool = false
    @State private var showingImporter: Bool = false

    private var sortedSessions: [ChatSession] {
        let filtered = store.workspace.sessions.filter { session in
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !q.isEmpty else { return true }
            return session.title.localizedCaseInsensitiveContains(q)
                || session.lastPreviewText.localizedCaseInsensitiveContains(q)
        }
        return filtered.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            List {
                if store.workspace.apiConnections.first(where: { !$0.apiKey.isEmpty }) == nil {
                    Section {
                        HStack(spacing: 12) {
                            GradientIconBadge(
                                systemName: "key.fill",
                                colors: [Color(hex: "#D97706"), Color(hex: "#F59E0B")],
                                size: 36
                            )
                            VStack(alignment: .leading, spacing: 3) {
                                Text("尚未填写 API 密钥")
                                    .font(.subheadline.weight(.semibold))
                                Text("前往「设置 → API 连接」填写任意 OpenAI / Claude / Gemini 密钥即可开始对话。")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                if sortedSessions.isEmpty {
                    EmptyStateCard(
                        icon: "bubble.left.and.text.bubble.right.fill",
                        title: "还没有对话",
                        subtitle: "点击右上角发起新角色对话、组建群聊，或导入 SillyTavern .jsonl 存档。",
                        actionTitle: "开始新对话"
                    ) {
                        showingNewChatSheet = true
                    }
                    .listRowBackground(Color.clear)
                } else {
                    ForEach(sortedSessions) { session in
                        NavigationLink(value: session.id) {
                            SessionRowView(session: session)
                        }
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            Button {
                                store.togglePinSession(id: session.id)
                            } label: {
                                Label(session.isPinned ? "取消置顶" : "置顶", systemImage: session.isPinned ? "pin.slash" : "pin.fill")
                            }
                            .tint(.orange)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                store.deleteSession(id: session.id)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $searchText, prompt: "搜索会话或聊天内容")
            .navigationTitle("私人邻域")
            .navigationDestination(for: UUID.self) { sessionId in
                ChatRoomView(sessionId: sessionId)
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            showingNewChatSheet = true
                        } label: {
                            Label("新建单人对话", systemImage: "plus.bubble")
                        }
                        Button {
                            showingGroupSheet = true
                        } label: {
                            Label("创建多角色群聊", systemImage: "person.3.fill")
                        }
                        Divider()
                        Button {
                            showingImporter = true
                        } label: {
                            Label("导入聊天记录 (.jsonl / .json)", systemImage: "square.and.arrow.down")
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                }
            }
            .sheet(isPresented: $showingNewChatSheet) {
                QuickPickCharacterSheet { card in
                    let session = store.createSession(for: card)
                    navigationPath = [session.id]
                }
            }
            .sheet(isPresented: $showingGroupSheet) {
                CreateGroupChatSheet { title, selectedCards in
                    let session = store.createGroupSession(title: title, characters: selectedCards)
                    navigationPath = [session.id]
                }
            }
            .sheet(isPresented: $showingImporter) {
                TavernFilePicker(allowsMultipleSelection: true) { urls in
                    Task {
                        for u in urls {
                            await store.handleIncomingFileURL(u)
                        }
                    }
                }
            }
            .onChange(of: externalOpenSessionId) { newId in
                if let id = newId {
                    navigationPath = [id]
                    externalOpenSessionId = nil
                }
            }
        }
    }
}

private struct SessionRowView: View {
    @EnvironmentObject private var store: TavernStore
    let session: ChatSession

    var body: some View {
        let primaryChar = store.character(for: session.primaryCharacterId)
        HStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                AvatarView(
                    fileName: primaryChar?.avatarFileName,
                    fallbackTitle: session.title,
                    size: 50,
                    shape: .rounded
                )
                if session.isGroupChat {
                    Image(systemName: "person.2.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white)
                        .padding(4)
                        .background(Color(hex: "#6C5CE7"))
                        .clipShape(Circle())
                        .offset(x: 4, y: 4)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if session.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundColor(.orange)
                    }
                    Text(session.title)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer()
                    Text(session.updatedAt, style: .relative)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }

                Text(session.lastPreviewText)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .lineLimit(2)

                HStack(spacing: 8) {
                    Text("\(session.messages.count) 条消息")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    if session.isGroupChat {
                        Text("群聊 · \(session.characterIds.count) 人")
                            .font(.caption2.weight(.medium))
                            .foregroundColor(Color(hex: "#6C5CE7"))
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct QuickPickCharacterSheet: View {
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
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }
}

private struct CreateGroupChatSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss

    @State private var groupTitle: String = ""
    @State private var selectedIds: Set<UUID> = []
    let onCreate: (String, [CharacterCard]) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("群聊名称") {
                    TextField("例如：星灯酒馆深夜茶话会（留空自动命名）", text: $groupTitle)
                }
                Section("选择参与角色（至少 2 位）") {
                    ForEach(store.workspace.characters) { card in
                        let isSelected = selectedIds.contains(card.id)
                        Button {
                            if isSelected {
                                selectedIds.remove(card.id)
                            } else {
                                selectedIds.insert(card.id)
                            }
                            Haptics.selection()
                        } label: {
                            HStack(spacing: 12) {
                                AvatarView(fileName: card.avatarFileName, fallbackTitle: card.displayName, size: 38, shape: .circle)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(card.displayName)
                                        .foregroundColor(.primary)
                                    if !card.tags.isEmpty {
                                        Text(card.tags.prefix(3).joined(separator: " · "))
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    }
                                }
                                Spacer()
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .foregroundColor(isSelected ? .accentColor : .secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("新建多角色群聊")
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
