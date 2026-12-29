import DesignSystem
import SwiftUI

#if canImport(UIKit)
import UIKit
import UniformTypeIdentifiers
#endif

struct DinaBubbleView: View {
    let entry: DinaChatModel.Entry
    let copy: DinaCopy
    let availableWidth: CGFloat
    let canSendAgain: Bool
    let copyCurrent: @MainActor () -> String?
    let sendAgain: () -> Void

    @Environment(\.layoutDirection) private var direction
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var copied = false

    var body: some View {
        if entry.mine {
            question
        } else {
            answer
        }
    }

    private var question: some View {
        Text(entry.text)
            .font(.body)
            .lineSpacing(6)
            .foregroundStyle(.white)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
            .environment(\.layoutDirection, direction(of: entry.text))
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .background(Color(red: 13 / 255, green: 13 / 255, blue: 13 / 255),
                        in: RoundedRectangle(cornerRadius: 22))
            .frame(maxWidth: availableWidth * (typeSize.isAccessibilitySize ? 0.92 : 0.78), alignment: .trailing)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityIdentifier("dina-message-mine")
    }

    private var answer: some View {
        VStack(alignment: .leading, spacing: 12) {
            liveStatus
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(DinaText.richLines(entry.text).enumerated()), id: \.offset) { _, line in
                    formatted(line)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("dina-message-answer")
            ending
            if !entry.text.isEmpty, entry.state?.isRunning != true {
                copyAction
            }
            if canSendAgain {
                Text(copy("again.note"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(copy("again"), action: sendAgain)
                    .font(.headline)
                    .foregroundStyle(Color.five.primaryAction)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("dina-send-again")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var liveStatus: some View {
        if entry.state == .thinking || entry.state == .answering {
            HStack(spacing: 8) {
                if entry.state == .thinking { ProgressView().accessibilityHidden(true) }
                Text(copy(entry.state == .thinking ? "state.thinking" : "state.answering"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .accessibilityIdentifier("dina-run-status")
        }
    }

    @ViewBuilder
    private var ending: some View {
        if let state = entry.state, let note = copy.note(state) {
            Label(note, systemImage: "exclamationmark.circle")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("dina-answer-ending")
        }
    }

    @ViewBuilder
    private func formatted(_ line: DinaRichLine) -> some View {
        switch line.kind {
        case .space:
            Color.clear.frame(height: 3).accessibilityHidden(true)
        case .heading:
            words(line.text)
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
        case let .list(prefix):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(prefix).font(.body.weight(.medium))
                words(line.text).font(.body)
            }
        case .quote:
            HStack(alignment: .top, spacing: 10) {
                Capsule().fill(Color.five.hairline).frame(width: 3)
                    .accessibilityHidden(true)
                words(line.text).font(.body).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .code:
            Text(line.text)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.five.controlFill, in: RoundedRectangle(cornerRadius: 8))
                .fixedSize(horizontal: false, vertical: true)
        case .paragraph:
            words(line.text).font(.body)
        }
    }

    private func words(_ text: String) -> some View {
        Text(DinaText.attributed(text))
            .lineSpacing(6)
            .foregroundStyle(Color.primary)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.layoutDirection, direction(of: text))
    }

    @ViewBuilder
    private var copyAction: some View {
        #if os(iOS)
        Button {
            // Resolve the exact still-admitted answer immediately before touching the pasteboard.
            // A displaced or retired callback cannot export its captured text.
            guard let text = copyCurrent() else { return }
            UIPasteboard.general.setItems(
                [[UTType.plainText.identifier: text]],
                options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)]
            )
            copied = true
        } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(copy(copied ? "answer.copied" : "answer.copy"))
        .accessibilityIdentifier("dina-copy-answer")
        #endif
    }

    private func direction(of line: String) -> LayoutDirection {
        DinaText.isRightToLeft(line).map { $0 ? .rightToLeft : .leftToRight } ?? direction
    }
}
