import CoreNetwork
import DesignSystem
import SwiftUI

/// The same authorized detail is opened from the Requests inbox or a notification.
struct PayslipQuestionPage: View {
    let model: PayslipQuestionModel
    let language: FiveAppLanguage
    @State private var review: QuestionAnswerReview?
    @State private var ready = false

    private var copy: ApprovalsCopy {
        ApprovalsCopy(language: language)
    }

    private var pay: PayslipsCopy {
        PayslipsCopy(language: language)
    }

    var body: some View {
        List {
            if model.isRetired {
                LiveProblemView(problem: model.retirementProblem, language: language) {}
            } else if ready {
                content
                answerState
            } else {
                ProgressView(FiveLocalization.text("common.loading", language: language))
                    .frame(maxWidth: .infinity, minHeight: 160)
                    .accessibilityIdentifier("live-loading")
            }
        }
        .navigationTitle(copy("question.title"))
        .accessibilityIdentifier("payslip-question-detail")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if !model.isRetired, model.detail.value != nil {
                    AmountPrivacyButton(copy: pay)
                }
            }
        }
        .task {
            await model.load()
            ready = true
        }
        .refreshable { await model.load() }
        .sheet(item: $review) { review in
            PayslipQuestionAnswerSheet(language: language, review: review) { answer in
                Task { await model.submit(answer, reviewed: review.detail) }
            }
        }
        .onChange(of: model.isRetired) {
            if model.isRetired {
                review = nil
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let detail = model.detail.value {
            QuestionThreadSection(thread: detail.thread, language: language)
            Section {
                Text(detail.employeeName ?? copy("row.unnamed"))
                    .font(Font.five.headline)
                Text(copy.month(detail.period))
                if detail.superseded {
                    Text(pay.text("problem.replaced"))
                        .foregroundStyle(Color.five.inkSecondary)
                }
                // The detail contract only supplies the breakdown while permitted to answer.
                // Do not turn missing/hidden salary lines into a salary of zero.
                if detail.canReply, !detail.earnings.isEmpty {
                    AmountRow(label: copy("question.gross"), amount: detail.gross, currency: detail.currency, copy: pay)
                    AmountRow(label: pay.text("detail.net"), amount: detail.net, currency: detail.currency, copy: pay)
                    lines(pay.text("detail.earnings"), detail.earnings, currency: detail.currency)
                    lines(pay.text("detail.deductions"), detail.deductions, currency: detail.currency)
                    AmountRow(
                        label: pay.text("detail.totalDeductions"), amount: detail.totalDeductions,
                        currency: detail.currency, copy: pay
                    )
                }
            } header: {
                Text(copy("question.payslip"))
            }
            if model.canCompose {
                Section {
                    FiveButton(copy("question.reply")) {
                        review = QuestionAnswerReview(detail: detail, action: .reply)
                    }
                    .accessibilityIdentifier("payslip-question-reply")
                    FiveButton(copy("question.resolve"), role: .secondary) {
                        review = QuestionAnswerReview(detail: detail, action: .resolve)
                    }
                    .accessibilityIdentifier("payslip-question-resolve")
                }
            } else if !detail.canReply, detail.thread.status == .pending {
                Section {
                    Label(copy("question.readOnly"), systemImage: "lock")
                        .foregroundStyle(Color.five.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } else {
            Section {
                LiveStateView(model.detail, language: language, retry: { await model.load() }, content: { _ in
                    EmptyView()
                })
            }
        }
    }

    private func lines(_ title: String, _ lines: [PayslipLine], currency: String) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space12) {
            Text(title)
                .font(Font.five.headline)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                AmountRow(
                    label: language == .arabic && !line.arabicLabel.isEmpty ? line.arabicLabel : line.label,
                    amount: line.amount, currency: currency, copy: pay
                )
            }
        }
    }

    @ViewBuilder
    private var answerState: some View {
        if model.isReviewing || model.write.isSending {
            Section {
                ProgressView(copy("question.sending"))
                    .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget)
            }
        }
        if let action = model.confirmedAction {
            Section {
                Label(copy("question.saved.\(action.rawValue)"), systemImage: "checkmark.circle")
                    .accessibilityIdentifier("payslip-question-confirmed")
            }
        }
        if model.isStale {
            Section {
                Label(copy("question.stale"), systemImage: "exclamationmark.circle")
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("payslip-question-stale")
            }
        }
        if model.write.unconfirmedDraft != nil {
            Section {
                Text(LiveCopy.text("live.unconfirmed.title", language))
                    .font(Font.five.headline)
                    .accessibilityIdentifier("write-unconfirmed")
                Text(LiveCopy.text("live.unconfirmed.detail", language))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                Button(LiveCopy.text("live.unconfirmed.check", language)) {
                    Task { await model.retry() }
                }
                .disabled(model.write.isSending || model.isReviewing)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("write-check")
            }
        } else if let problem = model.write.problem {
            Section {
                Text(problem.message ?? LiveCopy.title(problem, language: language))
                    .foregroundStyle(Color.five.destructive)
                    .accessibilityIdentifier("write-refused")
            }
        }
    }
}

struct QuestionThreadSection: View {
    let thread: PayslipQuestionThread
    let language: FiveAppLanguage

    private var copy: ApprovalsCopy {
        ApprovalsCopy(language: language)
    }

    var body: some View {
        Section {
            Text(PayslipsCopy(language: language).text("problem.status.\(thread.status.rawValue)"))
                .font(Font.five.headline)
                .accessibilityIdentifier("payslip-question-status")
            if let category = thread.category {
                Text(PayslipsCopy(language: language).text("problem.category.\(category.rawValue)"))
                    .foregroundStyle(Color.five.inkSecondary)
            }
            Text(FiveLocalization.isolateLTR("PAY-" + thread.requestID.uuidString.prefix(6).uppercased()))
                .font(Font.five.caption)
                .accessibilityIdentifier("payslip-question-reference")
            MessageThread(entries: thread.messages.map(entry), language: language)
        } header: {
            Text(copy("question.conversation"))
        }
        .privacySensitive()
        .accessibilityIdentifier("payslip-question-thread")
    }

    private func entry(_ message: PayslipQuestionMessage) -> MessageThread.Entry {
        MessageThread.Entry(
            title: copy("question.message.\(message.action.rawValue)"), text: message.text,
            sentAt: message.sentAt, identifier: "payslip-question-message-\(message.action.rawValue)"
        )
    }
}
