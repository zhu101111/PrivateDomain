import SwiftUI

enum ChatLook: String, Codable, CaseIterable, Sendable {
    case mist = "雾海", ink = "夜读", blue = "澄蓝"
    var title: String {
        switch self {
        case .mist: return "① 雾海"
        case .ink: return "③ 夜读"
        case .blue: return "④ 即时聊天"
        }
    }
    private static let palettes = Dictionary(uniqueKeysWithValues: ChatLook.allCases.map { ($0, $0.makePalette()) })
    var palette: ChatTheme { Self.palettes[self] ?? makePalette() }
    private func makePalette() -> ChatTheme {
        switch self {
        case .mist:
            return ChatTheme(name: rawValue, backgroundHex: "#282A36", backgroundSecondaryHex: "#282A36",
                userBubbleHex: "#285752", userTextHex: "#E1FAF1", assistantBubbleHex: "#20373F",
                assistantTextHex: "#DFEEEF", accentHex: "#8EDBC7", bubbleOpacity: 0.88,
                bubbleCornerRadius: 18, fontSize: 16, lineSpacing: 6, avatarShape: .rounded)
        case .ink:
            return ChatTheme(name: rawValue, backgroundHex: "#141210", backgroundSecondaryHex: "#141210",
                userBubbleHex: "#473744", userTextHex: "#F2DDD4", assistantBubbleHex: "#302A34",
                assistantTextHex: "#E9DED5", accentHex: "#E2B88E", bubbleOpacity: 0.80,
                bubbleCornerRadius: 6, fontSize: 17, lineSpacing: 8, avatarShape: .hidden)
        case .blue:
            return ChatTheme(name: rawValue, backgroundHex: "#FFFFFF", backgroundSecondaryHex: "#FFFFFF",
                userBubbleHex: "#5063FF", userTextHex: "#FFFFFF", assistantBubbleHex: "#F2F3F7",
                assistantTextHex: "#1B1E26", accentHex: "#4255DF", bubbleOpacity: 1,
                bubbleCornerRadius: 23, fontSize: 16, lineSpacing: 4, avatarShape: .circle)
        }
    }
    var design: Font.Design { self == .ink ? .serif : self == .blue ? .rounded : .default }
    var radius: CGFloat { self == .ink ? 10 : self == .blue ? 28 : 18 }
}

struct ChatMix: Codable, Hashable, Sendable {
    var background: ChatLook
    var bubbles: ChatLook
    var type: ChatLook
    var composer: ChatLook
    var avatar: ChatLook

    init(_ look: ChatLook) {
        background = look
        bubbles = look
        type = look
        composer = look
        avatar = look
    }

    var normalized: ChatMix {
        if bubbles == .blue { return ChatMix(.blue) }
        var result = self
        if background == .blue { result.background = bubbles }
        if type == .blue { result.type = bubbles }
        if composer == .blue { result.composer = bubbles }
        if avatar == .blue { result.avatar = bubbles }
        return result
    }

    var theme: ChatTheme {
        if self != normalized { return normalized.theme }
        var result = bubbles.palette
        result.id = UUID()
        result.backgroundHex = background.palette.backgroundHex
        result.backgroundSecondaryHex = background.palette.backgroundSecondaryHex
        result.fontSize = type.palette.fontSize
        result.lineSpacing = type.palette.lineSpacing
        result.avatarShape = avatar.palette.avatarShape
        result.mix = self
        return result
    }
}

extension ChatTheme {
    static let instantPreset = ChatMix(.blue).theme
    var inputRadius: CGFloat { mix?.composer.radius ?? 26 }
    var inputColor: Color { Color(hex: mix?.composer.palette.assistantBubbleHex ?? assistantBubbleHex) }
    var inputAccent: Color { mix.map { Color(hex: $0.composer.palette.accentHex) } ?? canvasAccent }
    var inputInk: Color { Color(hex: mix?.composer.palette.assistantTextHex ?? assistantTextHex) }
    var sendInk: Color {
        Self.hasLightFill(mix?.composer.palette.accentHex ?? accentHex) ? TavoPalette.champagneInk : .white
    }
    var readingDesign: Font.Design { mix?.type.design ?? .default }
}

struct ThemeMixer: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let sessionID: UUID?
    @State private var mix = ChatMix(.mist)
    @State private var name = ""
    @State private var loaded = false

    var body: some View {
        VStack(spacing: 0) {
            sample(mix.theme)
            Form {
                Section("整套切换") {
                    HStack {
                        ForEach([ChatLook.mist, .ink], id: \.self) { look in
                            Button {
                                mix = ChatMix(look)
                            } label: {
                                Text(look.title).font(.subheadline.weight(.medium))
                                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                                    .foregroundColor(Color(hex: look.palette.accentHex))
                                    .background(Color(hex: look.palette.assistantBubbleHex), in: RoundedRectangle(cornerRadius: 12))
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(mix == ChatMix(look) ? Color(hex: look.palette.accentHex) : .clear))
                            }.buttonStyle(.plain)
                        }
                    }
                }
                Section("自由搭配") {
                    part("背景", $mix.background)
                    part("消息气泡", $mix.bubbles)
                    part("正文排版", $mix.type)
                    part("输入栏", $mix.composer)
                    part("头像", $mix.avatar)
                }
                Section {
                    TextField("主题名称（可选）", text: $name)
                    Button(sessionID == nil ? "保存并设为全局默认" : "保存并应用到本会话") {
                        var theme = mix.theme
                        let custom = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        let base = custom.isEmpty ? (mix == ChatMix(mix.bubbles) ? mix.bubbles.rawValue : "自选 · " + mix.bubbles.rawValue) : custom
                        theme.name = base
                        var count = 1
                        while store.workspace.themes.contains(where: { $0.name == theme.name }) {
                            count += 1
                            theme.name = "\(base) \(count)"
                        }
                        store.upsertTheme(theme)
                        if let sessionID {
                            if let index = store.workspace.sessions.firstIndex(where: { $0.id == sessionID }) {
                                store.workspace.sessions[index].themeId = theme.id
                            }
                        } else { store.workspace.activeThemeId = theme.id }
                        store.scheduleSave()
                        dismiss()
                    }
                } footer: { Text("每次保存都会新增一套主题，原主题保留。") }
            }
        }
        .navigationTitle("主题搭配").navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            let current = store.workspace.sessions.first { $0.id == sessionID }
            if let saved = store.resolvedTheme(for: current).mix, saved.bubbles != .blue { mix = saved }
        }
    }

    private func part(_ title: String, _ selection: Binding<ChatLook>) -> some View {
        Picker(title, selection: selection) {
            ForEach([ChatLook.mist, .ink], id: \.self) { Text($0.rawValue).tag($0) }
        }
    }

    private func sample(_ theme: ChatTheme) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("雨停了吗？").padding(10)
                .foregroundColor(Color(hex: theme.userTextHex))
                .background(Color(hex: theme.userBubbleHex), in: RoundedRectangle(cornerRadius: theme.bubbleCornerRadius))
                .frame(maxWidth: .infinity, alignment: .trailing)
            HStack(alignment: .top) {
                if theme.avatarShape != .hidden {
                    Image(systemName: "moon.stars.fill").frame(width: 34, height: 34)
                        .background(Color(hex: theme.accentHex).opacity(0.18), in: RoundedRectangle(cornerRadius: theme.avatarShape == .circle ? 17 : 8))
                }
                Text(mix.bubbles == .blue ? "停了。一起走吗？" : "「停了。」\n她收起伞，回头等我。").lineSpacing(theme.lineSpacing)
                    .padding(12)
                    .frame(maxWidth: mix.bubbles == .blue ? nil : .infinity, alignment: .leading)
                    .background(Color(hex: theme.assistantBubbleHex).opacity(theme.bubbleOpacity), in: RoundedRectangle(cornerRadius: theme.bubbleCornerRadius))
                    .overlay(alignment: .leading) {
                        if mix.bubbles == .ink { Rectangle().fill(Color(hex: theme.accentHex).opacity(0.65)).frame(width: 2) }
                    }
            }
            HStack {
                Image(systemName: "plus")
                Text("随便聊聊…").font(.footnote)
                Spacer()
                Image(systemName: "arrow.up.circle.fill").font(.title2)
            }.foregroundStyle(theme.inputAccent).padding(10)
                .background(theme.inputColor, in: RoundedRectangle(cornerRadius: theme.inputRadius))
        }.font(.system(size: theme.fontSize, design: theme.readingDesign))
         .foregroundColor(Color(hex: theme.assistantTextHex)).padding(14)
         .background(LinearGradient(colors: [Color(hex: theme.backgroundHex), Color(hex: theme.backgroundSecondaryHex)], startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}

enum ChatStart: Equatable {
    case standard, instant, saved(UUID)

    func selectedID(defaultID: UUID?, themes: [ChatTheme]) -> UUID? {
        if self == .instant { return nil }
        let candidate: UUID?
        if case .saved(let id) = self { candidate = id } else { candidate = defaultID }
        return themes.first { $0.id == candidate && $0.mix?.bubbles != .blue }?.id
    }
}

struct ChatLaunch: Identifiable {
    let id = UUID()
    let create: (ChatStart) -> Void
}

private struct LaunchPresenter: ViewModifier {
    @Binding var request: ChatLaunch?
    @State private var confirmed: (() -> Void)?

    func body(content: Content) -> some View {
        content.sheet(item: $request, onDismiss: {
            let action = confirmed
            confirmed = nil
            action?()
        }) { launch in
            ChatLaunchSheet { choice in
                guard confirmed == nil else { return }
                confirmed = { launch.create(choice) }
                request = nil
            }
        }
    }
}

extension View {
    func chatLaunchSheet(_ request: Binding<ChatLaunch?>) -> some View {
        modifier(LaunchPresenter(request: request))
    }
}

private struct ChatLaunchSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let confirm: (ChatStart) -> Void
    @State private var start: ChatStart = .standard

    var body: some View {
        NavigationStack {
            List {
                Section {
                    option("沿用默认主题", .standard)
                    option("④ 即时聊天", .instant)
                } footer: {
                    Text("④ 仅在新建时可选，开启后整套锁定。角色只发对白，每段一条。普通对话之后仍可更换其他主题。")
                }
                Section("其他主题") {
                    ForEach(store.regularThemes) { theme in
                        option(theme.name, .saved(theme.id))
                    }
                }
            }
            .navigationTitle("新对话主题").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("开始") { confirm(start) }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func option(_ name: String, _ choice: ChatStart) -> some View {
        Button { start = choice } label: {
            HStack {
                Text(name).foregroundColor(.primary)
                Spacer()
                if start == choice { Image(systemName: "checkmark.circle.fill") }
            }.contentShape(Rectangle())
        }
    }
}
