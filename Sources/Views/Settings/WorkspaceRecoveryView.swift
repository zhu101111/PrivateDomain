import SwiftUI

struct WorkspaceRecoveryView: View {
    @EnvironmentObject private var store: TavernStore
    let detail: String

    var body: some View {
        ZStack {
            TavoPalette.ambientCanvasGradient.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Image(systemName: "externaldrive.badge.exclamationmark")
                        .font(.system(size: 38)).foregroundColor(TavoPalette.lamplight)
                    Text("暂时无法打开工作区").font(.title2.bold())
                    Text("已暂停自动保存，原文件没有被覆盖。请先解锁设备，确认存储空间足够，再尝试重新读取。")
                    Text(detail).font(.footnote).foregroundColor(TavoPalette.textSecondary)
                    Button { store.retryLoading() } label: {
                        Label("重新读取", systemImage: "arrow.clockwise")
                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent).foregroundColor(TavoPalette.champagneInk)
                    RestoreBackupButton()
                    Divider()
                    Text("原文件在「文件 → 我的 iPhone → 私人邻域 → Data → workspace.json」。可先拷贝留存，或放回有效的工作区文件再重新读取。")
                        .font(.footnote).foregroundColor(TavoPalette.textSecondary)
                }
                .frame(maxWidth: 440, alignment: .leading)
                .padding(26).padding(.top, 64)
            }
        }
        .preferredColorScheme(.dark).tint(TavoPalette.champagne)
    }
}

struct RestoreBackupButton: View {
    @EnvironmentObject private var store: TavernStore
    @State private var selecting = false
    @State private var checking = false
    @State private var candidate: TavernBackupBundle?
    @State private var errorText: String?

    var body: some View {
        Button { selecting = true } label: {
            if checking || store.isRestoring {
                ProgressView(checking ? "正在检查备份…" : "正在恢复…")
            } else {
                Label("从备份文件恢复数据", systemImage: "arrow.counterclockwise.circle")
            }
        }
        .disabled(checking || store.isRestoring)
        .sheet(isPresented: $selecting) {
            TavernFilePicker(allowsMultipleSelection: false) { urls in
                selecting = false
                guard let url = urls.first else { return }
                checking = true
                Task {
                    defer { checking = false }
                    do {
                        candidate = try await Task.detached(priority: .userInitiated) {
                            try StorageService.readBackup(at: url)
                        }.value
                    } catch { errorText = error.localizedDescription }
                }
            }
        }
        .alert("用这份备份恢复工作区？", isPresented: Binding(
            get: { candidate != nil }, set: { if !$0 { candidate = nil } }
        ), presenting: candidate) { backup in
            Button("取消", role: .cancel) {}
            Button("确认恢复", role: .destructive) {
                Task {
                    do { try await store.restoreConfirmedBackup(backup) }
                    catch { errorText = error.localizedDescription }
                }
            }
        } message: { backup in
            let summary = "\(backup.workspace.characters.count) 个角色、\(backup.workspace.sessions.count) 个会话、\(backup.mediaCount) 个媒体文件。"
            let keys = backup.includesAPIKeys ? "含接口密钥。" : "未包含接口密钥，恢复后需要重新配置。"
            let impact = store.isLoaded ? "将替换当前工作区并清空聊天草稿。本机独有的美照会保留，已不存在的角色将解除绑定。" : "恢复前会在 Data 目录保留无法读取的原文件。"
            Text(summary + keys + "\n\n" + impact)
        }
        .alert("未能恢复", isPresented: Binding(
            get: { errorText != nil }, set: { if !$0 { errorText = nil } }
        )) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(errorText ?? "")
        }
    }
}
