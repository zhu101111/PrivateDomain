import SwiftUI

struct WorkshopHomeView: View {
    @EnvironmentObject private var store: TavernStore
    @State private var showingUniversalImporter: Bool = false

    var body: some View {
        NavigationStack {
            List {
                Section("一键万能导入") {
                    Button {
                        showingUniversalImporter = true
                    } label: {
                        HStack(spacing: 12) {
                            GradientIconBadge(
                                systemName: "tray.and.arrow.down.fill",
                                colors: [Color(hex: "#6C5CE7"), Color(hex: "#E8B968")],
                                size: 40
                            )
                            VStack(alignment: .leading, spacing: 3) {
                                Text("自动识别导入酒馆文件")
                                    .font(.headline)
                                    .foregroundColor(.primary)
                                Text("支持 PNG / JSON / CHARX 角色卡、世界书、预设、正则、.jsonl 聊天记录、.thm 主题与备份")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("酒馆核心模块") {
                    NavigationLink {
                        LorebookListView()
                    } label: {
                        workshopRow(
                            icon: "book.closed.fill",
                            colors: [Color(hex: "#6366F1"), Color(hex: "#818CF8")],
                            title: "世界书 (Lorebook)",
                            subtitle: "关键词与递归触发的动态世界设定",
                            countText: "\(store.workspace.lorebooks.count) 本"
                        )
                    }

                    NavigationLink {
                        PresetListView()
                    } label: {
                        workshopRow(
                            icon: "sliders",
                            colors: [Color(hex: "#EC4899"), Color(hex: "#F472B6")],
                            title: "预设 (Preset)",
                            subtitle: "采样参数与提示词块拼接顺序",
                            countText: "\(store.workspace.presets.count) 套"
                        )
                    }

                    NavigationLink {
                        RegexListView()
                    } label: {
                        workshopRow(
                            icon: "chevron.left.forwardslash.chevron.right",
                            colors: [Color(hex: "#10B981"), Color(hex: "#34D399")],
                            title: "正则脚本 (Regex)",
                            subtitle: "实时清洗格式、状态栏与输出替换",
                            countText: "\(store.workspace.regexScripts.count) 条"
                        )
                    }

                    NavigationLink {
                        PersonaListView()
                    } label: {
                        workshopRow(
                            icon: "person.text.rectangle.fill",
                            colors: [Color(hex: "#F59E0B"), Color(hex: "#FBBF24")],
                            title: "用户身份 (Persona)",
                            subtitle: "管理你在不同世界观里的名字与人设",
                            countText: "\(store.workspace.personas.count) 套"
                        )
                    }

                    NavigationLink {
                        ThemeListView()
                    } label: {
                        workshopRow(
                            icon: "paintpalette.fill",
                            colors: [Color(hex: "#8B5CF6"), Color(hex: "#C084FC")],
                            title: "聊天主题 (.thm)",
                            subtitle: "自定义背景图、气泡配色、字号与导入导出",
                            countText: "\(store.workspace.themes.count) 套"
                        )
                    }

                    NavigationLink {
                        QuickPhrasesEditorView()
                    } label: {
                        workshopRow(
                            icon: "bolt.fill",
                            colors: [Color(hex: "#0EA5E9"), Color(hex: "#38BDF8")],
                            title: "快捷输入短语",
                            subtitle: "聊天输入栏一键插入常用动作或指令",
                            countText: "\(store.workspace.quickPhrases.count) 条"
                        )
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("酒馆工坊")
            .sheet(isPresented: $showingUniversalImporter) {
                TavernFilePicker(allowsMultipleSelection: true) { urls in
                    Task {
                        for u in urls {
                            await store.handleIncomingFileURL(u)
                        }
                    }
                }
            }
        }
    }

    private func workshopRow(icon: String, colors: [Color], title: String, subtitle: String, countText: String) -> some View {
        HStack(spacing: 12) {
            GradientIconBadge(systemName: icon, colors: colors, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.semibold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Text(countText)
                .font(.caption.weight(.medium))
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 3)
    }
}
