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
    var onMedia: ((MediaKind, String) -> Void)? = nil
    var onRemoveScene: ((String) -> Void)? = nil
    var onBookmark: (() -> Void)? = nil

    @State private var showThinking: Bool = false
    @State private var expandedMonologues: Set<Int> = []
    @State private var showVisualFacts: Bool = false
    private struct CardHeight {
        let key: String
        let points: CGFloat
    }
    @State private var webViewHeight: CardHeight? = nil
    @State private var dedicatedHTMLHeight: CardHeight? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
    private func htmlCard(_ html: String, key: String, fontSize: CGFloat, measurement: Binding<CardHeight?>) -> some View {
        let spacing = CGFloat(theme.lineSpacing)
        let measured = measurement.wrappedValue
        let height = (measured?.key == key ? measured?.points : nil)
            ?? WebViewHeightCache.shared.height(forKey: key)
            ?? WebViewHeightCache.estimatedInitialHeight(for: html, fontSize: fontSize, lineSpacing: spacing)
        return RichMessageWebView(
            content: html,
            textHex: isUser ? theme.userTextHex : theme.assistantTextHex,
            accentHex: theme.accentHex,
            fontSize: fontSize,
            lineSpacing: spacing,
            customCSS: theme.customCSS,
            chatVariables: chatVariables,
            messageFloorIndex: messageFloorIndex,
            lastMessageFloorIndex: lastMessageFloorIndex,
            messageSenderName: message.senderName,
            heightCacheKey: key,
            onStatDataWrite: onStatDataWrite,
            onHeightChange: { measurement.wrappedValue = CardHeight(key: key, points: $0) }
        )
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .id(key)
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

    private var storyLayout: Bool { !isUser && !useListStyle && theme.mix?.bubbles != .blue }

    private var portrait: some View {
        AvatarView(fileName: avatarFileName, fallbackTitle: message.senderName,
                   size: storyLayout ? 38 : 34, shape: theme.avatarShape)
            .onTapGesture {
                if let avatar = avatarFileName { onPreviewImages([avatar], 0) }
            }
            .accessibilityHidden(avatarFileName == nil)
            .accessibilityLabel("查看\(message.senderName)的头像")
    }

    private var byline: some View {
        HStack(spacing: 8) {
            if storyLayout && theme.avatarShape != .hidden { portrait }
            if message.isBookmarked {
                Image(systemName: "bookmark.fill").font(.caption)
                    .foregroundColor(accentColor).accessibilityLabel("已收藏")
            }
            Text(message.senderName)
                .font(storyLayout ? .subheadline.weight(.semibold) : .caption.weight(.semibold))
                .foregroundColor(storyLayout ? theme.canvasInk : accentColor)
                .lineLimit(1)
                .layoutPriority(1)
            if isGroupChat {
                let sceneLabel = ChatSession.displayName(forScene: message.sceneId)
                if sceneLabel != "默认场景" {
                    Text(sceneLabel)
                        .font(.caption2.weight(.medium))
                        .foregroundColor(theme.canvasInk.opacity(0.82))
                        .lineLimit(1)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(theme.canvasInk.opacity(0.08), in: Capsule())
                }
                let count = message.visibleTo.filter { $0 != "user" }.count
                if !message.visibleTo.isEmpty && count < totalGroupParticipants {
                    Label("仅 \(count) 位可见", systemImage: "eye.slash")
                        .font(.caption2.weight(.medium))
                        .monospacedDigit()
                        .foregroundColor(accentColor)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            if storyLayout && message.swipes.count > 1 {
                Spacer(minLength: 2)
                candidatePicker
            }
            if isLastAssistant, !isGenerating, !isStreaming, !displayedText.isEmpty, let onMedia {
                Spacer(minLength: 0)
                ViewThatFits(in: .horizontal) {
                    mediaButtons(onMedia).fixedSize()
                    mediaButtons(onMedia).labelStyle(.iconOnly).fixedSize()
                    Color.clear.frame(width: 0, height: 0)
                }
                .layoutPriority(-1)
            }
        }
    }

    private func mediaButtons(_ open: @escaping (MediaKind, String) -> Void) -> some View {
        HStack(spacing: 6) {
            Button { open(.speech, displayedText) } label: {
                Label("朗读", systemImage: "speaker.wave.2")
                    .padding(.horizontal, 9).frame(minWidth: 34, minHeight: 30)
                    .liquidGlass(
                        in: Capsule(),
                        tint: Color(hex: theme.backgroundSecondaryHex),
                        tintOpacity: theme.canvasIsLight ? 0.72 : 0.48,
                        isLight: theme.canvasIsLight,
                        shadowRadius: 0,
                        useMaterial: false
                    )
            }
            Button { open(.image, displayedText) } label: {
                Label("配图", systemImage: "photo.artframe")
                    .padding(.horizontal, 9).frame(minWidth: 34, minHeight: 30)
                    .liquidGlass(
                        in: Capsule(),
                        tint: Color(hex: theme.backgroundSecondaryHex),
                        tintOpacity: theme.canvasIsLight ? 0.72 : 0.48,
                        isLight: theme.canvasIsLight,
                        shadowRadius: 0,
                        useMaterial: false
                    )
            }
        }
        .font(.caption.weight(.medium))
        .foregroundColor(accentColor)
        .buttonStyle(ScalePressButtonStyle(scale: 0.94))
    }

    var body: some View {
        let parts = paragraphParts
        HStack(alignment: .top, spacing: 8) {
            if isUser && !useListStyle {
                Spacer(minLength: 34)
            } else if !storyLayout && theme.avatarShape != .hidden {
                portrait
            }

            VStack(alignment: (isUser && !useListStyle) ? .trailing : .leading, spacing: storyLayout ? 9 : 5) {
                if !isUser || useListStyle || isGroupChat { byline }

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
                        VStack(alignment: .leading, spacing: 5) {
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
                        htmlCard(displayedText, key: mainWebHeightCacheKey, fontSize: resolvedFontSize,
                                 measurement: $webViewHeight)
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
                        let headerInk = theme.canvasIsLight ? Color(hex: "#2B3648") : accentColor.opacity(0.92)
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                Image(systemName: "sparkles.rectangle.stack")
                                    .font(.caption2.weight(.semibold))
                                Text("客观场景视觉卡片")
                                    .font(.caption2.weight(.semibold))
                                Spacer()
                                if !message.stateDigest.isEmpty {
                                    Button {
                                        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.84)) {
                                            showVisualFacts.toggle()
                                        }
                                        Haptics.selection()
                                    } label: {
                                        HStack(spacing: 3) {
                                            Image(systemName: "eye")
                                            Text(showVisualFacts ? "收起同步事实" : "已同步视角事实")
                                        }
                                        .font(.caption2.weight(.medium))
                                        .foregroundColor(theme.canvasIsLight ? Color(hex: "#1E293B") : accentColor)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3.5)
                                        .background(
                                            theme.canvasIsLight ? Color.black.opacity(0.06) : accentColor.opacity(0.14),
                                            in: Capsule()
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .foregroundColor(headerInk)

                            if showVisualFacts && !message.stateDigest.isEmpty {
                                Text("剧情模型可见事实（0 HTML 占用）：\(message.stateDigest)")
                                    .font(.caption2)
                                    .foregroundColor(theme.canvasIsLight ? Color(hex: "#475569") : textColor.opacity(0.76))
                                    .padding(9)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(theme.canvasIsLight ? Color.black.opacity(0.04) : Color.white.opacity(0.05))
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
                            }

                            htmlCard(message.renderedHTML, key: dedicatedWebHeightCacheKey,
                                     fontSize: max(13, resolvedFontSize - 1), measurement: $dedicatedHTMLHeight)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .padding(11)
                        .background(theme.canvasIsLight ? Color(hex: "#F8FAFC").opacity(0.95) : Color.black.opacity(0.28))
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(
                                    theme.canvasIsLight ? Color.black.opacity(0.08) : Color.white.opacity(0.12),
                                    lineWidth: 0.65
                                )
                                .allowsHitTesting(false)
                        )
                        .shadow(color: .black.opacity(theme.canvasIsLight ? 0.06 : 0.20), radius: 8, x: 0, y: 3)
                    }
                    if let file = message.sceneFiles.first {
                        SceneIllustration(file: file, count: message.sceneFiles.count,
                                          open: { onPreviewImages(message.sceneFiles, 0) },
                                          remove: { onRemoveScene?(file) })
                            .id(file)
                    }
                }
                .padding(.horizontal, parts == nil ? (storyLayout ? 18 : 14) : 0)
                .padding(.vertical, parts == nil ? (storyLayout ? 16 : 10) : 0)
                .frame(maxWidth: (useListStyle || (!isUser && theme.mix?.bubbles != .blue)) ? .infinity : nil, alignment: .leading)
                .background {
                    if parts == nil {
                        let radius = storyLayout ? max(theme.bubbleCornerRadius, 22) : theme.bubbleCornerRadius
                        ZStack {
                            RoundedRectangle(cornerRadius: radius, style: .continuous)
                                .fill(bubbleColor.opacity(theme.canvasIsLight ? 0.96 : 0.90))
                            RoundedRectangle(cornerRadius: radius, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            Color.white.opacity(theme.canvasIsLight ? 0.22 : (isUser ? 0.11 : 0.08)),
                                            .clear
                                        ],
                                        startPoint: .topLeading,
                                        endPoint: .center
                                    )
                                )
                        }
                    }
                }
                .overlay(alignment: .leading) {
                    if theme.mix?.bubbles == .ink && !isUser {
                        Rectangle().fill(accentColor.opacity(0.65)).frame(width: 2)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: parts == nil ? (storyLayout ? max(theme.bubbleCornerRadius, 22) : theme.bubbleCornerRadius) : 0, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: storyLayout ? max(theme.bubbleCornerRadius, 22) : theme.bubbleCornerRadius, style: .continuous)
                        .strokeBorder(
                            isHighlighted
                                ? AnyShapeStyle(accentColor)
                                : AnyShapeStyle(
                                    LinearGradient(
                                        colors: [
                                            theme.canvasIsLight ? Color.white.opacity(0.70) : Color.white.opacity(isUser ? 0.24 : 0.20),
                                            theme.canvasIsLight ? Color.black.opacity(0.06) : Color.white.opacity(0.04)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                ),
                            lineWidth: isHighlighted ? 1.8 : (parts == nil ? 0.65 : 0)
                        )
                        .allowsHitTesting(false)
                )
                .shadow(
                    color: parts == nil ? Color.black.opacity(theme.canvasIsLight ? 0.05 : 0.20) : .clear,
                    radius: theme.canvasIsLight ? 4 : 7,
                    x: 0,
                    y: theme.canvasIsLight ? 1.5 : 3
                )
                .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: message.currentSwipeIndex)
                .contextMenu {
                    Button {
                        UIPasteboard.general.string = message.content
                        Haptics.selection()
                    } label: {
                        Label("复制文本", systemImage: "doc.on.doc")
                    }
                    if let onBookmark, !isStreaming {
                        Button(action: onBookmark) {
                            Label(message.isBookmarked ? "取消收藏" : "收藏消息",
                                  systemImage: message.isBookmarked ? "bookmark.slash" : "bookmark")
                        }
                    }
                    if let onMedia, !isStreaming, !displayedText.isEmpty {
                        if message.role == .assistant {
                            Button { onMedia(.speech, displayedText) } label: {
                                Label("朗读回复", systemImage: "speaker.wave.2")
                            }
                        }
                        Button { onMedia(.image, displayedText) } label: {
                            Label("给这条剧情配图", systemImage: "photo.artframe")
                        }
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
                        messageAction(icon: "pencil", title: "编辑", action: onEdit)
                        if canReplyToUser {
                            messageAction(icon: "forward.circle", title: "继续生成", action: onContinue)
                                .accessibilityHint("从本条继续，保留原有后续分支，不重复发送")
                        }
                    }
                    .disabled(isGenerating)
                }
                if siblingBranchIds.count > 1 || showCandidateBelow {
                    actionBar
                }
                if !isUser && isLastAssistant && !isGenerating {
                    ViewThatFits(in: .horizontal) {
                        responseActions(horizontalLabels: true)
                        responseActions(horizontalLabels: false)
                    }
                }
            }

            if !isUser && !useListStyle && !storyLayout {
                Spacer(minLength: 8)
            }
        }
        .onAppear {
            showThinking = !autoCollapseThinking
        }
    }

    private var waitingForStory: Bool { isStreaming && displayedText.isEmpty }

    private var thinkingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.82)) {
                    showThinking.toggle()
                }
                Haptics.selection()
            } label: {
                HStack(spacing: 7) {
                    if waitingForStory {
                        ThinkingEffect(tint: accentColor)
                        LiquidShimmerText(
                            text: "正在整理思绪…",
                            baseColor: accentColor.opacity(0.90),
                            highlightColor: theme.canvasIsLight ? accentColor : .white,
                            font: .caption.weight(.medium)
                        )
                    } else {
                        Image(systemName: "sparkles").font(.caption2)
                        Text(showThinking ? "收起内心推演" : "查看思考过程（\(currentReasoning.count) 字）")
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                    }
                    Spacer()
                    if !currentReasoning.isEmpty {
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .rotationEffect(.degrees(showThinking ? 180 : 0))
                    }
                }
                .foregroundColor(accentColor.opacity(0.92))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(theme.canvasIsLight ? Color.black.opacity(0.04) : Color.white.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            }
            .buttonStyle(ScalePressButtonStyle(scale: 0.985))
            .disabled(currentReasoning.isEmpty)

            if showThinking && !currentReasoning.isEmpty {
                Text(RegexEngine.storyDisplay(currentReasoning, reasoning: true))
                    .font(.system(size: max(12.0, resolvedFontSize - 2)))
                    .foregroundColor(textColor.opacity(0.72))
                    .lineSpacing(4.5)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.canvasIsLight ? Color.black.opacity(0.035) : Color.black.opacity(0.24))
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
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

    private var showCandidateBelow: Bool {
        !isUser && message.swipes.count > 1 && !storyLayout
    }

    private var candidatePicker: some View {
        pageControl("候选", index: message.currentSwipeIndex, count: message.swipes.count, move: onSwipe)
    }

    @ViewBuilder private var branchPicker: some View {
        if siblingBranchIds.count > 1, let index = siblingBranchIds.firstIndex(of: message.id),
           let onSwitchBranch {
            let count = siblingBranchIds.count
            pageControl("分支", index: index, count: count) { offset in
                onSwitchBranch(siblingBranchIds[(index + offset + count) % count])
            }
        }
    }

    private var actionBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                branchPicker
                if showCandidateBelow { candidatePicker }
            }
            VStack(alignment: .leading, spacing: 4) {
                branchPicker
                if showCandidateBelow { candidatePicker }
            }
        }
    }

    private func pageControl(_ title: String, index: Int, count: Int, move: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 0) {
            Button { move(-1) } label: {
                Image(systemName: "chevron.left").frame(width: 34, height: 34).contentShape(Rectangle())
            }.accessibilityLabel("上一个\(title)")
            Text("\(title) \(index + 1)/\(count)").monospacedDigit().lineLimit(1)
            Button { move(1) } label: {
                Image(systemName: "chevron.right").frame(width: 34, height: 34).contentShape(Rectangle())
            }.accessibilityLabel("下一个\(title)")
        }
        .buttonStyle(.plain)
        .font(.caption.weight(.medium))
        .foregroundColor(theme.canvasInk.opacity(0.88))
        .liquidGlass(
            in: Capsule(),
            tint: Color(hex: theme.backgroundSecondaryHex),
            tintOpacity: theme.canvasIsLight ? 0.78 : 0.50,
            isLight: theme.canvasIsLight,
            shadowRadius: 0,
            useMaterial: false
        )
    }

    private func responseActions(horizontalLabels: Bool) -> some View {
        HStack(spacing: 0) {
            messageAction(icon: "arrow.counterclockwise", title: "重新生成", inline: horizontalLabels, action: onRegenerate)
            messageAction(icon: "text.append", title: "继续生成", inline: horizontalLabels, action: onContinue)
            if allowPlayerTurn {
                messageAction(icon: "wand.and.stars", title: "AI 替我发一轮", inline: horizontalLabels, action: onPlayerTurn)
                    .accessibilityHint("自动发送一条玩家剧情，再让角色回应。不会发送输入框草稿。")
            } else {
                messageAction(icon: "pencil", title: "编辑", inline: horizontalLabels, action: onEdit)
            }
        }
        .padding(.horizontal, 4)
        .liquidGlass(
            in: Capsule(),
            tint: Color(hex: theme.backgroundSecondaryHex),
            tintOpacity: theme.canvasIsLight ? 0.78 : 0.52,
            isLight: theme.canvasIsLight,
            shadowRadius: 0,
            useMaterial: false
        )
    }

    private func messageAction(icon: String, title: String, inline: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            let layout = inline ? AnyLayout(HStackLayout(spacing: 5)) : AnyLayout(VStackLayout(spacing: 3))
            layout {
                Image(systemName: icon).font(.system(size: 14, weight: .medium))
                    .foregroundColor(accentColor)
                Text(title).font(.caption.weight(.medium)).lineLimit(inline ? 1 : 2)
            }
            .foregroundColor(theme.canvasInk.opacity(0.88))
            .padding(.horizontal, inline ? 10 : 6)
            .padding(.vertical, inline ? 0 : 6)
            .frame(minHeight: 44)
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
    @Environment(\.avatarStorage) private var storage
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
        .task(id: "\(storage.mediaDirectory.path)/\(fileName)") {
            guard let url = storage.mediaURL(for: fileName) else {
                image = nil
                return
            }
            let key = "\(url.path)#336"
            if let cached = AvatarImageCache.shared.image(forKey: key) {
                image = cached
                return
            }
            let decoded = await GalleryImageLoader.shared.image(at: url, pixels: 336, cached: true)
            guard !Task.isCancelled else { return }
            image = decoded
        }
    }
}

private struct StableStoryBlock: View, Equatable {
    let text: String
    var body: some View { Text(verbatim: text) }
}
