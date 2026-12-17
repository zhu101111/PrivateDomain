import PhotosUI
import SwiftUI
import UIKit

struct ThemeListView: View {
    @EnvironmentObject private var store: TavernStore
    @AppStorage("softenBrightChatSurfaces") private var softenBrightChatSurfaces = true
    @State private var showingImporter: Bool = false
    @State private var editingTheme: ChatTheme?
    @State private var exportURL: IdentifiableExportURL?

    var body: some View {
        List {
            Section {
                NavigationLink("主题搭配") { ThemeMixer(sessionID: nil) }
                Toggle("深色背景下柔化亮色气泡", isOn: $softenBrightChatSurfaces)
            } footer: {
                Text("降低浅色消息和输入框的亮度，保留主题原色供编辑和导出。")
            }
            ForEach(store.regularThemes) { theme in
                let isActive = store.workspace.activeThemeId == theme.id
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(LinearGradient(
                            colors: [Color(hex: theme.backgroundHex), Color(hex: theme.userBubbleHex)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ))
                        .frame(width: 44, height: 44)
                        .overlay(
                            Circle()
                                .fill(Color(hex: theme.accentHex))
                                .frame(width: 12, height: 12)
                        )

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(theme.name)
                                .font(.headline)
                            if theme.isBuiltIn {
                                Text("内置")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            if isActive {
                                Text("使用中")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.accentColor.opacity(0.18))
                                    .foregroundColor(.accentColor)
                                    .clipShape(Capsule())
                            }
                        }
                        Text("字号 \(String(format: "%.1f", theme.fontSize)) · 圆角 \(Int(theme.bubbleCornerRadius)) · 头像 \(theme.avatarShape.displayTitle)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Spacer()

                    Menu {
                        Button {
                            store.workspace.activeThemeId = theme.id
                            store.scheduleSave()
                            store.showToast("已切换主题「\(theme.name)」")
                        } label: {
                            Label("设为全局主题", systemImage: "checkmark.circle")
                        }

                        if theme.mix?.bubbles == .blue {
                            Label("即时聊天 · 整套锁定", systemImage: "lock.fill")
                        } else if theme.isBuiltIn {
                            Button {
                                let copy = store.duplicateTheme(theme)
                                editingTheme = copy
                            } label: {
                                Label("复制并自定义编辑", systemImage: "doc.on.doc")
                            }
                        } else {
                            Button {
                                editingTheme = theme
                            } label: {
                                Label("编辑主题", systemImage: "pencil")
                            }
                        }

                        Button {
                            do {
                                let data = try TavernFormatParser.exportThemeTHM(theme)
                                let url = try store.storage.writeTemporaryExportFile(data: data, fileName: "\(theme.name).thm")
                                exportURL = IdentifiableExportURL(url: url)
                            } catch {
                                store.showToast("导出失败：\(error.localizedDescription)", isError: true)
                            }
                        } label: {
                            Label("导出为 .thm 文件", systemImage: "square.and.arrow.up")
                        }

                        if !theme.isBuiltIn && store.workspace.themes.count > 1 {
                            Divider()
                            Button(role: .destructive) {
                                store.deleteTheme(id: theme.id)
                            } label: {
                                Label("删除主题", systemImage: "trash")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.title3)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .navigationTitle("聊天主题")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        editingTheme = ChatTheme(name: "自定义主题 \(store.workspace.themes.count + 1)", isBuiltIn: false)
                    } label: {
                        Label("新建主题", systemImage: "plus")
                    }
                    Button {
                        showingImporter = true
                    } label: {
                        Label("导入主题 (.thm / .json)", systemImage: "square.and.arrow.down")
                    }
                } label: {
                    Image(systemName: "plus.circle.fill")
                }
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
        .sheet(item: $editingTheme) { theme in
            ThemeEditorSheet(theme: theme)
        }
        .sheet(item: $exportURL) { item in
            ShareFileSheet(url: item.url)
        }
    }
}

private struct ThemeEditorSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss

    @State var theme: ChatTheme
    @State private var bgPickerItem: PhotosPickerItem?
    @State private var bgImageData: Data?

    var body: some View {
        NavigationStack {
            Form {
                Section("实时气泡预览") {
                    ZStack {
                        LinearGradient(
                            colors: [Color(hex: theme.backgroundHex), Color(hex: theme.backgroundSecondaryHex)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        VStack(spacing: 10) {
                            HStack {
                                Text("「外头起雾了，进屋喝杯热茶吧。」")
                                    .font(.system(size: theme.fontSize))
                                    .foregroundColor(Color(hex: theme.assistantTextHex))
                                    .padding(10)
                                    .background(Color(hex: theme.assistantBubbleHex).opacity(theme.bubbleOpacity))
                                    .clipShape(RoundedRectangle(cornerRadius: theme.bubbleCornerRadius, style: .continuous))
                                Spacer()
                            }
                            HStack {
                                Spacer()
                                Text("好，正好有些故事想告诉你。")
                                    .font(.system(size: theme.fontSize))
                                    .foregroundColor(Color(hex: theme.userTextHex))
                                    .padding(10)
                                    .background(Color(hex: theme.userBubbleHex).opacity(theme.bubbleOpacity))
                                    .clipShape(RoundedRectangle(cornerRadius: theme.bubbleCornerRadius, style: .continuous))
                            }
                        }
                        .padding(12)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                }

                Section("基本信息与背景图") {
                    TextField("主题名称", text: $theme.name)
                    PhotosPicker(selection: $bgPickerItem, matching: .images) {
                        Label(
                            (bgImageData != nil || theme.backgroundImageFileName != nil) ? "更换聊天背景图片" : "选择自定义背景图片",
                            systemImage: "photo"
                        )
                    }
                    if theme.backgroundImageFileName != nil || bgImageData != nil {
                        Button(role: .destructive) {
                            theme.backgroundImageFileName = nil
                            bgImageData = nil
                        } label: {
                            Text("移除背景图片")
                        }
                        VStack(alignment: .leading) {
                            Text("背景暗化遮罩：\(Int(theme.backgroundDimOpacity * 100))%")
                                .font(.caption)
                            Slider(value: $theme.backgroundDimOpacity, in: 0...0.85)
                        }
                    }
                }

                Section("色彩十六进制 (Hex)") {
                    TextField("主背景色", text: $theme.backgroundHex)
                    TextField("渐变副背景色", text: $theme.backgroundSecondaryHex)
                    TextField("用户气泡色", text: $theme.userBubbleHex)
                    TextField("用户文字色", text: $theme.userTextHex)
                    TextField("角色气泡色", text: $theme.assistantBubbleHex)
                    TextField("角色文字色", text: $theme.assistantTextHex)
                    TextField("强调色", text: $theme.accentHex)
                }

                Section("排版与气泡形态") {
                    Picker("头像样式", selection: $theme.avatarShape) {
                        ForEach(AvatarShapeStyle.allCases, id: \.self) { shape in
                            Text(shape.displayTitle).tag(shape)
                        }
                    }
                    VStack(alignment: .leading) {
                        Text("字号：\(String(format: "%.1f", theme.fontSize)) pt").font(.caption)
                        Slider(value: $theme.fontSize, in: 12...22, step: 0.5)
                    }
                    VStack(alignment: .leading) {
                        Text("气泡圆角：\(Int(theme.bubbleCornerRadius))").font(.caption)
                        Slider(value: $theme.bubbleCornerRadius, in: 6...28, step: 1)
                    }
                    VStack(alignment: .leading) {
                        Text("气泡不透明度：\(Int(theme.bubbleOpacity * 100))%").font(.caption)
                        Slider(value: $theme.bubbleOpacity, in: 0.45...1.0, step: 0.02)
                    }
                }

                Section("自定义 CSS（随 .thm 主题保存导出）") {
                    TextEditor(text: $theme.customCSS)
                        .font(.caption.monospaced())
                        .frame(minHeight: 80)
                }
            }
            .navigationTitle("自定义主题")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        var copy = theme
                        copy.isBuiltIn = false
                        store.upsertTheme(copy, backgroundData: bgImageData)
                        dismiss()
                    }
                }
            }
            .onChange(of: bgPickerItem) { item in
                guard let item = item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        bgImageData = data
                    }
                }
            }
        }
    }
}
