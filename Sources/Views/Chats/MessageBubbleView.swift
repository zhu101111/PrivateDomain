import SwiftUI
import UIKit

struct MessageBubbleView: View {
    let message: ChatMessage
    let avatarFileName: String?
    let theme: ChatTheme
    var fontScale: CGFloat = 1.0
    var useListStyle: Bool = false
    let isLastAssistant: Bool
    let isGenerating: Bool
    let autoCollapseThinking: Bool
    var isHighlighted: Bool = false

    let onSwipe: (Int) -> Void
    let onRegenerate: () -> Void
    let onContinue: () -> Void
    let onEdit: () -> Void
    let onBranch: () -> Void
    let onDelete: () -> Void
    let onPreviewImages: ([String], Int) -> Void

    @State private var showThinking: Bool = false

    private var isUser: Bool { message.role == .user }
    private var resolvedFontSize: CGFloat { CGFloat(theme.fontSize) * fontScale }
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

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if isUser && !useListStyle {
                Spacer(minLength: 36)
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

            VStack(alignment: (isUser && !useListStyle) ? .trailing : .leading, spacing: 5) {
                HStack(spacing: 6) {
                    if !isUser || useListStyle {
                        Text(message.senderName)
                            .font(.caption.weight(.semibold))
                            .foregroundColor(isUser ? Color(hex: "#A855F7") : accentColor.opacity(0.95))
                    }
                    if message.swipes.count > 1 {
                        Text("\(message.currentSwipeIndex + 1)/\(message.swipes.count)")
                            .font(.caption2.monospacedDigit())
                            .foregroundColor(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    if !message.reasoning.isEmpty {
                        thinkingSection
                    }

                    if !message.imageFileNames.isEmpty {
                        imageStrip
                    }

                    if message.content.isEmpty && isGenerating && isLastAssistant {
                        HStack(spacing: 8) {
                            ProgressView()
                                .scaleEffect(0.8)
                                .tint(textColor)
                            Text("正在构思回复…")
                                .font(.footnote)
                                .foregroundColor(textColor.opacity(0.75))
                        }
                    } else {
                        markdownContentView(message.content)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .frame(maxWidth: useListStyle ? .infinity : nil, alignment: .leading)
                .background(bubbleColor)
                .clipShape(RoundedRectangle(cornerRadius: theme.bubbleCornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: theme.bubbleCornerRadius, style: .continuous)
                        .stroke(
                            isHighlighted ? Color(hex: "#F59E0B") : Color.white.opacity(isUser ? 0.14 : 0.08),
                            lineWidth: isHighlighted ? 2.0 : 0.7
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
                    Button(action: onBranch) {
                        Label("从此处创建分支", systemImage: "arrow.triangle.branch")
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
                    Button(role: .destructive, action: onDelete) {
                        Label("删除消息", systemImage: "trash")
                    }
                }

                // Tavo-style clean mini round action icons below assistant message
                if !isUser && (message.swipes.count > 1 || (isLastAssistant && !isGenerating)) {
                    actionBar
                }
            }

            if !isUser && !useListStyle {
                Spacer(minLength: 20)
            }
        }
        .onAppear {
            showThinking = !autoCollapseThinking
        }
    }

    private var thinkingSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showThinking.toggle()
                }
                Haptics.selection()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "brain.head.profile")
                        .font(.caption)
                    Text(showThinking ? "收起思考过程" : "展开思考过程（\(message.reasoning.count) 字）")
                        .font(.caption.weight(.medium))
                    Spacer()
                    Image(systemName: showThinking ? "chevron.up" : "chevron.down")
                        .font(.caption2)
                }
                .foregroundColor(accentColor)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.22))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)

            if showThinking {
                Text(message.reasoning)
                    .font(.system(size: max(12.0, resolvedFontSize - 2)))
                    .foregroundColor(textColor.opacity(0.75))
                    .lineSpacing(3)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.black.opacity(0.18))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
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
        HStack(spacing: 8) {
            if message.swipes.count > 1 {
                HStack(spacing: 3) {
                    Button { onSwipe(-1) } label: {
                        Image(systemName: "chevron.left")
                            .font(.caption2.weight(.bold))
                            .padding(6)
                    }
                    Text("\(message.currentSwipeIndex + 1)/\(message.swipes.count)")
                        .font(.caption2.monospacedDigit())
                    Button { onSwipe(1) } label: {
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                            .padding(6)
                    }
                }
                .foregroundColor(.white.opacity(0.85))
                .background(Color.white.opacity(0.1))
                .clipShape(Capsule())
            }

            if isLastAssistant && !isGenerating {
                circleActionButton(icon: "arrow.clockwise", action: onRegenerate)
                circleActionButton(icon: "text.append", action: onContinue)
                circleActionButton(icon: "square.and.pencil", action: onEdit)
            }
        }
    }

    private func circleActionButton(icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.white.opacity(0.85))
                .frame(width: 28, height: 28)
                .background(Color.white.opacity(0.12))
                .clipShape(Circle())
        }
        .buttonStyle(ScalePressButtonStyle())
    }

    @ViewBuilder
    private func markdownContentView(_ raw: String) -> some View {
        if let attributed = try? AttributedString(
            markdown: raw,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            Text(attributed)
                .font(.system(size: resolvedFontSize))
                .foregroundColor(textColor)
                .lineSpacing(theme.lineSpacing)
                .textSelection(.enabled)
        } else {
            Text(raw)
                .font(.system(size: resolvedFontSize))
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
                    .fill(Color.white.opacity(0.1))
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
