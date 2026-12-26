import SwiftUI

struct SessionPreviewLine: View {
    let session: ChatSession
    @ObservedObject var drafts: ChatDraftBook

    var body: some View {
        HStack(spacing: 5) {
            if drafts.hasDraft(session.id) {
                Text("草稿").fontWeight(.medium).foregroundColor(TavoPalette.lamplight)
                    .fixedSize()
            }
            Text(verbatim: session.lastPreviewText.trimmingCharacters(in: CharacterSet(charactersIn: "*_")))
                .foregroundColor(TavoPalette.textSecondary).lineLimit(1)
        }.font(.caption)
    }
}
