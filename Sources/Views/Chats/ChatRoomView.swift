import PhotosUI
import SwiftUI
import UIKit

struct PendingRewindRequest: Identifiable {
    let id = UUID()
    let messageId: UUID
    let senderName: String
    let deleteTarget: Bool
}

struct ChatRoomView: View {
    @EnvironmentObject private var store: TavernStore
    let sessionId: UUID
    @Binding var highlightedMessageId: UUID?
    let onOpenLeftDrawer: () -> Void
    let onOpenRightDrawer: () -> Void

    @State private var editingMessage: ChatMessage?
    @State private var editingDraft: String = ""
    @State private var pendingRewind: PendingRewindRequest?
    @State private var previewGallery: (files: [String], index: Int)?
    @AppStorage("softenBrightChatSurfaces") private var softenBrightChatSurfaces = true
    @State private var showDetails = false
    @State private var bgImage: UIImage?
    /// Windowed VStack avoids LazyVStack's notorious iOS upward-scroll jump-to-top bug while keeping long chats lightweight.
    @State private var visibleMessageLimit: Int = 30

    private var session: ChatSession? {
        store.workspace.sessions.first(where: { $0.id == sessionId })
    }

    var body: some View {
        Group {
            if let session = session {
                let theme = store.resolvedTheme(for: session).readingPalette(soften: softenBrightChatSurfaces)
                let isGenerating = store.isGeneratingSessionIds.contains(sessionId)
                let groupChars = store.characters(for: session)
                let isGroup = session.chatMode == .group || session.isGroupChat || groupChars.count > 1
                let branchMessages = session.activeBranchMessages()
                let siblingMap = session.siblingIdMapByParent()
                let fontScale = CGFloat(max(70, min(160, session.fontScalePercent))) / 100.0

                ZStack {
                    backgroundLayer(theme: theme, enableBackground: session.enableBackground)

                    VStack(spacing: 0) {
                        minimalTopBar(session: session, theme: theme, isGroup: isGroup)

                        ScrollViewReader { proxy in
                            let totalBranchCount = branchMessages.count
                            let hiddenEarlierCount = max(0, totalBranchCount - visibleMessageLimit)
                            let visibleSlice = hiddenEarlierCount > 0 ? Array(branchMessages.suffix(visibleMessageLimit)) : branchMessages

                            ScrollView(showsIndicators: false) {
                                VStack(spacing: session.useListStyle ? 12 : 16) {
                                    if hiddenEarlierCount > 0 {
                                        Button {
                                            visibleMessageLimit += 30
                                            Haptics.selection()
                                        } label: {
                                            HStack(spacing: 6) {
                                                Image(systemName: "clock.arrow.circlepath")
                                                    .font(.caption2)
                                                Text("加载更早的 \(min(30, hiddenEarlierCount)) 条对话（共还有 \(hiddenEarlierCount) 条）")
                                                    .font(.caption.weight(.medium))
                                            }
                                            .foregroundColor(TavoPalette.champagne)
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 7)
                                            .background(TavoPalette.cardDark.opacity(0.9))
                                            .clipShape(Capsule())
                                            .overlay(Capsule().stroke(TavoPalette.champagne.opacity(0.28), lineWidth: 0.6))
                                        }
                                        .buttonStyle(.plain)
                                        .padding(.bottom, 4)
                                    }

                                    ForEach(Array(visibleSlice.enumerated()), id: \.element.id) { localIdx, msg in
                                        if let edit = msg.cognition {
                                            CognitionReceipt(edit: edit,
                                                name: store.character(for: edit.target)?.displayName ?? "角色",
                                                siblings: siblingMap[msg.parentId] ?? [msg.id],
                                                switchTo: { store.switchTreeBranch(in: sessionId, toNodeId: $0) },
                                                rewind: { pendingRewind = PendingRewindRequest(messageId: msg.id, senderName: "认知修改", deleteTarget: true) })
                                                .disabled(isGenerating)
                                                .id(msg.id)
                                        } else {
                                        let globalIdx = hiddenEarlierCount + localIdx
                                        let isLastAssistant = (msg.id == branchMessages.last?.id && msg.role == .assistant)
                                        let depthFromBottom = max(0, totalBranchCount - 1 - globalIdx)
                                        let speakerCard = store.character(for: msg.speakerCharacterId ?? session.primaryCharacterId)
                                        let siblingIds = siblingMap[msg.parentId] ?? [msg.id]
                                        let streaming = store.streamingMessageIDs[sessionId] == msg.id
                                        let displayText = streaming
                                            ? RegexEngine.storyDisplay(msg.content)
                                            : store.renderedDisplayContent(for: msg, in: session, depthFromBottom: depthFromBottom)
                                        MessageBubbleView(
                                            message: store.bubbleMessage(msg, in: session),
                                            renderedDisplayContent: displayText,
                                            avatarFileName: msg.role == .user ? store.resolvedPersona(for: session).avatarFileName : speakerCard?.avatarFileName,
                                            theme: theme,
                                            fontScale: fontScale,
                                            useListStyle: session.useListStyle,
                                            enableRichHTMLRendering: session.enableRichHTMLRendering,
                                            chatVariables: msg.stateSnapshot?.chatVariables ?? session.chatVariables,
                                            messageFloorIndex: globalIdx,
                                            lastMessageFloorIndex: max(0, totalBranchCount - 1),
                                            autoContinueProgress: isLastAssistant ? store.autoContinueProgressBySession[sessionId] : nil,
                                            isGroupChat: isGroup,
                                            totalGroupParticipants: groupChars.count,
                                            siblingBranchIds: siblingIds,
                                            isLastAssistant: isLastAssistant,
                                            isGenerating: (isLastAssistant || msg.role == .user) && isGenerating,
                                            isStreaming: streaming,
                                            autoCollapseThinking: store.workspace.autoCollapseThinking,
                                            isHighlighted: highlightedMessageId == msg.id,
                                            onSwipe: { delta in
                                                store.swipeMessage(in: sessionId, messageId: msg.id, delta: delta)
                                            },
                                            onRegenerate: {
                                                store.regenerateLastMessage(in: sessionId)
                                            },
                                            onContinue: {
                                                if msg.role == .user {
                                                    store.replyToRevision(in: sessionId, messageId: msg.id)
                                                } else {
                                                    store.continueLastMessage(in: sessionId)
                                                }
                                            },
                                            canReplyToRevision: msg.role == .user && msg.revisedUserTurn == true && msg.id == branchMessages.last?.id && !session.observing,
                                            allowPlayerTurn: !session.observing,
                                            onPlayerTurn: { store.writeOneUserTurn(in: sessionId) },
                                            onEdit: {
                                                editingMessage = msg
                                                editingDraft = msg.content
                                            },
                                            onBranch: {
                                                _ = store.branchSession(from: sessionId, upToMessageId: msg.id)
                                            },
                                            onCreateTreeBranch: {
                                                store.createTreeBranch(in: sessionId, fromParentMessageId: msg.id)
                                            },
                                            onSwitchBranch: { nodeId in
                                                store.switchTreeBranch(in: sessionId, toNodeId: nodeId)
                                            },
                                            onRewindKeepThis: {
                                                pendingRewind = PendingRewindRequest(
                                                    messageId: msg.id,
                                                    senderName: msg.senderName,
                                                    deleteTarget: false
                                                )
                                            },
                                            onDelete: {
                                                pendingRewind = PendingRewindRequest(
                                                    messageId: msg.id,
                                                    senderName: msg.senderName,
                                                    deleteTarget: true
                                                )
                                            },
                                            onPreviewImages: { files, idx in
                                                previewGallery = (files, idx)
                                            },
                                            onStatDataWrite: { statJSON in
                                                store.applyInteractiveStatDataWrite(in: sessionId, messageId: msg.id, statDataJSON: statJSON)
                                            }
                                        )
                                        .equatable()
                                        .id(msg.id)
                                        }
                                    }
                                    Color.clear.frame(height: 18).id("bottom_anchor")
                                }
                                .padding(.horizontal, 15)
                                .padding(.top, 12)
                            }
                            // Only scroll to bottom when the active leaf message ID actually changes (never when loading earlier history or scrolling up!)
                            .onChange(of: branchMessages.last?.id) { _ in
                                DispatchQueue.main.async {
                                    proxy.scrollTo("bottom_anchor", anchor: .bottom)
                                }
                            }
                            .onChange(of: highlightedMessageId) { targetId in
                                if let id = targetId {
                                    if let foundIdx = branchMessages.firstIndex(where: { $0.id == id }) {
                                        let needed = totalBranchCount - foundIdx
                                        if needed > visibleMessageLimit {
                                            visibleMessageLimit = needed + 5
                                        }
                                    }
                                    DispatchQueue.main.async {
                                        withAnimation(.easeInOut(duration: 0.25)) {
                                            proxy.scrollTo(id, anchor: .center)
                                        }
                                    }
                                    Task {
                                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                                        if highlightedMessageId == id {
                                            highlightedMessageId = nil
                                        }
                                    }
                                }
                            }
                            .onAppear {
                                store.ensureMVUInitialized(forSessionId: sessionId)
                                proxy.scrollTo("bottom_anchor", anchor: .bottom)
                            }
                        }

                        if let directorNote = store.directorStatusBySession[sessionId], !directorNote.isEmpty {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .scaleEffect(0.7)
                                    .tint(TavoPalette.champagne)
                                Text(directorNote)
                                    .font(.caption2.weight(.medium))
                                    .foregroundColor(TavoPalette.champagne)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(TavoPalette.cardDark.opacity(0.92))
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(TavoPalette.champagne.opacity(0.28), lineWidth: 0.6))
                            .padding(.bottom, 4)
                        }

                        if isGroup && groupChars.count > 1 {
                            groupSpeakerStrip(session: session, characters: groupChars, isGenerating: isGenerating, theme: theme)
                        }

                        ChatFloatingComposerView(
                            sessionId: sessionId,
                            theme: theme,
                            isGenerating: isGenerating,
                            canContinueLast: branchMessages.last?.role == .assistant,
                            groupSession: isGroup ? session : nil
                        )
                        .id(sessionId)
                    }
                }
                .confirmationDialog(
                    pendingRewind?.deleteTarget == true ? "删除并回溯至此楼层之前？" : "回溯至此楼层并清空后续？",
                    isPresented: Binding(
                        get: { pendingRewind != nil },
                        set: { if !$0 { pendingRewind = nil } }
                    ),
                    titleVisibility: .visible
                ) {
                    if let req = pendingRewind {
                        Button(
                            req.deleteTarget ? "确认删除此条及后续（同步回滚状态与记忆）" : "保留本条，清空后续（同步回滚状态与记忆）",
                            role: .destructive
                        ) {
                            _ = store.rewindToMessage(
                                in: sessionId,
                                targetMessageId: req.messageId,
                                deleteTarget: req.deleteTarget
                            )
                            pendingRewind = nil
                        }
                    }
                    Button("取消", role: .cancel) {
                        pendingRewind = nil
                    }
                } message: {
                    Text("将同步回滚该节点之后的所有消息、群聊角色生死/场景位置、好感度等会话变量，以及关联的长记忆摘要。")
                }
                .task(id: theme.backgroundImageFileName) {
                    if let name = theme.backgroundImageFileName,
                       let data = store.storage.loadMediaData(fileName: name) {
                        bgImage = UIImage(data: data)
                    } else {
                        bgImage = nil
                    }
                }
                .sheet(item: $editingMessage) { target in
                    NavigationStack {
                        VStack {
                            if target.role == .user {
                                Text("保存后会保留原对话分支。点修改后消息下的「继续生成」，角色才会回复。")
                                    .font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
                            }
                            TextEditor(text: $editingDraft)
                                .padding()
                        }
                        .navigationTitle("编辑消息内容")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .navigationBarLeading) {
                                Button("取消") { editingMessage = nil }
                            }
                            ToolbarItem(placement: .navigationBarTrailing) {
                                Button("保存") {
                                    store.updateMessageContent(in: sessionId, messageId: target.id, newContent: editingDraft)
                                    editingMessage = nil
                                }
                                .disabled(target.role == .user && (store.isGeneratingSessionIds.contains(sessionId) || editingDraft == target.content || (target.imageFileNames.isEmpty && editingDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)))
                            }
                        }
                    }
                }
                .fullScreenCover(isPresented: Binding(
                    get: { previewGallery != nil },
                    set: { if !$0 { previewGallery = nil } }
                )) {
                    if let gallery = previewGallery {
                        FullscreenImageGalleryView(fileNames: gallery.files, initialIndex: gallery.index)
                    }
                }
            }
        }
    }

    // Single airy frosted top bar — removes the double dark strips
    private func minimalTopBar(session: ChatSession, theme: ChatTheme, isGroup: Bool) -> some View {
        let tokens = store.lastEstimatedTokensBySession[sessionId] ?? 0
        let loreCount = store.lastLoreCountBySession[sessionId] ?? 0
        let subtitleText: String = {
            var parts: [String] = []
            if isGroup {
                let headcount = session.sceneHeadcount()
                let sceneLabel = ChatSession.displayName(forScene: session.userCurrentScene)
                parts.append(session.observing ? "\(sceneLabel) · 在场 \(headcount.total) 人 · 上帝模式" : "\(sceneLabel) · 在场 \(headcount.total) 人（\(headcount.characters)角色+你） · \(session.speakingMode.displayTitle)")
            } else if store.workspace.showTokenCounter {
                parts.append(store.resolvedAPIDisplayLabel(for: session))
            }
            if loreCount > 0 { parts.append("世界书 \(loreCount)") }
            if store.workspace.showTokenCounter {
                if let cov = store.lastHistoryCoverageBySession[sessionId], cov.total > 0 {
                    parts.append("上下文 \(cov.included)/\(cov.total) 条")
                }
                if tokens > 0 { parts.append("~\(tokens) tok") }
            }
            return parts.joined(separator: " · ")
        }()

        return HStack(spacing: 10) {
            Button(action: onOpenLeftDrawer) {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundColor(Color(hex: theme.assistantTextHex))
                    .frame(width: 44, height: 44)
                    .background(Color(hex: theme.assistantTextHex).opacity(0.075))
                    .clipShape(Circle())
            }
            .buttonStyle(ScalePressButtonStyle())

            Spacer()

            Button { showDetails = true } label: {
                VStack(spacing: 4) {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.down").font(.caption2).foregroundColor(Color(hex: theme.accentHex))
                    Text(session.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Color(hex: theme.assistantTextHex))
                    .lineLimit(1)
                }
                if !subtitleText.isEmpty {
                    Text(subtitleText)
                        .font(.system(size: 12))
                        .foregroundColor(Color(hex: theme.assistantTextHex).opacity(0.75))
                        .lineLimit(1)
                }
            }

            }
            .buttonStyle(ScalePressButtonStyle())
            .accessibilityHint("查看会话和上下文详情")
            .alert(session.title, isPresented: $showDetails) {
                Button("会话设置") { onOpenRightDrawer() }
                Button("关闭", role: .cancel) {}
            } message: {
                let cap = session.maxContextTokensOverride ?? store.resolvedPreset(for: session).maxContextTokens
                Text("\(subtitleText)\n上下文上限 \(cap) tokens\n\(session.maxContextTokensOverride == nil ? "跟随预设" : "会话单独设置")")
            }

            Spacer()

            Button(action: onOpenRightDrawer) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(Color(hex: theme.assistantTextHex))
                    .frame(width: 44, height: 44)
                    .background(Color(hex: theme.assistantTextHex).opacity(0.075))
                    .clipShape(Circle())
            }
            .buttonStyle(ScalePressButtonStyle())
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .background(
            Color(hex: theme.backgroundHex)
                .opacity(0.72)
                .background(.ultraThinMaterial)
        )
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.white.opacity(0.06))
                .frame(height: 0.5)
        }
    }

    @ViewBuilder
    private func backgroundLayer(theme: ChatTheme, enableBackground: Bool) -> some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: theme.backgroundHex), Color(hex: theme.backgroundSecondaryHex)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            // Very subtle ambient top-right warm glow for dark canvas depth
            RadialGradient(
                colors: [Color(hex: theme.accentHex).opacity(0.06), .clear],
                center: .topTrailing,
                startRadius: 10,
                endRadius: 340
            )
            .ignoresSafeArea()

            if enableBackground, let bg = bgImage {
                Image(uiImage: bg)
                    .resizable()
                    .scaledToFill()
                    .ignoresSafeArea()
                Color.black.opacity(theme.backgroundDimOpacity)
                    .ignoresSafeArea()
            }
        }
    }

    private func groupSpeakerStrip(session: ChatSession, characters: [CharacterCard], isGenerating: Bool, theme: ChatTheme) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // Quick scene switcher & headcount pill
                let currentHeadcount = session.sceneHeadcount()
                Menu {
                    Section("切换当前场景") {
                        ForEach(session.knownScenes, id: \.self) { scene in
                            let count = session.sceneHeadcount(inScene: scene)
                            Button {
                                store.setUserScene(in: sessionId, scene: scene)
                            } label: {
                                HStack {
                                    Text("\(ChatSession.displayName(forScene: scene))（\(count.characters) 位角色在场）")
                                    if scene == session.userCurrentScene {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }
                    Section("管理当前场景在场人员（当前共 \(currentHeadcount.total) 人）") {
                        ForEach(characters) { card in
                            let st = session.characterState(for: card.id)
                            let here = st.isActive && st.currentScene == session.userCurrentScene
                            Button {
                                store.toggleCharacterPresenceInCurrentScene(in: sessionId, characterId: card.id)
                            } label: {
                                HStack {
                                    Text(here ? "移出场外：\(card.displayName)" : "移入当前场景：\(card.displayName)")
                                    if here {
                                        Image(systemName: "person.fill.checkmark")
                                    }
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "location.fill")
                            .font(.system(size: 10))
                        Text("\(ChatSession.displayName(forScene: session.userCurrentScene)) · \(currentHeadcount.total)人")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundColor(TavoPalette.champagne)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(TavoPalette.champagne.opacity(0.14))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(TavoPalette.champagne.opacity(0.32), lineWidth: 0.6))
                }

                ForEach(characters) { card in
                    let st = session.characterState(for: card.id)
                    let inCurrentScene = st.currentScene == session.userCurrentScene
                    let canSpeakNow = st.isActive && st.status == .alive && inCurrentScene
                    let statusTint: Color = {
                        if !st.isActive { return .gray }
                        switch st.status {
                        case .alive: return inCurrentScene ? TavoPalette.champagne : TavoPalette.textTertiary
                        case .unconscious: return Color.blue.opacity(0.85)
                        case .dead: return Color.red.opacity(0.85)
                        case .muted: return Color.orange.opacity(0.85)
                        }
                    }()

                    Button {
                        store.triggerGroupSpeakerReply(in: sessionId, speakerId: card.id)
                    } label: {
                        HStack(spacing: 5) {
                            AvatarView(fileName: card.avatarFileName, fallbackTitle: card.displayName, size: 22, shape: .circle)
                                .opacity(canSpeakNow ? 1.0 : 0.45)
                            Text(card.displayName)
                                .font(.caption.weight(.medium))
                                .strikethrough(st.status == .dead, color: Color.red.opacity(0.85))
                                .foregroundColor(canSpeakNow ? TavoPalette.textPrimary : TavoPalette.textTertiary)
                            if st.status != .alive {
                                Image(systemName: st.status.systemIcon)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(statusTint)
                            } else if !st.isActive {
                                Text("停用")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundColor(.gray)
                            } else if !inCurrentScene {
                                Text("[\(st.currentScene == ChatSession.offStageSceneId ? "场外" : ChatSession.displayName(forScene: st.currentScene))]")
                                    .font(.system(size: 9.5))
                                    .foregroundColor(TavoPalette.textTertiary)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(TavoPalette.cardDark.opacity(canSpeakNow ? 0.94 : 0.58))
                        .clipShape(Capsule())
                        .overlay(
                            Capsule().stroke(
                                canSpeakNow ? TavoPalette.champagne.opacity(0.32) : statusTint.opacity(0.35),
                                lineWidth: 0.6
                            )
                        )
                    }
                    .disabled(isGenerating)
                    .buttonStyle(ScalePressButtonStyle())
                    .contextMenu {
                        Button {
                            store.toggleCharacterPresenceInCurrentScene(in: sessionId, characterId: card.id)
                        } label: {
                            Label(
                                inCurrentScene ? "移至场外（不听本场景对话）" : "移入当前场景（仅从此刻开始可见）",
                                systemImage: inCurrentScene ? "person.fill.xmark" : "person.fill.badge.plus"
                            )
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
        }
    }

}

/// Isolated composer subview so typing in the keyboard NEVER invalidates or re-renders ChatRoomView / MessageBubbleView!
private struct ChatFloatingComposerView: View {
    @EnvironmentObject private var store: TavernStore
    let sessionId: UUID
    let theme: ChatTheme
    let isGenerating: Bool
    let canContinueLast: Bool
    let groupSession: ChatSession?
    @State private var directorDraft = ""
    @State private var nextPerspective: Bool?
    private var observing: Bool { nextPerspective ?? (groupSession?.observing == true) }

    @Namespace private var modeIndicator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func sendDraft(_ text: String) {
        guard !CognitionEdit.directWrite(text),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !pendingImageData.isEmpty else {
            store.showToast("请检查插件输出，原草稿已保留", isError: true)
            return
        }
        let images = pendingImageData
        isComposerFocused = false
        inputText = ""
        pendingImageData = []
        composerResetToken += 1
        store.sendUserMessage(in: sessionId, text: text, attachedImageData: images)
    }

    private func processDraft(tool: LocalPlugin?) {
        guard !pluginBusy else { return }
        let draft = inputText
        let images = pendingImageData
        let active = plugins.active
        let origin = sessionId
        let leaf = store.workspace.sessions.first { $0.id == origin }?.activeLeafMessageId
        pluginBusy = true
        pluginJob = Task { @MainActor in
            defer { pluginBusy = false }
            var text = draft
            for plugin in tool.map({ [$0] }) ?? active {
                guard !Task.isCancelled else { return }
                do {
                    if let result = try await PluginRunner().run(plugin, hook: tool == nil ? .beforeSend : .tool, text: text) {
                        text = result
                    } else if tool != nil {
                        store.showToast("这个插件没有草稿工具")
                        return
                    }
                } catch {
                    store.showToast(plugin.name + " · " + error.localizedDescription, isError: true)
                    return
                }
            }
            guard !Task.isCancelled, active == plugins.active, origin == sessionId,
                  let session = store.workspace.sessions.first(where: { $0.id == origin }),
                  session.activeLeafMessageId == leaf, !session.observing, !observing,
                  !store.isGeneratingSessionIds.contains(origin), draft == inputText,
                  images == pendingImageData else { return }
            if tool != nil { inputText = text } else { sendDraft(text) }
        }
    }

    private func perspectiveButton(_ mode: Bool) -> some View {
        let selected = observing == mode
        return Button {
            guard !selected else { return }
            Haptics.selection()
            isComposerFocused = false
            if isGenerating {
                nextPerspective = mode
            } else {
                nextPerspective = nil
                store.setGroupPerspective(mode, in: sessionId)
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: mode ? "moon.stars.fill" : "person.fill")
                Text(mode ? "上帝模式" : "角色代入").lineLimit(1).minimumScaleFactor(0.8)
            }
            .font(.caption.weight(.semibold))
            .foregroundColor(selected ? TavoPalette.champagneInk : Color(hex: theme.assistantTextHex))
            .frame(maxWidth: .infinity, minHeight: 38)
            .background {
                if selected {
                    Capsule().fill(TavoPalette.primaryGradient)
                        .matchedGeometryEffect(id: "mode", in: modeIndicator)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func perspectiveControls(_ session: ChatSession) -> some View {
        HStack {
            HStack(spacing: 0) {
                perspectiveButton(false)
                perspectiveButton(true)
            }
            .padding(3)
            .background(Color(hex: theme.assistantTextHex).opacity(0.08), in: Capsule())
            .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.83), value: observing)
            .onChange(of: isGenerating) { busy in
                if !busy, let mode = nextPerspective {
                    store.setGroupPerspective(mode, in: sessionId)
                    nextPerspective = nil
                }
            }
            if observing {
                Menu {
                    ForEach(store.workspace.apiConnections) { connection in
                        Button {
                            if let idx = store.workspace.sessions.firstIndex(where: { $0.id == sessionId }) {
                                store.workspace.sessions[idx].directorConnectionId = connection.id
                                store.scheduleSave()
                            }
                        } label: {
                            Text(connection.name + " · " + connection.modelName)
                        }
                    }
                } label: {
                    let selected = store.workspace.apiConnections.first { $0.id == session.directorConnectionId }
                    Label(selected?.name ?? "选择导演", systemImage: "film").frame(maxWidth: 104)
                        .font(.caption).lineLimit(1)
                }
                .disabled(isGenerating)
            }
        }.padding(.horizontal, 14)
    }

    @State private var inputText: String = ""
    @State private var composerResetToken: Int = 0
    @FocusState private var isComposerFocused: Bool
    @State private var pendingImageData: [Data] = []
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @ObservedObject private var plugins = LocalPlugins.shared
    @State private var pluginBusy = false
    @State private var pluginJob: Task<Void,Never>?
    @State private var showCognition = false
    @State private var showStudioGallery = false
    private var studioCards: [CharacterCard] {
        guard let session = store.workspace.sessions.first(where: { $0.id == sessionId }) else { return [] }
        return store.characters(for: session).filter { !$0.assets.isEmpty }
    }
    @State private var showingPhotoPicker: Bool = false
    @State private var showingQuickPhrases: Bool = false

    var body: some View {
        let canSend = observing ? !directorDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty : !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !pendingImageData.isEmpty

        VStack(spacing: 8) {
            if let session = groupSession {
                perspectiveControls(session)
                if isGenerating && observing != session.observing {
                    Text(observing ? "本轮结束后切换至上帝模式，指令仅发给导演" : "本轮结束后切换至角色代入，角色可感知你的发言").font(.caption2).foregroundColor(.secondary)
                }
            }
            if !plugins.active.isEmpty, !isGenerating,
               let session = store.workspace.sessions.first(where: { $0.id == sessionId }) {
                PluginStrip(session: session, plugins: plugins.active)
            }
            if !observing && showingQuickPhrases && !store.workspace.quickPhrases.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(store.workspace.quickPhrases) { phrase in
                            Button {
                                if inputText.isEmpty {
                                    inputText = phrase.content
                                } else {
                                    inputText += " " + phrase.content
                                }
                                Haptics.selection()
                            } label: {
                                Text(phrase.title)
                                    .font(.caption.weight(.medium))
                                    .foregroundColor(Color(hex: theme.accentHex))
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(Color(hex: theme.accentHex).opacity(0.12))
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(Color(hex: theme.accentHex).opacity(0.25), lineWidth: 0.5))
                            }
                            .buttonStyle(ScalePressButtonStyle())
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                }
            }

            if !observing && !pendingImageData.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(pendingImageData.enumerated()), id: \.offset) { idx, data in
                            ZStack(alignment: .topTrailing) {
                                if let img = UIImage(data: data) {
                                    Image(uiImage: img)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 56, height: 56)
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                Button {
                                    pendingImageData.remove(at: idx)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(.white)
                                        .background(Color.black.opacity(0.6).clipShape(Circle()))
                                }
                                .offset(x: 4, y: -4)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }

            HStack(alignment: .bottom, spacing: 8) {
                if !observing {
                Menu {
                    ForEach(plugins.active) { plugin in
                        Button { processDraft(tool: plugin) } label: {
                            Label(plugin.name, systemImage: "puzzlepiece.extension")
                        }.disabled(pluginBusy || isGenerating)
                    }
                    if !studioCards.isEmpty {
                        Button { showStudioGallery = true } label: {
                            Label("角色剧情素材", systemImage: "photo.stack")
                        }
                    }
                    Button {
                        showingPhotoPicker = true
                    } label: {
                        Label("发送图片（多模态视觉）", systemImage: "photo")
                    }
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            showingQuickPhrases.toggle()
                        }
                    } label: {
                        Label(showingQuickPhrases ? "收起快捷短语" : "展开快捷短语", systemImage: "bolt")
                    }
                    if canContinueLast && !isGenerating {
                        Divider()
                        Button {
                            store.continueLastMessage(in: sessionId)
                        } label: {
                            Label("让角色继续续写", systemImage: "text.append")
                        }
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(Color(hex: theme.assistantTextHex).opacity(0.8))
                        .frame(width: 34, height: 34)
                        .background(Color.white.opacity(0.08))
                        .clipShape(Circle())
                }

                }
                Button { showCognition = true } label: {
                    Image(systemName: "brain.head.profile").font(.title3).frame(width: 36, height: 42)
                }
                .accessibilityLabel("认知修改")
                .disabled(isGenerating)
                TextField(observing ? "仅发给导演，角色不会收到原文…" : "随便聊聊…", text: observing ? $directorDraft : $inputText, axis: .vertical)
                    .id(observing ? -1 : composerResetToken)
                    .focused($isComposerFocused)
                    .lineLimit(1...5)
                    .font(.system(size: 15.5))
                    .foregroundColor(Color(hex: theme.assistantTextHex))
                    .padding(.vertical, 7)

                if isGenerating {
                    Button {
                        store.stopGeneration(for: sessionId)
                        Haptics.medium()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 34, height: 34)
                            .background(Color.red.opacity(0.85))
                            .clipShape(Circle())
                    }
                } else {
                    Button {
                        if observing {
                            if store.sendDirectorOrder(in: sessionId, text: directorDraft) {
                                directorDraft = ""
                                isComposerFocused = false
                            }
                            return
                        }
                        guard !CognitionEdit.directWrite(inputText) else {
                            showCognition = true
                            return
                        }
                        if plugins.active.isEmpty { sendDraft(inputText) }
                        else { processDraft(tool: nil) }
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(canSend ? TavoPalette.champagneInk : TavoPalette.textTertiary)
                            .frame(width: 34, height: 34)
                            .background(
                                Group {
                                    if canSend {
                                        TavoPalette.primaryGradient
                                    } else {
                                        Color.white.opacity(0.08)
                                    }
                                }
                            )
                            .clipShape(Circle())
                    }
                    .disabled(!canSend || pluginBusy)
                    .buttonStyle(ScalePressButtonStyle())
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                Color(hex: theme.assistantBubbleHex)
                    .opacity(0.88)
                    .background(.ultraThinMaterial)
            )
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .stroke(isComposerFocused ? TavoPalette.champagne.opacity(0.85) : Color.white.opacity(0.14), lineWidth: 1)
            )
            .shadow(color: TavoPalette.champagne.opacity(isComposerFocused ? 0.13 : 0), radius: 10)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: isComposerFocused)
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            .padding(.top, 4)
        }
        .onDisappear { pluginJob?.cancel() }
        .sheet(isPresented: $showCognition) { CognitionSheet(sessionId: sessionId).environmentObject(store) }
        .sheet(isPresented: $showStudioGallery) {
            StudioGallery(cards: studioCards) { data in pendingImageData.append(data) }
        }
        .photosPicker(isPresented: $showingPhotoPicker, selection: $selectedPhotoItems, maxSelectionCount: 3, matching: .images)
        .onChange(of: selectedPhotoItems) { items in
            guard !items.isEmpty else { return }
            Task {
                var loaded: [Data] = []
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        loaded.append(data)
                    }
                }
                pendingImageData.append(contentsOf: loaded)
                selectedPhotoItems = []
            }
        }
    }
}
