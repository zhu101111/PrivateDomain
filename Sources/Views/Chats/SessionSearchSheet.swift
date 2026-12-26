import SwiftUI

struct SessionSearchSheet: View {
    @EnvironmentObject private var store: TavernStore
    @Environment(\.dismiss) private var dismiss
    let sessionId: UUID
    let onSelectMessage: (UUID) -> Void
    @State private var query: String
    @State private var scope: HistoryScope
    @State private var limit = 40
    @State private var results = HistorySearch.Results()
    @State private var busy = true
    @State private var revision = 0

    init(sessionId: UUID, query: String = "", scope: HistoryScope = .all,
         onSelectMessage: @escaping (UUID) -> Void) {
        self.sessionId = sessionId
        self.onSelectMessage = onSelectMessage
        _query = State(initialValue: query)
        _scope = State(initialValue: scope)
    }

    private struct Request: Equatable {
        let search: HistorySearch
        let leaf: UUID?
        let revision: Int
        let generating: Bool
    }

    var body: some View {
        let room = store.workspace.sessions.first { $0.id == sessionId }
        let search = HistorySearch(query: query, scope: scope, limit: limit)
        let request = Request(search: search, leaf: room?.activeLeafMessageId, revision: revision,
                              generating: store.isGeneratingSessionIds.contains(sessionId))
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                Picker("消息范围", selection: $scope) {
                    ForEach(HistoryScope.allCases, id: \.self) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented).padding(.horizontal).padding(.top, 8)
                HStack {
                    Text("当前分支 · \(results.count) 条")
                    Spacer()
                    if busy { ProgressView().controlSize(.small) }
                    else { Text("最新在前") }
                }
                .font(.caption).foregroundColor(TavoPalette.textSecondary)
                .padding(.horizontal, 20).padding(.vertical, 12)
                if results.hits.isEmpty && !busy {
                    emptyResults
                } else {
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(results.hits) { hit in row(hit) }
                            if results.count > results.hits.count {
                                Button("继续加载") { limit += 40 }.padding()
                            }
                        }
                        .padding(.horizontal, 16).padding(.bottom, 20)
                    }
                    .scrollDismissesKeyboard(.immediately)
                    .disabled(busy)
                    .id(ScrollKey(query: query, scope: scope))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(TavoPalette.ambientCanvasGradient.ignoresSafeArea())
            .navigationTitle("搜索与收藏")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索正文或发言人")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
        .tint(TavoPalette.champagne)
        .onChange(of: query) { _ in limit = 40 }
        .onChange(of: scope) { _ in limit = 40 }
        .task(id: request) {
            busy = true
            do {
                if !query.isEmpty { try await Task.sleep(nanoseconds: 180_000_000) }
                guard let room else { results = .init(); busy = false; return }
                let found = try await search.results(in: room)
                try Task.checkCancellation()
                results = found
                busy = false
            } catch { /* Replaced by a newer query or dismissed. */ }
        }
    }

    private struct ScrollKey: Hashable {
        let query: String
        let scope: HistoryScope
    }

    private var emptyResults: some View {
        let bookmarks = scope == .saved && query.isEmpty
        return VStack(spacing: 12) {
            Image(systemName: bookmarks ? "bookmark" : "magnifyingglass")
                .font(.largeTitle).foregroundColor(TavoPalette.champagne)
            Text(bookmarks ? "还没有收藏" : "没有匹配的消息").font(.headline)
            Text(bookmarks ? "长按聊天气泡，选择「收藏消息」。" : "换个关键词或切换消息范围试试。")
                .font(.subheadline).foregroundColor(TavoPalette.textSecondary)
        }
        .frame(maxWidth: .infinity).padding(.top, 60)
    }

    private func row(_ hit: HistoryHit) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Button { onSelectMessage(hit.id) } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 7) {
                        Text(hit.name).font(.subheadline.bold()).lineLimit(1).foregroundColor(TavoPalette.champagneSoft)
                        Text("#\(hit.floor)").monospacedDigit()
                        Spacer(minLength: 0)
                        Text(hit.date, format: .dateTime.month().day().hour().minute())
                    }
                    .font(.caption).foregroundColor(TavoPalette.textTertiary)
                    (Text(verbatim: hit.before) +
                     Text(verbatim: hit.match).bold().foregroundColor(TavoPalette.lamplight) +
                     Text(verbatim: hit.after))
                        .font(.subheadline).lineSpacing(3).foregroundColor(TavoPalette.textPrimary)
                        .lineLimit(3).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.leading, 15).padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            Button {
                store.toggleBookmark(in: sessionId, messageID: hit.id)
                revision += 1
            } label: {
                Image(systemName: hit.bookmarked ? "bookmark.fill" : "bookmark")
                    .foregroundColor(hit.bookmarked ? TavoPalette.lamplight : TavoPalette.textTertiary)
                    .frame(width: 44, height: 46).contentShape(Rectangle())
            }
            .accessibilityLabel(hit.bookmarked ? "取消收藏" : "收藏消息")
        }
        .buttonStyle(.plain)
        .background(TavoPalette.cardDark, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(TavoPalette.hairline, lineWidth: 0.7))
    }
}
