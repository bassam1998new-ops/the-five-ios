import CoreNetwork
import DesignSystem
import SwiftUI

/// HR's questions and the employee's replies on one request, oldest first.
struct LeaveThread: View {
    let messages: [LeaveMessage]
    let language: FiveAppLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space12) {
            ForEach(Array(messages.enumerated()), id: \.offset) { _, message in
                VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                    Text("\(title(message.kind)) · \(day(message.sentAt))")
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                    Text(message.text)
                        .font(Font.five.body)
                        .foregroundStyle(Color.five.ink)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("leave-message-\(message.kind.rawValue)")
            }
        }
    }

    private func title(_ kind: LeaveMessage.Kind) -> String {
        FiveFeatureLocalization.text("thread.\(kind.rawValue)", language: language, table: "Leave")
    }

    private func day(_ date: Date) -> String {
        LeaveCopy(language: language).day(of: date)
    }
}
