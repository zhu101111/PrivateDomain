import SwiftUI

struct BackupStorageView: View {
    @EnvironmentObject private var store: TavernStore
    @State private var includeAPIKeysInBackup: Bool = true
    @State private var showingRestorePicker: Bool = false
    @State private var exportURL: IdentifiableExportURL?

    var body: some View {
        Form {
            Section("完整数据备份（含角色、聊天、世界书、预设、正则、主题与图片）") {
                Toggle("备份中包含 API 密钥", isOn: $includeAPIKeysInBackup)

                Button {
                    do {
                        let data = try store.storage.exportBackupData(
                            workspace: store.workspace,
                            includeAPIKeys: includeAPIKeysInBackup
                        )
                        let formatter = DateFormatter()
                        formatter.dateFormat = "yyyyMMdd_HHmm"
                        let fileName = "PrivateDomain_Backup_\(formatter.string(from: Date())).json"
                        let url = try store.storage.writeTemporaryExportFile(data: data, fileName: fileName)
                        exportURL = IdentifiableExportURL(url: url)
                    } catch {
                        store.showToast("生成备份失败：\(error.localizedDescription)", isError: true)
                    }
                } label: {
                    Label("创建并导出完整备份文件", systemImage: "square.and.arrow.up.on.square")
                }

                Button {
                    showingRestorePicker = true
                } label: {
                    Label("从备份文件恢复数据", systemImage: "arrow.counterclockwise.circle")
                }
            }

            Section("本地存储空间") {
                HStack {
                    Text("总占用空间")
                    Spacer()
                    Text(store.storageStats.formattedTotal)
                        .foregroundColor(.secondary)
                }
                HStack {
                    Text("图片与资源缓存（\(store.storageStats.mediaFileCount) 个文件）")
                    Spacer()
                    Text(store.storageStats.formattedMedia)
                        .foregroundColor(.secondary)
                }
                Button {
                    store.cleanupUnusedMedia()
                } label: {
                    Label("安全清理未引用的孤立图片缓存", systemImage: "sparkles")
                }
            }

            Section {
                Text("所有角色卡、世界书、对话记录和 API Key 均仅保存在本机沙盒内，不上传至任何第三方服务器。")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("备份与存储")
        .sheet(isPresented: $showingRestorePicker) {
            TavernFilePicker(allowsMultipleSelection: false) { urls in
                if let u = urls.first {
                    Task {
                        await store.handleIncomingFileURL(u)
                    }
                }
            }
        }
        .sheet(item: $exportURL) { item in
            ShareFileSheet(url: item.url)
        }
    }
}
