import SwiftUI

struct BackupStorageView: View {
    @EnvironmentObject private var store: TavernStore
    @State private var includeAPIKeysInBackup: Bool = false
    @State private var includeGalleryInBackup = false
    @State private var exporting = false
    @State private var exportFailure: String?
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
                Text(includeAPIKeysInBackup
                     ? "备份含明文密钥，请勿发送给他人。"
                     : "不包含密钥、自定义请求头及地址参数。恢复后请检查自定义接口路径。")
                    .font(.caption).foregroundColor(.secondary)
                Toggle("备份中包含美图库", isOn: $includeGalleryInBackup)
                let photos = store.workspace.gallery.items
                let bytes = photos.reduce(Int64(0)) { $0 + ($1.fileSizeBytes ?? 0) }
                let large = photos.filter { ($0.fileSizeBytes ?? 0) > 8 * 1024 * 1024 }.count
                Text("美图库共 \(photos.count) 张 · \(String(format: "%.1f", Double(bytes) / 1048576)) MB，超过 8 MB 的原图 \(large) 张。")
                    .font(.caption.monospacedDigit()).foregroundColor(TavoPalette.champagne)
                Text(includeGalleryInBackup
                     ? "将写入美图库和原图，超过 8 MB 也会打包。请预留约 1.4 倍空间。"
                     : "不含美图库记录和独立原图。版本卡原图始终随卡备份。头像、旧卡包、背景或消息使用的图片仍随相应内容备份。")
                    .font(.caption).foregroundColor(.secondary)
                Text("可从「文件 App › 我的 iPhone › 私人邻域 › 媒体资源」拷出原图。备份不含聊天草稿，除图库和版本卡外，其他媒体仍限每个 8 MB。")
                    .font(.caption).foregroundColor(.secondary)
                if !store.workspace.mediaServices.endpoints.isEmpty {
                    Text(includeAPIKeysInBackup
                         ? "备份会包含语音和生图接口的地址、密钥、请求模板与角色音色，请妥善保管。"
                         : "已排除语音和生图配置及角色音色，避免自定义参数中含有密钥。已插入消息的剧情图仍会备份。")
                        .font(.caption).foregroundColor(.secondary)
                }

                Button {
                    exporting = true
                    Task {
                        defer { exporting = false }
                        do {
                            let url = try await Task.detached(priority: .userInitiated) {
                                [service = store.storage, snapshot = store.workspace, keys = includeAPIKeysInBackup,
                                 gallery = includeGalleryInBackup] in
                                try service.exportBackupFile(workspace: snapshot, includeAPIKeys: keys, includeGalleryInBackup: gallery)
                            }.value
                            exportURL = IdentifiableExportURL(url: url)
                        } catch { exportFailure = error.localizedDescription }
                    }
                } label: {
                    if exporting { ProgressView("正在打包…") }
                    else { Label("创建备份并分享", systemImage: "square.and.arrow.up.on.square") }
                }

                RestoreBackupButton()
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
        .disabled(exporting || store.isRestoring)
        .navigationBarBackButtonHidden(store.isRestoring)
        .onAppear {
            store.refreshStorageStats()
        }
        .alert("未能创建备份", isPresented: Binding(get: { exportFailure != nil }, set: { if !$0 { exportFailure = nil } })) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(exportFailure ?? "")
        }
        .sheet(item: $exportURL) { item in
            ShareFileSheet(url: item.url)
        }
    }
}
