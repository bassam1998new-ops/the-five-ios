import DesignSystem
import SwiftUI

struct DinaBubbleView: View {
    let entry: DinaChatModel.Entry
    let copy: DinaCopy
    let canSendAgain: Bool
    let sendAgain: () -> Void

    @Environment(\.layoutDirection) private var direction

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            message
            if canSendAgain {
                Text(copy("again.note"))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(copy("again"), action: sendAgain)
                    .font(Font.five.button)
                    .foregroundStyle(Color.five.ink)
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("dina-send-again")
            }
        }
        .padding(CGFloat.five.space12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(entry.mine ? Color.five.surface : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: CGFloat.five.space12))
    }

    private var message: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            HStack(spacing: CGFloat.five.space8) {
                if !entry.mine {
                    DinaPortrait(size: 28)
                }
                Text(copy(entry.mine ? "you" : "dina"))
                    .font(Font.five.secondary.weight(.semibold))
                    .foregroundStyle(Color.five.inkSecondary)
            }
            ForEach(Array(DinaText.lines(entry.text).enumerated()), id: \.offset) { _, line in
                Text(DinaText.attributed(line))
                    .font(Font.five.body)
                    .foregroundStyle(Color.five.ink)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.layoutDirection, direction(of: line))
            }
            status
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(entry.mine ? "dina-message-mine" : "dina-message-answer")
    }

    @ViewBuilder
    private var status: some View {
        switch entry.state {
        case .thinking:
            // A system spinner stays still when Reduce Motion is on; the words carry the state.
            ProgressView(copy("state.thinking"))
        case .answering:
            Text(copy("state.answering"))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
        default:
            if let state = entry.state, let note = copy.note(state) {
                Label(note, systemImage: "exclamationmark.circle")
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func direction(of line: String) -> LayoutDirection {
        DinaText.isRightToLeft(line).map { $0 ? .rightToLeft : .leftToRight } ?? direction
    }
}
