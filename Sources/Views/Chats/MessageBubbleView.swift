import SwiftUI
import UIKit

struct MessageBubbleView: View {
    let message: ChatMessage
    let avatarFileName: String?
    let theme: ChatTheme
    let isLastAssistant: Bool
    let isGenerating: Bool
    let autoCollapseThinking: Bool

    let onSwipe: (Int) -> Void
    let onRegenerate: () -> Void
    let onContinue: () -> Void
    let onEdit: () -> Void
    let onBranch: () -> Void
    let onDelete: () -> Void
    let onPreviewImages: ([String], Int) -> Void

    @State private var showThinking: Bool = false

    private var isUser: Bool { message.role == .user }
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
            if isUser {
                Spacer(minLength: 36)
            } else if theme.avatarShape != .hidden {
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

            VStack(alignment: isUser ? .trailing : .leading, spacing: 5) {
                HStack(spacing: 6) {
                    if !isUser {
                        Text(message.senderName)
                            .font(.caption.weight(.semibold))
                            .foregroundColor(accentColor.opacity(0.95))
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
                .background(bubbleColor)
                .clipShape(RoundedRectangle(cornerRadius: theme.bubbleCornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: theme.bubbleCornerRadius, style: .continuous)
                        .stroke(Color.white.opacity(isUser ? 0.12 : 0.08), lineWidth: 0.7)
                )
                .contextMenu {
                    Button {
                        UIPasteboard.general.string = message.content
                        Haptics.selection()
                    } label: {
                        Label("复制文本", systemImage: "doc.on.doc")
                    }
                    Button {
                        onEdit()
                    } label: {
                        Label("编辑此消息", systemImage: "pencil")
                    }
                    Button {
                        onBranch()
                    } label: {
                        Label("从此处创建分支", systemImage: "arrow.triangle.branch")
                    }
                    if !isUser && isLastAssistant && !isGenerating {
                        Divider()
                        Button {
                            onRegenerate()
                        } label: {
                            Label("重新生成候选 (Swipe)", systemImage: "arrow.clockwise")
                        }
                        Button {
                            onContinue()
                        } label: {
                            Label("继续续写", systemImage: "text.append")
                        }
                    }
                    Divider()
                    Button(role: .destructive) {
                        onDelete()
                    } label: {
                        Label("删除消息", systemImage: "trash")
                    }
                }

                if !isUser && (message.swipes.count > 1 || (isLastAssistant && !isGenerating)) {
                    actionBar
                }
            }

            if !isUser {
                Spacer(minLength: 22)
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
                    .font(.system(size: max(12.5, theme.fontSize - 2)))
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
        HStack(spacing: 12) {
            if message.swipes.count > 1 {
                HStack(spacing: 4) {
                    Button { onSwipe(-1) } label: {
                        Image(systemName: "chevron.left")
                            .font(.caption.weight(.semibold))
                            .padding(6)
                    }
                    Text("\(message.currentSwipeIndex + 1)/\(message.swipes.count)")
                        .font(.caption2.monospacedDigit())
                    Button { onSwipe(1) } label: {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .padding(6)
                    }
                }
                .foregroundColor(.secondary)
                .background(Color.white.opacity(0.08))
                .clipShape(Capsule())
            }

            if isLastAssistant && !isGenerating {
                Button(action: onRegenerate) {
                    Label("重生成", systemImage: "arrow.clockwise")
                        .font(.caption2.weight(.medium))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.08))
                        .clipShape(Capsule())
                }
                .buttonStyle(ScalePressButtonStyle())

                Button(action: onContinue) {
                    Label("续写", systemImage: "text.append")
                        .font(.caption2.weight(.medium))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.08))
                        .clipShape(Capsule())
                }
                .buttonStyle(ScalePressButtonStyle())
            }
        }
    }

    @ViewBuilder
    private func markdownContentView(_ raw: String) -> some View {
        if let attributed = try? AttributedString(
            markdown: raw,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            Text(attributed)
                .font(.system(size: theme.fontSize))
                .foregroundColor(textColor)
                .lineSpacing(theme.lineSpacing)
                .textSelection(.enabled)
        } else {
            Text(raw)
                .font(.system(size: theme.fontSize))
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
