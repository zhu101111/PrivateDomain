import SwiftUI

struct ChoiceStripView: View {
    let choices: [String]
    let theme: ChatTheme
    let isDisabled: Bool
    let onSelectSend: (String) -> Void
    let onFillDraft: (String) -> Void
    let onRegenerateChoices: (() -> Void)?

    @State private var collapsed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Label("剧情选项", systemImage: "signpost.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(Color(hex: theme.accentHex))
                Spacer()
                if !collapsed, let onRegenerateChoices {
                    Button {
                        Haptics.selection()
                        onRegenerateChoices()
                    } label: {
                        Label("换一批", systemImage: "arrow.triangle.2.circlepath")
                            .font(.caption2.weight(.medium))
                            .foregroundColor(theme.canvasInk.opacity(0.75))
                    }
                    .buttonStyle(.plain)
                    .disabled(isDisabled)
                }
                Button {
                    withAnimation(.easeOut(duration: 0.18)) { collapsed.toggle() }
                    Haptics.selection()
                } label: {
                    Text(collapsed ? "展开 (\(choices.count))" : "收起")
                        .font(.caption2.weight(.medium))
                        .foregroundColor(theme.canvasInk.opacity(0.68))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)

            if !collapsed {
                VStack(spacing: 6) {
                    ForEach(Array(choices.enumerated()), id: \.offset) { idx, option in
                        HStack(spacing: 0) {
                            Button {
                                guard !isDisabled else { return }
                                Haptics.light()
                                onSelectSend(option)
                            } label: {
                                HStack(spacing: 8) {
                                    Text("\(idx + 1)")
                                        .font(.caption2.weight(.bold).monospacedDigit())
                                        .foregroundColor(Color(hex: theme.accentHex))
                                        .frame(width: 20, height: 20)
                                        .background(Color(hex: theme.accentHex).opacity(0.14), in: Circle())
                                    Text(option)
                                        .font(.subheadline)
                                        .foregroundColor(theme.canvasInk)
                                        .multilineTextAlignment(.leading)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .padding(.leading, 10)
                                .padding(.vertical, 9)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(ScalePressButtonStyle(scale: 0.985))
                            .contextMenu {
                                Button {
                                    onFillDraft(option)
                                    Haptics.selection()
                                } label: {
                                    Label("填入输入框编辑", systemImage: "pencil")
                                }
                                Button {
                                    UIPasteboard.general.string = option
                                    Haptics.selection()
                                } label: {
                                    Label("复制选项", systemImage: "doc.on.doc")
                                }
                            }

                            Button {
                                Haptics.selection()
                                onFillDraft(option)
                            } label: {
                                Image(systemName: "square.and.pencil")
                                    .font(.caption)
                                    .foregroundColor(theme.canvasInk.opacity(0.65))
                                    .frame(width: 38, height: 38)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("填入输入框编辑")
                        }
                        .liquidGlass(
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous),
                            tint: Color(hex: theme.backgroundSecondaryHex),
                            tintOpacity: theme.canvasIsLight ? 0.78 : 0.62,
                            isLight: theme.canvasIsLight,
                            shadowRadius: 0,
                            useMaterial: false
                        )
                    }
                }
                .disabled(isDisabled)
            }
        }
        .padding(.top, 2)
    }
}
