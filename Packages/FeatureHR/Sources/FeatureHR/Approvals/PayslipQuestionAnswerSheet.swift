import CoreNetwork
import DesignSystem
import SwiftUI

struct QuestionAnswerReview: Identifiable {
    let id = UUID()
    let detail: PayslipQuestionDetail
    let action: PayslipQuestionAnswer.Action
}

/// Review who and which payslip receives the message. The confirmed text is immutable during send.
struct PayslipQuestionAnswerSheet: View {
    let language: FiveAppLanguage
    let review: QuestionAnswerReview
    let confirm: (PayslipQuestionAnswer) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var message = ""

    private var copy: ApprovalsCopy {
        ApprovalsCopy(language: language)
    }

    private var answer: PayslipQuestionAnswer? {
        PayslipQuestionAnswer(action: review.action, message: message)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(copy("question.conversation")) {
                    Text(review.detail.employeeName ?? copy("row.unnamed"))
                        .font(Font.five.headline)
                    Text(copy.month(review.detail.period))
                    if let last = review.detail.thread.messages.last {
                        Text(last.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Section {
                    TextField(copy("question.message.placeholder"), text: $message, axis: .vertical)
                        .lineLimit(3 ... 8)
                        .accessibilityIdentifier("payslip-question-message")
                } footer: {
                    Text(copy.format(
                        "reject.count",
                        copy.number(message.trimmingCharacters(in: .whitespacesAndNewlines).utf16.count),
                        copy.number(PayslipQuestionAnswer.limit)
                    ))
                }
                Section {
                    Text(copy("question.review.\(review.action.rawValue)"))
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                }
            }
            .navigationTitle(copy("question.\(review.action.rawValue)"))
            .accountInlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("action.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(copy("question.confirm")) {
                        if let answer {
                            confirm(answer)
                            dismiss()
                        }
                    }
                    .disabled(answer == nil)
                    .accessibilityIdentifier("payslip-question-confirm")
                }
            }
        }
        .environment(\.layoutDirection, language.layoutDirection)
        .privacySensitive()
    }
}
