import SwiftUI

struct CognitionSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let sessionId: UUID
    @State private var selected: UUID?
    @State private var drafts: [UUID:String] = [:]
    @State private var path: [String] = []
    @State private var value = ""
    @State private var error = ""

    var body: some View {
        NavigationStack {
            Form {
                if let session = store.workspace.sessions.first(where: { $0.id == sessionId }) {
                    let cards = store.characters(for: session)
                    if let id = selected ?? cards.first?.id {
                        let current = CognitionEdit.current(in: session.activeBranchMessages(), for: id)
                        let belief = (drafts[id] ?? current).trimmingCharacters(in: .whitespacesAndNewlines)
                        let fields = CognitionEdit.Field.fields(MVUEngine.deserializeStatData(session.chatVariables["stat_data"]))
                        let field = fields.first { $0.path == path }
                        Section("角色") {
                            Picker("修改对象", selection: Binding(get: { id }, set: { next in
                                selected = next
                                path = []
                                error = ""
                            })) {
                                ForEach(cards, id: \.id) { card in Text(card.displayName).tag(card.id) }
                            }
                        }
                        Section {
                            TextEditor(text: Binding(get: { drafts[id] ?? current }, set: { drafts[id] = $0 }))
                                .frame(minHeight: 120).id(id)
                            if !current.isEmpty {
                                Button("清空已设认知", role: .destructive) { drafts[id] = "" }
                            }
                        } header: { Text("当前认知 · 仅对该角色生效") }
                          footer: { Text("例如「她一直记得那封信，也认定寄信人是旧友」。可直接改写整段，清空后解除设定。聊天中不会出现你的指令。") }

                        if !fields.isEmpty {
                            Section {
                                Picker("字段", selection: $path) {
                                    Text("不修改").tag([String]())
                                    ForEach(fields) { f in Text(f.label).tag(f.path) }
                                }.pickerStyle(.navigationLink)
                                .onChange(of: path) { next in value = fields.first { $0.path == next }?.value ?? "" }
                                if let field {
                                    Text("原值  \(field.value)").foregroundStyle(.secondary)
                                    if field.kind == .flag {
                                        Picker("新值", selection: $value) {
                                            Text("是").tag("true")
                                            Text("否").tag("false")
                                        }
                                    } else {
                                        TextField(field.kind == .number ? "输入新数字" : "输入新内容", text: $value)
                                    }
                                }
                            } header: { Text("会话状态 · 可选") }
                              footer: { Text("状态栏变量在本会话共享。每次可直接修改一项，请核对字段所属角色。文字设定不会自动改写数值。") }
                        }
                        Section {
                            Button("发送修改") { submit(id, belief, field, true) }
                            Button("仅应用") { submit(id, belief, field, false) }
                        } footer: { Text("发送后立即请该角色回应一次。仅应用会保存修改，等下次聊天时生效。普通聊天草稿会保留。") }
                        .disabled((belief == current && (field == nil || field?.value == value)) || store.isGeneratingSessionIds.contains(sessionId))
                        if !error.isEmpty { Text(error).foregroundStyle(.red) }
                    } else { Text("请先添加角色") }
                }
            }
            .navigationTitle("认知修改")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
        }
    }

    private func submit(_ id: UUID, _ belief: String, _ field: CognitionEdit.Field?, _ reply: Bool) {
        var change = field
        change?.value = value
        let edit = CognitionEdit(target: id, belief: belief, change: change, requestedReply: reply)
        if let issue = store.submitCognition(edit, in: sessionId) { error = issue }
        else { dismiss() }
    }
}

struct CognitionReceipt: View {
    let edit: CognitionEdit
    let name: String
    let siblings: [UUID]
    let switchTo: (UUID) -> Void
    let rewind: () -> Void

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: edit.belief.isEmpty ? "无额外认知" : edit.belief)
                if let change = edit.change { Text(verbatim: "\(change.label) → \(change.value)") }
                if siblings.count > 1 {
                    Menu("切换分支") {
                        ForEach(Array(siblings.enumerated()), id: \.offset) { n, node in
                            Button("分支 \(n+1)") { switchTo(node) }
                        }
                    }
                }
                Button("回退到修改前", role: .destructive, action: rewind)
            }.frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Label("\(name) · \(edit.requestedReply ? "已发送修改" : "已应用修改")", systemImage: "brain.head.profile")
        }
        .font(.footnote).padding(12).background(.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
    }
}
