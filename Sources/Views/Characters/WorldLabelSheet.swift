import SwiftUI

struct WorldLabelSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let existingLabels: [String]
    let currentLabel: String?
    var matchingLorebooks: [Lorebook] = []
    var boundLorebookIds: Set<UUID> = []
    let onSave: (String?) -> Void
    var onAlsoBindLorebook: ((UUID) -> Void)? = nil

    @State private var draftName: String = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("新建世界观名称（仅展示，不发给模型）", text: $draftName)
                        Button("使用") {
                            let clean = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !clean.isEmpty else { return }
                            onSave(clean)
                            dismiss()
                        }
                        .disabled(draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                } footer: {
                    Text("世界观标签仅用于本地分类与分组，零 Token 占用，不会发给剧情或导演模型，也不写入导出的角色卡。")
                }

                if !existingLabels.isEmpty {
                    Section("已有世界观") {
                        ForEach(existingLabels, id: \.self) { label in
                            Button {
                                onSave(label)
                                dismiss()
                            } label: {
                                HStack {
                                    Label(label, systemImage: "globe.asia.australia")
                                        .foregroundColor(TavoPalette.textPrimary)
                                    Spacer()
                                    if currentLabel == label {
                                        Image(systemName: "checkmark")
                                            .foregroundColor(TavoPalette.champagne)
                                    }
                                }
                            }
                        }
                    }
                }

                if let onAlsoBindLorebook, !matchingLorebooks.isEmpty {
                    Section("同世界观世界书（仅引用 UUID，零空间占用）") {
                        ForEach(matchingLorebooks) { book in
                            let already = boundLorebookIds.contains(book.id)
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(book.name).font(.subheadline)
                                    Text("\(book.entries.count) 条条目")
                                        .font(.caption2).foregroundColor(TavoPalette.textSecondary)
                                }
                                Spacer()
                                if already {
                                    Text("已引用").font(.caption).foregroundColor(TavoPalette.champagne)
                                } else {
                                    Button("一并引用") {
                                        onAlsoBindLorebook(book.id)
                                        Haptics.selection()
                                    }
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(.bordered)
                                }
                            }
                        }
                    }
                }

                if currentLabel != nil {
                    Section {
                        Button("清除世界观标签", role: .destructive) {
                            onSave(nil)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(TavoPalette.champagne)
    }
}

struct MergeCharacterAsVersionSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let sourceCard: CharacterCard
    let onMerged: (UUID) -> Void

    @State private var query = ""
    @State private var versionLabel = ""

    private var candidates: [CharacterCard] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.workspace.characters.filter { card in
            guard card.id != sourceCard.id else { return false }
            guard !q.isEmpty else { return true }
            return card.displayName.localizedCaseInsensitiveContains(q)
                || card.name.localizedCaseInsensitiveContains(q)
                || (card.normalizedWorldLabel?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("版本名称（留空自动取原版本/名称）", text: $versionLabel)
                } header: {
                    Text("将「\(sourceCard.displayName)」归入目标角色")
                } footer: {
                    Text("合并后保留该卡的全部设定、头像、专属世界书、专属正则和历史会话（旧会话自动锁定到此版本），目标角色的当前全局生效版保持不变。")
                }

                Section("选择目标主卡") {
                    ForEach(candidates) { target in
                        Button {
                            let merged = store.mergeCharacter(sourceCard.id, into: target.id, label: versionLabel)
                            if merged != nil {
                                dismiss()
                                onMerged(target.id)
                            }
                        } label: {
                            HStack(spacing: 10) {
                                AvatarView(fileName: target.displayPortrait, fallbackTitle: target.displayName, size: 38, shape: .rounded)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(target.displayName)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(TavoPalette.textPrimary)
                                    HStack(spacing: 6) {
                                        Text("当前 \(target.slotCount) 版")
                                        if let wl = target.normalizedWorldLabel {
                                            Text("· \(wl)").foregroundColor(TavoPalette.champagne)
                                        }
                                    }
                                    .font(.caption2)
                                    .foregroundColor(TavoPalette.textSecondary)
                                }
                                Spacer()
                                Image(systemName: "arrow.right.circle")
                                    .foregroundColor(TavoPalette.champagne)
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "搜索目标角色")
            .navigationTitle("合并为版本卡")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(TavoPalette.champagne)
    }
}
