import SwiftUI
import UIKit

struct MessageBubbleView: View, Equatable {
    // Actions target the same stable session/message IDs. Only redraw changed bubble inputs.
    static func == (lhs: Self, rhs: Self) -> Bool {
        guard lhs.preview === rhs.preview, lhs.message == rhs.message, lhs.renderedDisplayContent == rhs.renderedDisplayContent,
              lhs.avatarFileName == rhs.avatarFileName, lhs.theme == rhs.theme,
              lhs.fontScale == rhs.fontScale, lhs.useListStyle == rhs.useListStyle,
              lhs.enableRichHTMLRendering == rhs.enableRichHTMLRendering,
              lhs.chatVariables == rhs.chatVariables, lhs.messageFloorIndex == rhs.messageFloorIndex,
              lhs.lastMessageFloorIndex == rhs.lastMessageFloorIndex else { return false }
        return lhs.autoContinueProgress == rhs.autoContinueProgress && lhs.isGroupChat == rhs.isGroupChat
            && lhs.totalGroupParticipants == rhs.totalGroupParticipants && lhs.siblingBranchIds == rhs.siblingBranchIds
            && lhs.isLastAssistant == rhs.isLastAssistant && lhs.isGenerating == rhs.isGenerating
            && lhs.isStreaming == rhs.isStreaming && lhs.autoCollapseThinking == rhs.autoCollapseThinking
            && lhs.canReplyToUser == rhs.canReplyToUser
            && lhs.isHighlighted == rhs.isHighlighted && lhs.allowPlayerTurn == rhs.allowPlayerTurn
    }

    @ObservedObject var preview: StoryPreview
    let message: ChatMessage
    var renderedDisplayContent: String? = nil
    let avatarFileName: String?
    let theme: ChatTheme
    var fontScale: CGFloat = 1.0
    var useListStyle: Bool = false
    var enableRichHTMLRendering: Bool = true
    var chatVariables: [String: String] = [:]
    var messageFloorIndex: Int = 0
    var lastMessageFloorIndex: Int = 0
    var autoContinueProgress: AutoContinueProgress? = nil
    var isGroupChat: Bool = false
    var totalGroupParticipants: Int = 1
    var siblingBranchIds: [UUID] = []
    let isLastAssistant: Bool
    let isGenerating: Bool
    let isStreaming: Bool
    let autoCollapseThinking: Bool
    var isHighlighted: Bool = false

    let onSwipe: (Int) -> Void
    let onRegenerate: () -> Void
    let onContinue: () -> Void
    let canReplyToUser: Bool
    let allowPlayerTurn: Bool
    let onPlayerTurn: () -> Void
    let onEdit: () -> Void
    let onBranch: () -> Void
    var onCreateTreeBranch: (() -> Void)? = nil
    var onSwitchBranch: ((UUID) -> Void)? = nil
    var onRewindKeepThis: (() -> Void)? = nil
    let onDelete: () -> Void
    let onPreviewImages: ([String], Int) -> Void
    var onStatDataWrite: ((String) -> Void)? = nil

    @State private var showThinking: Bool = false
    @State private var expandedMonologues: Set<Int> = []
    @State private var showVisualFacts: Bool = false
    @State private var webViewHeight: CGFloat? = nil
    @State private var dedicatedHTMLHeight: CGFloat? = nil

    private var isUser: Bool { message.role == .user }
    private var currentReasoning: String { preview.latest?.reasoning ?? message.reasoning }
    private var currentThought: String { preview.latest?.thought ?? message.privateThought }
    private var displayedText: String { preview.latest == nil ? (renderedDisplayContent ?? message.content) : (preview.latest?.display ?? "") }
    private var resolvedFontSize: CGFloat { CGFloat(theme.fontSize) * fontScale }
    private var mainWebHeightCacheKey: String {
        "main#\(message.id.uuidString)#\(message.currentSwipeIndex)#\(displayedText.hashValue)#\(Int(resolvedFontSize * 10))"
    }
    private var dedicatedWebHeightCacheKey: String {
        "ded#\(message.id.uuidString)#\(message.currentSwipeIndex)#\(message.renderedHTML.hashValue)#\(Int(resolvedFontSize * 10))"
    }
    private var effectiveMainWebHeight: CGFloat {
        webViewHeight
            ?? WebViewHeightCache.shared.height(forKey: mainWebHeightCacheKey)
            ?? WebViewHeightCache.estimatedInitialHeight(for: displayedText, fontSize: resolvedFontSize, lineSpacing: CGFloat(theme.lineSpacing))
    }
    private var effectiveDedicatedWebHeight: CGFloat {
        dedicatedHTMLHeight
            ?? WebViewHeightCache.shared.height(forKey: dedicatedWebHeightCacheKey)
            ?? WebViewHeightCache.estimatedInitialHeight(for: message.renderedHTML, fontSize: max(13, resolvedFontSize - 1), lineSpacing: CGFloat(theme.lineSpacing))
    }
    private var bubbleColor: Color {
        Color(hex: isUser ? theme.userBubbleHex : theme.assistantBubbleHex)
            .opacity(theme.bubbleOpacity)
    }
    private var textColor: Color {
        Color(hex: isUser ? theme.userTextHex : theme.assistantTextHex)
    }
    private var accentColor: Color {
        Color(hex: theme.accentHex)
    }

    private var paragraphParts: [String]? {
        guard theme.mix?.bubbles == .blue, message.role == .assistant,
              !waitingForStory, !useListStyle else { return nil }
        if isStreaming, let frame = preview.latest {
            return ChatParagraphs.parts((frame.paragraphs + [preview.text]).joined(separator: "\n"), streaming: true)
        }
        return ChatParagraphs.parts(displayedText)
    }

    var body: some View {
        let parts = paragraphParts
        HStack(alignment: .top, spacing: 10) {
            if isUser && !useListStyle {
                Spacer(minLength: 42)
            } else if (!isUser || useListStyle) && theme.avatarShape != .hidden {
                AvatarView(
                    fileName: avatarFileName,
                    fallbackTitle: message.senderName,
                    size: 36,
                    shape: theme.avatarShape
                )
                .onTapGesture {
                    if let avatar = avatarFileName {
                        onPreviewImages([avatar], 0)
                    }
                }
            }

            VStack(alignment: (isUser && !useListStyle) ? .trailing : .leading, spacing: 6) {
                if !isUser || useListStyle || isGroupChat {
                    HStack(spacing: 6) {
                        Text(message.senderName)
                            .font(.caption.weight(.semibold))
                            .foregroundColor(isUser ? TavoPalette.plumMuted : accentColor)
                        if isGroupChat {
                            Text(ChatSession.displayName(forScene: message.sceneId))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(TavoPalette.textSecondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.white.opacity(0.06))
                                .clipShape(Capsule())
                            let visibleCharCount = message.visibleTo.filter { $0 != "user" }.count
                            if !message.visibleTo.isEmpty && visibleCharCount < totalGroupParticipants {
                                HStack(spacing: 3) {
                                    Image(systemName: "eye.slash")
                                        .font(.system(size: 9))
                                    Text("仅 \(visibleCharCount) 位在场可见")
                                        .font(.system(size: 9.5, weight: .medium))
                                }
                                .foregroundColor(TavoPalette.champagne.opacity(0.85))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(TavoPalette.champagne.opacity(0.12))
                                .clipShape(Capsule())
                            }
                        }
                        if message.swipes.count > 1 {
                            Text("\(message.currentSwipeIndex + 1) / \(message.swipes.count)")
                                .font(.caption2.monospacedDigit())
                                .foregroundColor(TavoPalette.textTertiary)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 9) {
                    if waitingForStory || !currentReasoning.isEmpty {
                        thinkingSection
                    }

                    if parts == nil && !currentThought.isEmpty {
                        privateThoughtSection
                    }

                    if !message.imageFileNames.isEmpty {
                        imageStrip
                    }

                    if waitingForStory {
                        EmptyView()
                    } else if let parts {
                        LazyVStack(alignment: .leading, spacing: 5) {
                            ForEach(parts.indices, id: \.self) { index in
                                Group {
                                    if isStreaming {
                                        Text(verbatim: parts[index])
                                            .font(.system(size: resolvedFontSize, design: theme.readingDesign))
                                            .foregroundColor(textColor)
                                            .lineSpacing(theme.lineSpacing)
                                    } else {
                                        markdownContentView(parts[index])
                                    }
                                }
                                .padding(.horizontal, 14).padding(.vertical, 9)
                                .background(bubbleColor, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
                            }
                        }
                        .padding(.trailing, 32)
                    } else if isStreaming {
                        VStack(alignment: .leading, spacing: theme.lineSpacing) {
                            if let frame = preview.latest {
                                ForEach(frame.paragraphs.indices, id: \.self) { i in
                                    StableStoryBlock(text: frame.paragraphs[i]).equatable()
                                }
                                Text(verbatim: preview.text)
                            } else {
                                Text(verbatim: displayedText)
                            }
                        }
                        .font(.system(size: resolvedFontSize, design: theme.readingDesign))
                        .foregroundColor(textColor)
                        .lineSpacing(theme.lineSpacing)
                    } else if enableRichHTMLRendering && AutoContinueMerger.requiresRichHTMLRendering(displayedText) {
                        RichMessageWebView(
                            content: displayedText,
                            textHex: isUser ? theme.userTextHex : theme.assistantTextHex,
                            accentHex: theme.accentHex,
                            fontSize: resolvedFontSize,
                            lineSpacing: CGFloat(theme.lineSpacing),
                            customCSS: theme.customCSS,
                            chatVariables: chatVariables,
                            messageFloorIndex: messageFloorIndex,
                            lastMessageFloorIndex: lastMessageFloorIndex,
                            messageSenderName: message.senderName,
                            heightCacheKey: mainWebHeightCacheKey,
                            onStatDataWrite: onStatDataWrite,
                            measuredHeight: Binding(
                                get: { effectiveMainWebHeight },
                                set: { webViewHeight = $0 }
                            )
                        )
                        .frame(maxWidth: .infinity)
                        .frame(height: effectiveMainWebHeight)
                    } else {
                        markdownContentView(displayedText)
                    }

                    if isGenerating && isLastAssistant && !(isStreaming && displayedText.isEmpty), let progress = preview.latest?.progress ?? autoContinueProgress {
                        HStack(spacing: 6) {
                            ProgressView()
                                .scaleEffect(0.65)
                                .tint(accentColor)
                            let detail = progress.targetCharacters > 0
                                ? "\(progress.phaseLabel) · \(progress.currentRound)/\(progress.maxRounds) · \(progress.currentCharacters)/\(progress.targetCharacters) 字"
                                : "\(progress.phaseLabel)…"
                            Text(detail)
                                .font(.caption2.monospacedDigit())
                                .foregroundColor(accentColor)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(accentColor.opacity(0.10))
                        .clipShape(Capsule())
                    }

                    // Independent HTML card rendered by the dedicated HTML model (isolated from story context)
                    if enableRichHTMLRendering && !message.renderedHTML.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Image(systemName: "sparkles.rectangle.stack")
                                    .font(.caption2)
                                Text("客观场景视觉卡片")
                                    .font(.system(size: 10.5, weight: .medium))
                                Spacer()
                                if !message.stateDigest.isEmpty {
                                    Button {
                                        withAnimation(.easeInOut(duration: 0.18)) {
                                            showVisualFacts.toggle()
                                        }
                                        Haptics.selection()
                                    } label: {
                                        HStack(spacing: 3) {
                                            Image(systemName: "eye")
                                            Text(showVisualFacts ? "收起同步事实" : "已同步视角事实")
                                        }
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundColor(accentColor)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(accentColor.opacity(0.12))
                                        .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .foregroundColor(accentColor.opacity(0.82))

                            if showVisualFacts && !message.stateDigest.isEmpty {
                                Text("剧情模型可见事实（0 HTML 占用）：\(message.stateDigest)")
                                    .font(.system(size: 11))
                                    .foregroundColor(textColor.opacity(0.72))
                                    .padding(8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color.white.opacity(0.05))
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }

                            RichMessageWebView(
                                content: message.renderedHTML,
                                textHex: isUser ? theme.userTextHex : theme.assistantTextHex,
                                accentHex: theme.accentHex,
                                fontSize: max(13, resolvedFontSize - 1),
                                lineSpacing: CGFloat(theme.lineSpacing),
                                customCSS: theme.customCSS,
                                chatVariables: chatVariables,
                                messageFloorIndex: messageFloorIndex,
                                lastMessageFloorIndex: lastMessageFloorIndex,
                                messageSenderName: message.senderName,
                                heightCacheKey: dedicatedWebHeightCacheKey,
                                onStatDataWrite: onStatDataWrite,
                                measuredHeight: Binding(
                                    get: { effectiveDedicatedWebHeight },
                                    set: { dedicatedHTMLHeight = $0 }
                                )
                            )
                            .frame(height: effectiveDedicatedWebHeight)
                        }
                        .padding(10)
                        .background(Color.black.opacity(0.22))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(accentColor.opacity(0.22), lineWidth: 0.6)
                        )
                    }
                }
                .padding(.horizontal, parts == nil ? 15 : 0)
                .padding(.vertical, parts == nil ? 12 : 0)
                .frame(maxWidth: (useListStyle || (!isUser && theme.mix?.bubbles != .blue)) ? .infinity : nil, alignment: .leading)
                .background(parts == nil ? bubbleColor : Color.clear)
                .overlay(alignment: .leading) {
                    if theme.mix?.bubbles == .ink && !isUser {
                        Rectangle().fill(accentColor.opacity(0.65)).frame(width: 2)
                    }
                }
                .overlay {
                    LinearGradient(colors: [accentColor.opacity(parts != nil ? 0 : (isUser ? 0.09 : 0.035)), .clear],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                        .allowsHitTesting(false)
                }
                .clipShape(RoundedRectangle(cornerRadius: parts == nil ? theme.bubbleCornerRadius : 0, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: theme.bubbleCornerRadius, style: .continuous)
                        .stroke(
                            isHighlighted ? TavoPalette.champagne : Color.white.opacity(isUser ? 0.12 : 0.08),
                            lineWidth: isHighlighted ? 1.8 : (parts == nil ? 0.65 : 0)
                        )
                )
                .contextMenu {
                    Button {
                        UIPasteboard.general.string = message.content
                        Haptics.selection()
                    } label: {
                        Label("复制文本", systemImage: "doc.on.doc")
                    }
                    Button(action: onEdit) {
                        Label("编辑此消息", systemImage: "pencil")
                    }
                    if let onCreateTreeBranch = onCreateTreeBranch {
                        Button(action: onCreateTreeBranch) {
                            Label("从此节点衍生平行分支", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                        }
                    }
                    Button(action: onBranch) {
                        Label("克隆为独立新会话", systemImage: "arrow.triangle.branch")
                    }
                    if !isUser && isLastAssistant && !isGenerating {
                        Divider()
                        Button(action: onRegenerate) {
                            Label("重新生成候选 (Swipe)", systemImage: "arrow.clockwise")
                        }
                        Button(action: onContinue) {
                            Label("继续续写", systemImage: "text.append")
                        }
                    }
                    Divider()
                    if let onRewindKeepThis = onRewindKeepThis {
                        Button(action: onRewindKeepThis) {
                            Label("回溯至此楼层（保留本条，清后续）", systemImage: "clock.arrow.circlepath")
                        }
                    }
                    Button(role: .destructive, action: onDelete) {
                        Label("删除并回溯（含本条及后续状态）", systemImage: "trash")
                    }
                }

                if isUser {
                    HStack(spacing: 5) {
                        circleActionButton(icon: "pencil", title: "编辑", action: onEdit)
                        if canReplyToUser {
                            circleActionButton(icon: "forward.circle", title: "继续生成", action: onContinue)
                                .accessibilityHint("从本条继续，保留原有后续分支，不重复发送")
                        }
                    }
                    .disabled(isGenerating)
                }
                if siblingBranchIds.count > 1 || (!isUser && message.swipes.count > 1) {
                    actionBar
                }
                if !isUser && isLastAssistant && !isGenerating {
                    HStack(spacing: 5) {
                        circleActionButton(icon: "arrow.counterclockwise", title: "重新生成", action: onRegenerate)
                        circleActionButton(icon: "forward.circle", title: "继续生成", action: onContinue)
                        if allowPlayerTurn {
                            circleActionButton(icon: "bubble.left.and.bubble.right.fill", title: "AI 替我发一轮", action: onPlayerTurn)
                                .accessibilityHint("自动发送一条玩家剧情，再让角色回应。不会发送输入框草稿。")
                        } else {
                            circleActionButton(icon: "pencil", title: "编辑", action: onEdit)
                        }
                    }
                }
            }

            if !isUser && !useListStyle {
                Spacer(minLength: 14)
            }
        }
        .onAppear {
            showThinking = !autoCollapseThinking
        }
    }

    private var waitingForStory: Bool { isStreaming && displayedText.isEmpty }

    private var thinkingSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showThinking.toggle()
                }
                Haptics.selection()
            } label: {
                HStack(spacing: 6) {
                    if waitingForStory {
                        ThinkingEffect(tint: accentColor)
                        Text("正在整理思绪…").font(.caption.weight(.medium))
                    } else {
                        Image(systemName: "sparkles").font(.caption2)
                        Text(showThinking ? "收起内心推演" : "查看思考过程（\(currentReasoning.count) 字）")
                            .font(.caption.weight(.medium))
                    }
                    Spacer()
                    if !currentReasoning.isEmpty {
                        Image(systemName: showThinking ? "chevron.up" : "chevron.down")
                            .font(.caption2)
                    }
                }
                .foregroundColor(accentColor.opacity(0.92))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(currentReasoning.isEmpty)

            if showThinking && !currentReasoning.isEmpty {
                Text(RegexEngine.storyDisplay(currentReasoning, reasoning: true))
                    .font(.system(size: max(12.0, resolvedFontSize - 2)))
                    .foregroundColor(textColor.opacity(0.68))
                    .lineSpacing(4)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.black.opacity(0.22))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    private var privateThoughtSection: some View {
        let blocks = RegexEngine.monologues(currentThought)
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(blocks.indices, id: \.self) { index in
                let open = expandedMonologues.contains(index)
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        if open { expandedMonologues.remove(index) }
                        else { expandedMonologues.insert(index) }
                    }
                    Haptics.selection()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "heart.fill")
                        Text(blocks.count == 1 ? "内心戏" : "内心戏 \(index + 1)")
                        Text("\(blocks[index].count) 字").opacity(0.7)
                        Image(systemName: open ? "chevron.up" : "chevron.down")
                    }
                    .font(.caption.weight(.medium))
                    .foregroundColor(accentColor)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(accentColor.opacity(0.11), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityHint("角色内心独白，其他角色不可见")
                if open {
                    Text(verbatim: blocks[index])
                        .font(.system(size: max(12.0, resolvedFontSize - 1.5))).italic()
                        .foregroundColor(textColor.opacity(0.85)).lineSpacing(4)
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                }
            }
        }
        .onChange(of: message.currentSwipeIndex) { _ in expandedMonologues.removeAll() }
    }

    private var imageStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(message.imageFileNames.enumerated()), id: \.offset) { idx, fileName in
                    MessageThumbnailView(fileName: fileName)
                        .onTapGesture {
                            onPreviewImages(message.imageFileNames, idx)
                        }
                }
            }
        }
    }

    private var actionBar: some View {
        HStack(spacing: 7) {
            if siblingBranchIds.count > 1,
               let currentBranchIdx = siblingBranchIds.firstIndex(of: message.id),
               let onSwitchBranch = onSwitchBranch {
                HStack(spacing: 2) {
                    Button {
                        let prev = (currentBranchIdx - 1 + siblingBranchIds.count) % siblingBranchIds.count
                        onSwitchBranch(siblingBranchIds[prev])
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10, weight: .bold))
                            .frame(width: 22, height: 24)
                    }
                    Text("分支 \(currentBranchIdx + 1)/\(siblingBranchIds.count)")
                        .font(.caption2.monospacedDigit())
                    Button {
                        let next = (currentBranchIdx + 1) % siblingBranchIds.count
                        onSwitchBranch(siblingBranchIds[next])
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                            .frame(width: 22, height: 24)
                    }
                }
                .foregroundColor(TavoPalette.champagne)
                .padding(.horizontal, 6)
                .background(TavoPalette.champagne.opacity(0.12))
                .clipShape(Capsule())
            }

            if !isUser && message.swipes.count > 1 {
                HStack(spacing: 2) {
                    Button { onSwipe(-1) } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10, weight: .bold))
                            .frame(width: 24, height: 24)
                    }
                    Text("\(message.currentSwipeIndex + 1)/\(message.swipes.count)")
                        .font(.caption2.monospacedDigit())
                    Button { onSwipe(1) } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                            .frame(width: 24, height: 24)
                    }
                }
                .foregroundColor(TavoPalette.textSecondary)
                .padding(.horizontal, 4)
                .background(Color.white.opacity(0.07))
                .clipShape(Capsule())
            }

        }
        .padding(.top, 1)
    }

    private func circleActionButton(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .medium))
                    .frame(width: 36, height: 36)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                Text(title).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundColor(.primary)
            .padding(.horizontal, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(ScalePressButtonStyle())
        .accessibilityLabel(title)
    }

    @ViewBuilder
    private func markdownContentView(_ raw: String) -> some View {
        if let attributed = try? AttributedString(
            markdown: raw,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            Text(attributed)
                .font(.system(size: resolvedFontSize, design: theme.readingDesign))
                .foregroundColor(textColor)
                .lineSpacing(theme.lineSpacing)
                .textSelection(.enabled)
        } else {
            Text(raw)
                .font(.system(size: resolvedFontSize, design: theme.readingDesign))
                .foregroundColor(textColor)
                .lineSpacing(theme.lineSpacing)
                .textSelection(.enabled)
        }
    }
}

private struct MessageThumbnailView: View {
    let fileName: String
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let img = image {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 112, height: 112)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(0.08))
                    .frame(width: 112, height: 112)
            }
        }
        .task(id: fileName) {
            if let data = StorageService.shared.loadMediaData(fileName: fileName) {
                image = UIImage(data: data)
            }
        }
    }
}

private struct StableStoryBlock: View, Equatable {
    let text: String
    var body: some View { Text(verbatim: text) }
}
