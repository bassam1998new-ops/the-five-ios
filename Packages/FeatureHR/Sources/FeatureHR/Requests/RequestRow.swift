import DesignSystem
import SwiftUI

/// One request in a list: what it is, where it stands, the answer and, while the server allows, cancel.
struct RequestRow<Attachment: View>: View {
    let title: String
    let lines: [String]
    let badge: FiveStatusKind
    let status: String
    let answer: String?
    let canCancel: Bool
    let isBusy: Bool
    let copy: WorkCopy
    let identifier: String
    let cancel: () async -> Void
    @ViewBuilder let attachment: () -> Attachment
    @State private var confirms = false

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(title)
                    .font(Font.five.headline)
                    .foregroundStyle(Color.five.ink)
                ForEach(lines, id: \.self) { line in
                    Text(line)
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                }
                FiveStatusBadge(kind: badge, label: status)
                if let answer, !answer.isEmpty {
                    Text(copy("answer", answer))
                        .font(Font.five.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(identifier)
            attachment()
            if canCancel {
                Button(copy("cancel"), role: .destructive) { confirms = true }
                    .buttonStyle(.borderless)
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .disabled(isBusy)
                    .accessibilityIdentifier("\(identifier)-cancel")
                    .confirmationDialog(copy("cancel.confirm"), isPresented: $confirms, titleVisibility: .visible) {
                        Button(copy("cancel"), role: .destructive) {
                            Task { await cancel() }
                        }
                    }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, CGFloat.five.space4)
    }
}
