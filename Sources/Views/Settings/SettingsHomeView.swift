import SwiftUI

struct SettingsHomeView: View {
    @EnvironmentObject private var store: TavernStore

    private var appVersionText: String {
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "v\(ver) (Build \(build))"
    }

    var body: some View {
        NavigationStack {
            List {
                Section("模型与接口") {
                    NavigationLink {
                        APIConnectionListView()
                    } label: {
                        HStack(spacing: 12) {
                            GradientIconBadge(
                                systemName: "key.fill",
                                colors: [Color(hex: "#6C5CE7"), Color(hex: "#A29BFE")],
                                size: 36
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text("API 连接与模型")
                                    .font(.body.weight(.semibold))
                                if let active = store.resolvedConnection() {
                                    Text("\(active.name) · \(active.modelName)")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                } else {
                                    Text("点击添加 OpenAI / Claude / Gemini 接口")
                                        .font(.caption)
                                        .foregroundColor(.orange)
                                }
                            }
                        }
                        .padding(.vertical, 3)
                    }
                }

                Section("对话显示偏好") {
                    Toggle("自动折叠 <think> 思考过程", isOn: $store.workspace.autoCollapseThinking)
                        .onChange(of: store.workspace.autoCollapseThinking) { _ in store.scheduleSave() }
                    Toggle("聊天顶部显示模型与 Token 估算", isOn: $store.workspace.showTokenCounter)
                        .onChange(of: store.workspace.showTokenCounter) { _ in store.scheduleSave() }
                }

                Section("数据安全与备份") {
                    NavigationLink {
                        BackupStorageView()
                    } label: {
                        HStack(spacing: 12) {
                            GradientIconBadge(
                                systemName: "externaldrive.fill.badge.checkmark",
                                colors: [Color(hex: "#10B981"), Color(hex: "#34D399")],
                                size: 36
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text("备份、恢复与存储空间")
                                    .font(.body.weight(.semibold))
                                Text("当前本地占用 \(store.storageStats.formattedTotal) · 纯本地离线存储")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.vertical, 3)
                    }
                }

                Section("兼容导入格式一览（对齐 Tavo / SillyTavern）") {
                    formatRow(badge: "PNG", title: "角色卡图片", detail: "自动解析 ccv3 / chara 文本块，支持从相册原图或文件导入及回写导出")
                    formatRow(badge: "CHARX", title: "CCv3 角色资源包", detail: "原生解压 card.json、内嵌世界书与头像/背景等资源")
                    formatRow(badge: "JSON", title: "角色卡 / 世界书 / 预设 / 正则", detail: "兼容 CCv1/v2/v3、World Info、Prompt 预设与 Regex 脚本自动识别")
                    formatRow(badge: "JSONL", title: "酒馆聊天记录", detail: "双向导入导出 SillyTavern 聊天记录及多候选 Swipes")
                    formatRow(badge: "THM", title: "主题样式包", detail: "支持聊天主题配色、字号、气泡样式与 CSS 导入导出")
                    formatRow(badge: "URL", title: "在线链接导入", detail: "支持 Chub.ai 角色页链接及任意 PNG / JSON / CHARX 直链")
                }

                Section("关于私人邻域") {
                    HStack {
                        Text("版本")
                        Spacer()
                        Text(appVersionText)
                            .foregroundColor(.secondary)
                    }
                    HStack {
                        Text("角色 / 会话 / 世界书")
                        Spacer()
                        Text("\(store.workspace.characters.count) / \(store.workspace.sessions.count) / \(store.workspace.lorebooks.count)")
                            .foregroundColor(.secondary)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("设置")
        }
    }

    private func formatRow(badge: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(badge)
                .font(.caption2.bold().monospaced())
                .foregroundColor(.white)
                .frame(width: 48)
                .padding(.vertical, 4)
                .background(Color.accentColor)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
