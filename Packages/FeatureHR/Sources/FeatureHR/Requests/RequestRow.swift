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
        EmployeeBoardCard(accent: badge == .rejected ? Color.five.destructive : nil) {
            VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: CGFloat.five.space8) {
                        heading
                        Spacer(minLength: CGFloat.five.space4)
                        FiveStatusBadge(kind: badge, label: status)
                    }
                    VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                        heading
                        FiveStatusBadge(kind: badge, label: status)
                    }
                }
                ForEach(lines, id: \.self) { line in
                    Text(line)
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                }
                if let answer, !answer.isEmpty {
                    Divider()
                    Label(copy("answer", answer), systemImage: "text.bubble")
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.ink)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(identifier)
            attachment()
            if canCancel {
                Divider()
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
    }

    private var heading: some View {
        Text(title)
            .font(Font.five.cardTitle)
            .foregroundStyle(Color.five.ink)
    }
}
