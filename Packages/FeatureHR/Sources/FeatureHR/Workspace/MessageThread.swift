import CoreNetwork
import DesignSystem
import SwiftUI

/// The messages about one record, oldest first.
struct MessageThread: View {
    struct Entry {
        let title: String
        let text: String
        let sentAt: Date
        let identifier: String
    }

    let entries: [Entry]
    let language: FiveAppLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space12) {
            ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                    Text("\(entry.title) · \(LeaveCopy(language: language).day(of: entry.sentAt))")
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                    Text(entry.text)
                        .font(Font.five.body)
                        .foregroundStyle(Color.five.ink)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(entry.identifier)
            }
        }
    }
}

extension MessageThread {
    /// HR's questions and the employee's replies on one request.
    init(leave messages: [LeaveMessage], language: FiveAppLanguage) {
        entries = messages.map { message in
            Entry(
                title: FiveFeatureLocalization.text(
                    "thread.\(message.kind.rawValue)", language: language, table: "Leave"
                ),
                text: message.text, sentAt: message.sentAt, identifier: "leave-message-\(message.kind.rawValue)"
            )
        }
        self.language = language
    }
}
