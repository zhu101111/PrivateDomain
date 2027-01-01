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
    @State private var mediaDraft: MediaDraft?
    @State private var editingDraft: String = ""
    @State private var pendingRewind: PendingRewindRequest?
    @State private var previewGallery: (files: [String], index: Int)?
    @AppStorage("softenBrightChatSurfaces") private var softenBrightChatSurfaces = true
    @State private var showDetails = false
    @State private var bgImage: UIImage?
    /// Windowed VStack avoids LazyVStack's notorious iOS upward-scroll jump-to-top bug while keeping long chats lightweight.
    @State private var window = ChatWindow()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func turnPage(earlier: Bool, messages: [ChatMessage], proxy: ScrollViewProxy) {
        guard let anchor = window.page(earlier: earlier, count: messages.count) else { return }
        let id = messages[anchor].id
        DispatchQueue.main.async { proxy.scrollTo(id, anchor: earlier ? .bottom : .top) }
    }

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
                let hasGalleryWallpaper = session.enableBackground && store.workspace.gallery.wallpaper.enabled && !store.workspace.gallery.wallpapers(for: groupChars.map(\.id)).isEmpty
                let branchMessages = session.activeBranchMessages()
                let siblingMap = session.siblingIdMapByParent()
                let fontScale = CGFloat(max(70, min(160, session.fontScalePercent))) / 100.0
                let hasDepthBoundedRegex = store.hasDepthBoundedDisplayRegex()
                let statusBarSpeakers = store.statusBarSpeakers(for: session, messages: branchMessages)

                ZStack {
                    backgroundLayer(theme: theme, enableBackground: session.enableBackground, characters: groupChars.map(\.id), hasGalleryWallpaper: hasGalleryWallpaper)

                    VStack(spacing: 0) {
                        minimalTopBar(session: session, theme: theme, isGroup: isGroup)

                        ScrollViewReader { proxy in
                            let totalBranchCount = branchMessages.count
                            let openingOnly = totalBranchCount == 1 && branchMessages.first?.role == .assistant
                            let range = window.range(count: totalBranchCount)
                            let hiddenEarlierCount = range.lowerBound
                            let visibleSlice = branchMessages[range]

                            ScrollView(showsIndicators: false) {
                                VStack(spacing: (session.useListStyle && theme.mix?.bubbles != .blue) ? 12 : 16) {
                                    if hiddenEarlierCount > 0 {
                                        Button {
                                            turnPage(earlier: true, messages: branchMessages, proxy: proxy)
                                            Haptics.selection()
                                        } label: {
                                            HStack(spacing: 6) {
                                                Image(systemName: "clock.arrow.circlepath")
                                                    .font(.caption2)
                                                Text("查看更早的对话 · 前面还有 \(hiddenEarlierCount) 条")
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
                                                name: store.resolvedCharacter(id: edit.target, in: session)?.displayName ?? "角色",
                                                siblings: siblingMap[msg.parentId] ?? [msg.id],
                                                switchTo: { store.switchTreeBranch(in: sessionId, toNodeId: $0) },
                                                rewind: { pendingRewind = PendingRewindRequest(messageId: msg.id, senderName: "认知修改", deleteTarget: true) })
                                                .disabled(isGenerating)
                                                .id(msg.id)
                                        } else {
                                        let globalIdx = hiddenEarlierCount + localIdx
                                        let isLastAssistant = (msg.id == branchMessages.last?.id && msg.role == .assistant)
                                        let depthFromBottom = max(0, totalBranchCount - 1 - globalIdx)
                                        let speakerCard = store.resolvedCharacter(id: msg.speakerCharacterId ?? session.primaryCharacterId, in: session)
                                        let siblingIds = siblingMap[msg.parentId] ?? [msg.id]
                                        let streaming = store.streamingMessageIDs[sessionId] == msg.id
                                        let rawDisplayText = streaming
                                            ? RegexEngine.storyDisplay(msg.content)
                                            : store.renderedDisplayContent(for: msg, in: session, depthFromBottom: depthFromBottom, hasDepthBoundedRegex: hasDepthBoundedRegex)
                                        let displayText = streaming ? rawDisplayText : ChoiceExtractor.stripChoiceTags(from: rawDisplayText)
                                        let bubbleMsg = (msg.role == .assistant && !msg.renderedHTML.isEmpty && statusBarSpeakers.contains(msg.speakerCharacterId ?? session.primaryCharacterId))
                                            ? { var copy = msg; copy.renderedHTML = ""; return copy }()
                                            : msg
                                        MessageBubbleView(
                                            preview: streaming ? store.storyPreview(for: sessionId) : .idle,
                                            message: bubbleMsg,
                                            renderedDisplayContent: displayText,
                                            avatarFileName: msg.role == .user ? store.resolvedPersona(for: session).avatarFileName : speakerCard?.displayPortrait,
                                            theme: theme,
                                            fontScale: fontScale,
                                            useListStyle: (session.useListStyle && theme.mix?.bubbles != .blue),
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
                                                    store.replyToUser(in: sessionId, messageId: msg.id)
                                                } else {
                                                    store.continueLastMessage(in: sessionId)
                                                }
                                            },
                                            canReplyToUser: msg.role == .user && !msg.isHiddenFromPrompt && !session.observing,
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
                                            },
                                            onMedia: { kind, text in
                                                mediaDraft = kind == .image ? .scene(msg, displayed: text)
                                                    : MediaDraft(kind: .speech, text: MediaDraft.visibleText(text), characterID: speakerCard?.id)
                                            },
                                            onRemoveScene: { file in
                                                store.removeScene(file, sessionID: sessionId, target: SceneTarget(msg))
                                            },
                                            onBookmark: {
                                                store.toggleBookmark(in: sessionId, messageID: msg.id)
                                            }
                                        )
                                        .equatable()
                                        .id(msg.id)
                                        if isLastAssistant && !isGenerating && !streaming && !session.observing {
                                            let choices = ChoiceExtractor.extract(from: msg.content)
                                            if !choices.isEmpty {
                                                ChoiceStripView(
                                                    choices: choices,
                                                    theme: theme,
                                                    isDisabled: isGenerating,
                                                    onSelectSend: { option in
                                                        _ = store.sendUserMessage(in: sessionId, text: option, attachedImageData: [])
                                                    },
                                                    onFillDraft: { option in
                                                        store.drafts.update(option, in: sessionId, director: false)
                                                    },
                                                    onRegenerateChoices: {
                                                        _ = store.sendUserMessage(in: sessionId, text: ChoiceExtractor.regeneratePrompt, attachedImageData: [])
                                                    }
                                                )
                                                .id("choices_\(msg.id.uuidString)_\(msg.currentSwipeIndex)")
                                            }
                                        }
                                        }
                                    }
                                    if range.upperBound < totalBranchCount {
                                        Button {
                                            turnPage(earlier: false, messages: branchMessages, proxy: proxy)
                                        } label: {
                                            Label("查看后续 · 还有 \(totalBranchCount - range.upperBound) 条", systemImage: "chevron.down")
                                                .font(.caption.weight(.medium)).padding(.horizontal, 14).padding(.vertical, 9)
                                                .foregroundColor(TavoPalette.champagne)
                                                .background(TavoPalette.cardDark.opacity(0.94), in: Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    Color.clear.frame(height: 18).id("bottom_anchor")
                                }
                                .padding(.horizontal, 16)
                                .padding(.top, 16)
                                .frame(maxWidth: 740)
                                .frame(maxWidth: .infinity)
                            }
                            .scrollDismissesKeyboard(.interactively)
                            // Only scroll to bottom when the active leaf message ID actually changes (never when loading earlier history or scrolling up!)
                            .onChange(of: branchMessages.last?.id) { leaf in
                                window = ChatWindow()
                                highlightedMessageId = nil
                                DispatchQueue.main.async {
                                    if openingOnly, let leaf {
                                        proxy.scrollTo(leaf, anchor: .top)
                                    } else {
                                        proxy.scrollTo("bottom_anchor", anchor: .bottom)
                                    }
                                }
                            }
                            .task(id: highlightedMessageId) {
                                guard let id = highlightedMessageId,
                                      let index = branchMessages.firstIndex(where: { $0.id == id }) else { return }
                                if !range.contains(index) { window.focus(index) }
                                await Task.yield()
                                guard !Task.isCancelled else { return }
                                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.23)) {
                                    proxy.scrollTo(id, anchor: .center)
                                }
                                try? await Task.sleep(nanoseconds: 2_000_000_000)
                                if !Task.isCancelled && highlightedMessageId == id { highlightedMessageId = nil }
                            }
                            .overlay(alignment: .bottomTrailing) {
                                if range.upperBound < totalBranchCount {
                                    Button {
                                        window = ChatWindow()
                                        DispatchQueue.main.async { proxy.scrollTo("bottom_anchor", anchor: .bottom) }
                                    } label: {
                                        Label("回到最新", systemImage: "arrow.down")
                                            .font(.caption.weight(.semibold)).padding(.horizontal, 13).frame(height: 40)
                                            .foregroundColor(TavoPalette.champagneInk)
                                            .background(TavoPalette.primaryGradient, in: Capsule())
                                            .shadow(radius: 5)
                                    }.padding(.trailing, 12).padding(.bottom, 6)
                                }
                            }
                            .onAppear {
                                store.ensureMVUInitialized(forSessionId: sessionId)
                                // Read a single opening from its first line. Resume longer histories at the latest turn.
                                if !openingOnly { proxy.scrollTo("bottom_anchor", anchor: .bottom) }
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
                            groupSession: isGroup ? session : nil,
                            mediaDraft: $mediaDraft,
                            drafts: store.drafts
                        )
                        .id(sessionId)
                    }
                }
                .onChange(of: sessionId) { _ in mediaDraft = nil }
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
                .environment(\.colorScheme, theme.canvasIsLight ? .light : .dark)
                .task(id: hasGalleryWallpaper ? "__gallery__" : (theme.backgroundImageFileName ?? "")) {
                    bgImage = nil
                    guard !hasGalleryWallpaper else { return }
                    if let url = store.storage.mediaURL(for: theme.backgroundImageFileName) {
                        let image = await GalleryImageLoader.shared.image(at: url, pixels: 2048)
                        if !Task.isCancelled { bgImage = image }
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

    private func minimalTopBar(session: ChatSession, theme: ChatTheme, isGroup: Bool) -> some View {
        let tokens = store.lastEstimatedTokensBySession[sessionId] ?? 0
        let loreCount = store.lastLoreCountBySession[sessionId] ?? 0
        let subtitleText: String = {
            var parts: [String] = []
            if isGroup {
                let headcount = session.sceneHeadcount()
                let sceneLabel = ChatSession.displayName(forScene: session.userCurrentScene)
                parts.append(session.observing ? "\(sceneLabel) · \(headcount.total)人 · 上帝模式" : "\(sceneLabel) · \(headcount.total)人 · \(session.speakingMode.displayTitle)")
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
            barButton(icon: "sidebar.left", label: "会话列表", theme: theme, action: onOpenLeftDrawer)
            Button { showDetails = true } label: {
                VStack(spacing: 2) {
                    HStack(spacing: 5) {
                        Text(session.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(theme.canvasInk)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(theme.canvasAccent)
                    }
                    if !subtitleText.isEmpty {
                        Text(subtitleText)
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundColor(theme.canvasInk.opacity(0.68))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 42)
                .liquidGlass(
                    in: Capsule(),
                    tint: Color(hex: theme.backgroundHex),
                    tintOpacity: theme.canvasIsLight ? 0.72 : 0.44,
                    isLight: theme.canvasIsLight,
                    shadowRadius: 10
                )
                .contentShape(Capsule())
            }
            .buttonStyle(ScalePressButtonStyle(scale: 0.96))
            .accessibilityHint("查看会话和上下文详情")
            .alert(session.title, isPresented: $showDetails) {
                Button("会话设置") { onOpenRightDrawer() }
                Button("关闭", role: .cancel) {}
            } message: {
                let cap = session.maxContextTokensOverride ?? store.resolvedPreset(for: session).maxContextTokens
                Text("\(subtitleText)\n上下文上限 \(cap) tokens\n\(session.maxContextTokensOverride == nil ? "跟随预设" : "会话单独设置")")
            }

            barButton(icon: "slider.horizontal.3", label: "会话设置", theme: theme, action: onOpenRightDrawer)
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 6)
    }

    private func barButton(icon: String, label: String, theme: ChatTheme, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16.5, weight: .medium))
                .foregroundColor(theme.canvasInk)
                .frame(width: 40, height: 40)
                .liquidGlass(
                    in: Circle(),
                    tint: Color(hex: theme.backgroundHex),
                    tintOpacity: theme.canvasIsLight ? 0.72 : 0.44,
                    isLight: theme.canvasIsLight,
                    shadowRadius: 10
                )
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(ScalePressButtonStyle(scale: 0.93))
        .accessibilityLabel(label)
    }

    private func backgroundLayer(theme: ChatTheme, enableBackground: Bool, characters: [UUID], hasGalleryWallpaper: Bool) -> some View {
        // Bound aspect-fill to the viewport so wide wallpapers cannot push controls offscreen.
        LinearGradient(colors: [Color(hex: theme.backgroundHex), Color(hex: theme.backgroundSecondaryHex)],
                       startPoint: .top, endPoint: .bottom)
            .overlay {
                if enableBackground && !hasGalleryWallpaper {
                    if let bg = bgImage, theme.backgroundImageFileName != nil {
                        Image(uiImage: bg).resizable().scaledToFill()
                            .overlay(Color.black.opacity(theme.backgroundDimOpacity))
                    } else if theme.showsHarbor {
                        Image("MistHarbor").resizable().scaledToFill()
                            .overlay(Color(hex: "#051221").opacity(theme.backgroundDimOpacity))
                    }
                }
            }
            .overlay {
                if hasGalleryWallpaper {
                    GalleryWallpaperView(characterIDs: characters, themeDim: theme.backgroundDimOpacity)
                        .id(sessionId)
                }
            }
            .clipped()
            .ignoresSafeArea()
            .allowsHitTesting(false)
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
                    let sceneTitle = ChatSession.displayName(forScene: session.userCurrentScene)
                    HStack(spacing: 4) {
                        Image(systemName: "location.fill")
                            .font(.system(size: 10))
                        Text(sceneTitle == "默认场景" ? "在场 · \(currentHeadcount.total)人" : "\(sceneTitle) · \(currentHeadcount.total)人")
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                    }
                    .foregroundColor(theme.canvasAccent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5.5)
                    .liquidGlass(
                        in: Capsule(),
                        tint: theme.canvasAccent,
                        tintOpacity: theme.canvasIsLight ? 0.14 : 0.16,
                        isLight: theme.canvasIsLight,
                        shadowRadius: 0,
                        useMaterial: false
                    )
                }

                ForEach(characters) { card in
                    let st = session.characterState(for: card.id)
                    let inCurrentScene = st.currentScene == session.userCurrentScene
                    let canSpeakNow = st.isActive && st.status == .alive && inCurrentScene
                    let statusTint: Color = {
                        if !st.isActive { return .gray }
                        switch st.status {
                        case .alive: return inCurrentScene ? theme.canvasAccent : theme.canvasInk.opacity(0.65)
                        case .unconscious: return Color.blue.opacity(0.85)
                        case .dead: return Color.red.opacity(0.85)
                        case .muted: return Color.orange.opacity(0.85)
                        }
                    }()

                    Button {
                        store.triggerGroupSpeakerReply(in: sessionId, speakerId: card.id)
                    } label: {
                        HStack(spacing: 5) {
                            AvatarView(fileName: card.displayPortrait, fallbackTitle: card.displayName, size: 22, shape: .circle)
                                .opacity(canSpeakNow ? 1.0 : 0.45)
                            Text(card.displayName)
                                .font(.caption.weight(.medium))
                                .strikethrough(st.status == .dead, color: Color.red.opacity(0.85))
                                .foregroundColor(canSpeakNow ? theme.canvasInk : theme.canvasInk.opacity(0.65))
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
                                    .foregroundColor(theme.canvasInk.opacity(0.65))
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .liquidGlass(
                            in: Capsule(),
                            tint: Color(hex: theme.backgroundSecondaryHex),
                            tintOpacity: canSpeakNow ? (theme.canvasIsLight ? 0.78 : 0.62) : 0.36,
                            isLight: theme.canvasIsLight,
                            shadowRadius: 0,
                            useMaterial: false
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
            .padding(.vertical, 3)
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
    @Binding var mediaDraft: MediaDraft?
    @ObservedObject var drafts: ChatDraftBook
    private var directorDraft: String { drafts.texts[sessionId]?.director ?? "" }
    private var inputText: String { drafts.texts[sessionId]?.text ?? "" }
    private var pendingImageData: [Data] { drafts.images[sessionId] ?? [] }

    private func updateText(_ text: String, director: Bool) {
        drafts.update(text, in: sessionId, director: director)
        store.scheduleSave()
    }

    private func draftBinding(director: Bool) -> Binding<String> {
        Binding(get: { director ? directorDraft : inputText },
                set: { updateText($0, director: director) })
    }

    private func attach(_ data: [Data]) {
        guard !data.isEmpty, store.workspace.sessions.contains(where: { $0.id == sessionId }) else { return }
        drafts.images[sessionId, default: []].append(contentsOf: data)
    }

    @State private var nextPerspective: Bool?
    private var observing: Bool { nextPerspective ?? (groupSession?.observing == true) }

    @Namespace private var modeIndicator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
            .foregroundColor(selected ? theme.sendInk : theme.canvasInk.opacity(0.76))
            .frame(maxWidth: .infinity, minHeight: 33)
            .background {
                if selected {
                    Capsule()
                        .fill(theme.inputAccent)
                        .shadow(color: theme.inputAccent.opacity(0.28), radius: 6, x: 0, y: 2)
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
            .liquidGlass(
                in: Capsule(),
                tint: Color(hex: theme.backgroundSecondaryHex),
                tintOpacity: theme.canvasIsLight ? 0.64 : 0.42,
                isLight: theme.canvasIsLight,
                shadowRadius: 8
            )
            .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.78), value: observing)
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

    @State private var composerResetToken: Int = 0
    @FocusState private var isComposerFocused: Bool
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var showCognition = false
    @State private var showStudioGallery = false
    private var studioCards: [CharacterCard] {
        guard let session = store.workspace.sessions.first(where: { $0.id == sessionId }) else { return [] }
        let ids = Set(store.workspace.gallery.items.filter(\.useAsSceneArt).flatMap(\.boundCharacterIds))
        return store.characters(for: session).filter { ids.contains($0.id) || $0.assets.contains(where: \.isVideo) }
    }
    @State private var showingPhotoPicker: Bool = false
    @State private var showingQuickPhrases: Bool = false

    var body: some View {
        let canSend = observing ? !directorDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty : !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !pendingImageData.isEmpty

        VStack(spacing: 6) {
            if let session = groupSession {
                perspectiveControls(session)
                if isGenerating && observing != session.observing {
                    Text(observing ? "本轮结束后切换至上帝模式，指令仅发给导演" : "本轮结束后切换至角色代入，角色可感知你的发言").font(.caption2).foregroundColor(.secondary)
                }
            }
            if !observing && showingQuickPhrases && !store.workspace.quickPhrases.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(store.workspace.quickPhrases) { phrase in
                            Button {
                                updateText(inputText.isEmpty ? phrase.content : inputText + " " + phrase.content, director: false)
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
                                ComposerPhotoThumbnail(data: data)
                                    .frame(width: 56, height: 56)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                Button {
                                    guard pendingImageData.indices.contains(idx) else { return }
                                    drafts.images[sessionId]?.remove(at: idx)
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

            HStack(alignment: .bottom, spacing: 0) {
                if !observing {
                    Menu {
                        Button {
                            isComposerFocused = false
                            mediaDraft = sceneDraft()
                        } label: {
                            Label("生成剧情插图", systemImage: "photo.artframe")
                        }
                        Button { showStudioGallery = true } label: {
                            Label("角色剧情图", systemImage: "photo.stack")
                        }
                        Button {
                            showingPhotoPicker = true
                        } label: {
                            Label("发送图片（多模态视觉）", systemImage: "photo")
                        }
                        Button {
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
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
                            .font(.system(size: 18, weight: .medium))
                            .foregroundColor(theme.inputInk)
                            .frame(width: 32, height: 32)
                            .background(theme.inputInk.opacity(0.09), in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("图片、快捷短语和续写")
                }
                TextField("", text: draftBinding(director: observing),
                          prompt: Text(observing ? "仅发给导演…" : "输入消息…").foregroundColor(theme.inputInk.opacity(0.58)),
                          axis: .vertical)
                    .id(observing ? -1 : composerResetToken)
                    .focused($isComposerFocused)
                    .lineLimit(1...5)
                    .font(.body)
                    .foregroundColor(theme.inputInk)
                    .tint(theme.inputAccent)
                    .padding(.leading, observing ? 14 : 5)
                    .padding(.vertical, 10)
                    .frame(minHeight: 44)

                Button { showCognition = true } label: {
                    Image(systemName: "brain.head.profile")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundColor(theme.inputInk.opacity(isGenerating ? 0.35 : 0.76))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("认知修改")
                .disabled(isGenerating)

                if isGenerating {
                    Button {
                        store.stopGeneration(for: sessionId)
                        Haptics.medium()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 34, height: 34)
                            .background(Color.red.opacity(0.85), in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("停止生成")
                } else {
                    Button {
                        if observing {
                            if store.sendDirectorOrder(in: sessionId, text: directorDraft) {
                                updateText("", director: true)
                                isComposerFocused = false
                            }
                            return
                        }
                        guard !CognitionEdit.directWrite(inputText) else {
                            showCognition = true
                            return
                        }
                        guard store.sendUserMessage(in: sessionId, text: inputText, attachedImageData: pendingImageData) else { return }
                        isComposerFocused = false
                        composerResetToken += 1
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(canSend ? theme.sendInk : theme.inputInk.opacity(0.55))
                            .frame(width: 35, height: 35)
                            .background(canSend ? theme.inputAccent : theme.inputInk.opacity(0.12), in: Circle())
                            .scaleEffect(canSend || reduceMotion ? 1.0 : 0.94)
                            .shadow(color: canSend ? theme.inputAccent.opacity(0.32) : .clear, radius: 8, x: 0, y: 2)
                            .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.75), value: canSend)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(observing ? "发给导演" : "发送消息")
                    .disabled(!canSend)
                    .buttonStyle(ScalePressButtonStyle(scale: 0.92))
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .liquidGlass(
                in: RoundedRectangle(cornerRadius: theme.inputRadius, style: .continuous),
                tint: theme.inputColor,
                tintOpacity: isComposerFocused ? (theme.canvasIsLight ? 0.88 : 0.78) : (theme.canvasIsLight ? 0.80 : 0.68),
                isLight: theme.canvasIsLight,
                shadowRadius: isComposerFocused ? 18 : 14
            )
            .overlay(
                RoundedRectangle(cornerRadius: theme.inputRadius, style: .continuous)
                    .strokeBorder(theme.inputAccent.opacity(isComposerFocused ? 0.42 : 0), lineWidth: 0.9)
                    .allowsHitTesting(false)
            )
            .shadow(color: theme.inputAccent.opacity(isComposerFocused ? 0.18 : 0), radius: 20, x: 0, y: 2)
            .offset(y: isComposerFocused && !reduceMotion ? -1 : 0)
            .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82), value: isComposerFocused)
            .padding(.horizontal, 13)
            .padding(.bottom, 8)
            .padding(.top, 4)
            .frame(maxWidth: 740)
        }
        .sheet(isPresented: $showCognition) { CognitionSheet(sessionId: sessionId).environmentObject(store) }
        .sheet(item: $mediaDraft) { draft in
            ChatMediaSheet(sessionID: sessionId, draft: draft, attach: observing ? nil : { data in
                attach([data])
            })
        }
        .sheet(isPresented: $showStudioGallery) {
            StudioGallery(cards: studioCards, sessionID: sessionId, target: sceneDraft().target) { data in attach([data]) }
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
                attach(loaded)
                selectedPhotoItems = []
            }
        }
    }

    private func sceneDraft() -> MediaDraft {
        guard let room = store.workspace.sessions.first(where: { $0.id == sessionId }),
              let last = room.activeBranchMessages().last(where: { $0.role == .assistant && $0.cognition == nil }),
              last.id != store.streamingMessageIDs[sessionId] else {
            return MediaDraft(kind: .image, text: inputText, characterID: groupSession?.primaryCharacterId)
        }
        var draft = MediaDraft.scene(last, displayed: store.renderedDisplayContent(for: last, in: room))
        if !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { draft.text = inputText }
        return draft
    }
}
