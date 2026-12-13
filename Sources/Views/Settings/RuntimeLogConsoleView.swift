import SwiftUI
import UIKit

struct RuntimeLogConsoleView: View {
    @ObservedObject private var logStore = AppLogStore.shared
    @EnvironmentObject private var store: TavernStore

    @State private var selectedCategory: AppLogCategory? = nil
    @State private var onlyWarningsAndErrors: Bool = false
    @State private var searchText: String = ""

    private var filteredEntries: [AppLogEntry] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return logStore.entries.reversed().filter { entry in
            if let cat = selectedCategory, entry.category != cat {
                return false
            }
            if onlyWarningsAndErrors && entry.level == .info {
                return false
            }
            if !q.isEmpty {
                return entry.title.localizedCaseInsensitiveContains(q)
                    || entry.detail.localizedCaseInsensitiveContains(q)
                    || entry.category.rawValue.localizedCaseInsensitiveContains(q)
            }
            return true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Category filter strip
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    categoryChip(title: "全部 (\(logStore.entries.count))", active: selectedCategory == nil) {
                        selectedCategory = nil
                    }
                    ForEach(AppLogCategory.allCases, id: \.self) { cat in
                        let cnt = logStore.entries.filter { $0.category == cat }.count
                        categoryChip(title: "\(cat.rawValue) (\(cnt))", active: selectedCategory == cat) {
                            selectedCategory = (selectedCategory == cat) ? nil : cat
                        }
                    }
                    categoryChip(title: "仅警告/错误", active: onlyWarningsAndErrors) {
                        onlyWarningsAndErrors.toggle()
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
            .background(TavoPalette.cardDark.opacity(0.6))

            if filteredEntries.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 36))
                        .foregroundColor(TavoPalette.textTertiary)
                    Text("暂无匹配的运行日志")
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(TavoPalette.textSecondary)
                    Text("发起对话、触发导演判定或渲染状态栏后，请求参数、finish_reason 截断原因、MVU 变量更新与前端脚本报错会自动记录于此。")
                        .font(.caption)
                        .foregroundColor(TavoPalette.textTertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    Spacer()
                }
            } else {
                List(filteredEntries) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(timeText(entry.timestamp))
                                .font(.caption2.monospacedDigit())
                                .foregroundColor(TavoPalette.textTertiary)
                            Text(entry.category.rawValue)
                                .font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(TavoPalette.champagne.opacity(0.15))
                                .foregroundColor(TavoPalette.champagne)
                                .clipShape(Capsule())
                            if entry.level != .info {
                                Text(entry.level == .error ? "错误" : "警告")
                                    .font(.system(size: 10, weight: .bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background((entry.level == .error ? Color.red : Color.orange).opacity(0.18))
                                    .foregroundColor(entry.level == .error ? .red : .orange)
                                    .clipShape(Capsule())
                            }
                            Spacer()
                        }

                        Text(entry.title)
                            .font(.caption.weight(.semibold))
                            .foregroundColor(TavoPalette.textPrimary)

                        if !entry.detail.isEmpty {
                            Text(entry.detail)
                                .font(.caption2.monospaced())
                                .foregroundColor(TavoPalette.textSecondary)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(.vertical, 3)
                }
                .listStyle(.plain)
            }
        }
        .searchable(text: $searchText, prompt: "搜索模型、finish_reason、MVU 或报错")
        .navigationTitle("运行日志")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                HStack(spacing: 12) {
                    Button {
                        let exported = logStore.exportPlainText(category: selectedCategory)
                        UIPasteboard.general.string = exported.isEmpty ? "（无日志）" : exported
                        store.showToast("已复制 \(filteredEntries.count) 条运行日志到剪贴板")
                        Haptics.light()
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    Button(role: .destructive) {
                        logStore.clear()
                        WebViewScriptDiagStore.shared.clear()
                        store.showToast("已清空运行日志")
                    } label: {
                        Image(systemName: "trash")
                    }
                }
            }
        }
    }

    private func categoryChip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            action()
            Haptics.selection()
        } label: {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundColor(active ? TavoPalette.champagneInk : TavoPalette.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(active ? TavoPalette.champagne : Color.white.opacity(0.08))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func timeText(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: date)
    }
}
