import SwiftUI

struct BackupStorageView: View {
    @EnvironmentObject private var store: TavernStore
    @State private var includeAPIKeysInBackup: Bool = true
    @State private var showingRestorePicker: Bool = false
    @State private var exportURL: IdentifiableExportURL?

    var body: some View {
        Form {
            Section {
                HStack {
                    Label("专属文件夹位置", systemImage: "folder.fill")
                        .foregroundColor(TavoPalette.champagne)
                    Spacer()
                    Text("我的 iPhone › 私人邻域")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Button {
                    _ = store.scanDedicatedFolders()
                } label: {
                    Label("扫描专属文件夹导入新文件", systemImage: "arrow.triangle.2.circlepath")
                }
                Button {
                    _ = store.scanDedicatedFolders(forceRescan: true)
                } label: {
                    Label("强制重新扫描并更新已有角色卡（补齐正则/世界书）", systemImage: "arrow.clockwise.circle")
                }
            } header: {
                Text("iPhone「文件」App 专属文件夹")
            } footer: {
                Text("打开系统「文件」App → 浏览 → 我的 iPhone → 私人邻域，即可看到角色卡、世界书、预设、正则、聊天记录、主题、备份与媒体资源文件夹。")
            }

            Section("完整数据备份（含角色、聊天、世界书、预设、正则、主题与图片）") {
                Toggle("备份中包含 API 密钥", isOn: $includeAPIKeysInBackup)
                if !store.workspace.mediaServices.endpoints.isEmpty {
                    Text(includeAPIKeysInBackup
                         ? "备份会包含语音和生图接口的地址、密钥、请求模板与角色音色，请妥善保管。"
                         : "已排除语音和生图配置及角色音色，避免自定义参数中含有密钥。已保存的剧情素材仍会备份。")
                        .font(.caption).foregroundColor(.secondary)
                }

                Button {
                    do {
                        let data = try store.storage.exportBackupData(
                            workspace: store.workspace,
                            includeAPIKeys: includeAPIKeysInBackup
                        )
                        let formatter = DateFormatter()
                        formatter.dateFormat = "yyyyMMdd_HHmm"
                        let fileName = "PrivateDomain_Backup_\(formatter.string(from: Date())).json"
                        let savedURL = try store.storage.saveBackupToDedicatedFolder(data: data, fileName: fileName)
                        store.showToast("备份已保存到「私人邻域/备份/」")
                        exportURL = IdentifiableExportURL(url: savedURL)
                    } catch {
                        store.showToast("生成备份失败：\(error.localizedDescription)", isError: true)
                    }
                } label: {
                    Label("创建完整备份（自动存入「备份/」并分享）", systemImage: "square.and.arrow.up.on.square")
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
                    Text("图片与资源（\(store.storageStats.mediaFileCount) 个文件）")
                    Spacer()
                    Text(store.storageStats.formattedMedia)
                        .foregroundColor(.secondary)
                }
                HStack {
                    Text("专属投递目录文件数")
                    Spacer()
                    Text("\(store.storageStats.dropFolderFileCount) 个")
                        .foregroundColor(.secondary)
                }
                Button {
                    store.cleanupUnusedMedia()
                } label: {
                    Label("安全清理未引用的孤立图片缓存", systemImage: "sparkles")
                }
            }
        }
        .navigationTitle("备份与专属文件夹")
        .onAppear {
            store.refreshStorageStats()
        }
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
