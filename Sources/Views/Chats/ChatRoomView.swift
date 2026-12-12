import PhotosUI
import SwiftUI
import UIKit

struct ChatRoomView: View {
    @EnvironmentObject private var store: TavernStore
    let sessionId: UUID
    @Binding var highlightedMessageId: UUID?
    let onOpenLeftDrawer: () -> Void
    let onOpenRightDrawer: () -> Void

    @State private var inputText: String = ""
    @State private var pendingImageData: [Data] = []
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var showingQuickPhrases: Bool = false
    @State private var editingMessage: ChatMessage?
    @State private var editingDraft: String = ""
    @State private var previewGallery: (files: [String], index: Int)?
    @State private var bgImage: UIImage?

    private var session: ChatSession? {
        store.workspace.sessions.first(where: { $0.id == sessionId })
    }

    var body: some View {
        Group {
            if let session = session {
                let theme = store.resolvedTheme(for: session)
                let isGenerating = store.isGeneratingSessionIds.contains(sessionId)
                let groupChars = store.characters(for: session)
                let fontScale = CGFloat(max(70, min(160, session.fontScalePercent))) / 100.0

                ZStack {
                    backgroundLayer(theme: theme, enableBackground: session.enableBackground)

                    VStack(spacing: 0) {
                        topBar(session: session, theme: theme)
                        statusHeaderStrip(session: session, theme: theme)

                        ScrollViewReader { proxy in
                            ScrollView {
                                LazyVStack(spacing: session.useListStyle ? 10 : 14) {
                                    ForEach(session.messages) { msg in
                                        let isLastAssistant = (msg.id == session.messages.last?.id && msg.role == .assistant)
                                        let speakerCard = store.character(for: msg.speakerCharacterId ?? session.primaryCharacterId)
                                        MessageBubbleView(
                                            message: msg,
                                            avatarFileName: msg.role == .user ? store.resolvedPersona(for: session).avatarFileName : speakerCard?.avatarFileName,
                                            theme: theme,
                                            fontScale: fontScale,
                                            useListStyle: session.useListStyle,
                                            isLastAssistant: isLastAssistant,
                                            isGenerating: isGenerating,
                                            autoCollapseThinking: store.workspace.autoCollapseThinking,
                                            isHighlighted: highlightedMessageId == msg.id,
                                            onSwipe: { delta in
                                                store.swipeMessage(in: sessionId, messageId: msg.id, delta: delta)
                                            },
                                            onRegenerate: {
                                                store.regenerateLastMessage(in: sessionId)
                                            },
                                            onContinue: {
                                                store.continueLastMessage(in: sessionId)
                                            },
                                            onEdit: {
                                                editingMessage = msg
                                                editingDraft = msg.content
                                            },
                                            onBranch: {
                                                _ = store.branchSession(from: sessionId, upToMessageId: msg.id)
                                            },
                                            onDelete: {
                                                store.deleteMessage(in: sessionId, messageId: msg.id)
                                            },
                                            onPreviewImages: { files, idx in
                                                previewGallery = (files, idx)
                                            }
                                        )
                                        .id(msg.id)
                                    }
                                    Color.clear.frame(height: 12).id("bottom_anchor")
                                }
                                .padding(.horizontal, 14)
                                .padding(.top, 10)
                            }
                            .onChange(of: session.messages.count) { _ in
                                withAnimation(.easeOut(duration: 0.2)) {
                                    proxy.scrollTo("bottom_anchor", anchor: .bottom)
                                }
                            }
                            .onChange(of: highlightedMessageId) { targetId in
                                if let id = targetId {
                                    withAnimation(.easeInOut(duration: 0.28)) {
                                        proxy.scrollTo(id, anchor: .center)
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
                                proxy.scrollTo("bottom_anchor", anchor: .bottom)
                            }
                        }

                        if session.isGroupChat && groupChars.count > 1 {
                            groupSpeakerStrip(characters: groupChars, isGenerating: isGenerating, theme: theme)
                        }

                        if showingQuickPhrases && !store.workspace.quickPhrases.isEmpty {
                            quickPhraseBar(theme: theme)
                        }

                        inputComposer(session: session, theme: theme, isGenerating: isGenerating)
                    }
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

    private func topBar(session: ChatSession, theme: ChatTheme) -> some View {
        HStack(spacing: 12) {
            Button(action: onOpenLeftDrawer) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundColor(.white.opacity(0.92))
                    .frame(width: 36, height: 36)
            }

            Spacer()

            VStack(spacing: 1) {
                Text(session.title)
                    .font(.headline)
                    .foregroundColor(.white)
                    .lineLimit(1)
                if session.isGroupChat {
                    Text("群聊 · \(session.characterIds.count) 人")
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.65))
                }
            }

            Spacer()

            Button(action: onOpenRightDrawer) {
                Image(systemName: "sidebar.right")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundColor(.white.opacity(0.92))
                    .frame(width: 36, height: 36)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.28))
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

    @ViewBuilder
    private func statusHeaderStrip(session: ChatSession, theme: ChatTheme) -> some View {
        if store.workspace.showTokenCounter {
            let preset = store.resolvedPreset(for: session)
            let tokens = store.lastEstimatedTokensBySession[sessionId] ?? 0
            let loreCount = store.lastLoreCountBySession[sessionId] ?? 0
            let apiLabel = store.resolvedAPIDisplayLabel(for: session)

            HStack(spacing: 10) {
                Label(apiLabel, systemImage: "cpu")
                    .lineLimit(1)
                Spacer()
                if loreCount > 0 {
                    Label("世界书 \(loreCount)", systemImage: "book.closed.fill")
                        .foregroundColor(Color(hex: theme.accentHex))
                }
                if tokens > 0 {
                    Text("~\(tokens)/\(preset.maxContextTokens) tok")
                        .monospacedDigit()
                }
            }
            .font(.caption2)
            .foregroundColor(.white.opacity(0.72))
            .padding(.horizontal, 14)
            .padding(.vertical, 5)
            .background(Color.black.opacity(0.22))
        }
    }

    private func groupSpeakerStrip(characters: [CharacterCard], isGenerating: Bool, theme: ChatTheme) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                Text("指定发言")
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.7))
                ForEach(characters) { card in
                    Button {
                        store.triggerGroupSpeakerReply(in: sessionId, speakerId: card.id)
                    } label: {
                        HStack(spacing: 6) {
                            AvatarView(fileName: card.avatarFileName, fallbackTitle: card.displayName, size: 24, shape: .circle)
                            Text(card.displayName)
                                .font(.caption.weight(.medium))
                                .foregroundColor(.white)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.14))
                        .clipShape(Capsule())
                    }
                    .disabled(isGenerating)
                    .buttonStyle(ScalePressButtonStyle())
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
        }
        .background(Color.black.opacity(0.24))
    }

    private func quickPhraseBar(theme: ChatTheme) -> some View {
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
                            .foregroundColor(.white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(Color(hex: theme.accentHex).opacity(0.32))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(ScalePressButtonStyle())
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
        }
        .background(Color.black.opacity(0.26))
    }

    private func inputComposer(session: ChatSession, theme: ChatTheme, isGenerating: Bool) -> some View {
        VStack(spacing: 8) {
            if !pendingImageData.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(pendingImageData.enumerated()), id: \.offset) { idx, data in
                            ZStack(alignment: .topTrailing) {
                                if let img = UIImage(data: data) {
                                    Image(uiImage: img)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 58, height: 58)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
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
                    .padding(.horizontal, 14)
                }
            }

            // Tavo-style floating rounded pill composer
            HStack(alignment: .bottom, spacing: 8) {
                PhotosPicker(selection: $selectedPhotoItems, maxSelectionCount: 3, matching: .images) {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.white.opacity(0.85))
                        .frame(width: 34, height: 34)
                }
                .onChange(of: selectedPhotoItems) { items in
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

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        showingQuickPhrases.toggle()
                    }
                    Haptics.selection()
                } label: {
                    Image(systemName: showingQuickPhrases ? "bolt.fill" : "bolt")
                        .font(.system(size: 16))
                        .foregroundColor(showingQuickPhrases ? Color(hex: theme.accentHex) : .white.opacity(0.75))
                        .frame(width: 28, height: 34)
                }

                TextField("随便聊聊…", text: $inputText, axis: .vertical)
                    .lineLimit(1...5)
                    .foregroundColor(.white)
                    .padding(.vertical, 7)

                if isGenerating {
                    Button {
                        store.stopGeneration(for: sessionId)
                        Haptics.medium()
                    } label: {
                        Image(systemName: "stop.circle.fill")
                            .font(.system(size: 30))
                            .foregroundColor(.red)
                    }
                } else {
                    Button {
                        let text = inputText
                        let imgs = pendingImageData
                        inputText = ""
                        pendingImageData = []
                        store.sendUserMessage(in: sessionId, text: text, attachedImageData: imgs)
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 30))
                            .foregroundStyle(
                                (inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && pendingImageData.isEmpty)
                                ? LinearGradient(colors: [.gray, .gray], startPoint: .leading, endPoint: .trailing)
                                : TavoPalette.primaryGradient
                            )
                    }
                    .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && pendingImageData.isEmpty)
                    .buttonStyle(ScalePressButtonStyle())
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Color.white.opacity(0.1), lineWidth: 0.8)
            )
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(.ultraThinMaterial)
        .background(Color.black.opacity(0.32))
    }
}
