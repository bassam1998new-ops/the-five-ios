import CoreNetwork
import DesignSystem
import SwiftUI

/// What was reported about this payslip, and the button that reports a problem.
struct PayslipProblemSection: View {
    @Bindable var model: PayslipProblemModel

    private var copy: PayslipsCopy {
        PayslipsCopy(language: model.context.language)
    }

    var body: some View {
        Group {
            // Not found means there is nothing to report on: a replaced payslip nobody asked about.
            if model.problem.problem?.kind != .notFound {
                LiveStateView(
                    model.problem, language: model.context.language, retry: { await model.load() },
                    content: { report($0) }
                )
            }
        }
        .task(id: model.payslipID) { await model.load() }
    }

    @ViewBuilder
    private func report(_ report: PayslipProblem) -> some View {
        if !report.messages.isEmpty {
            EmployeeBoardCard(title: copy.text("problem.sent.title"), symbol: "text.bubble") {
                if let status = report.status {
                    EmployeeNote(text: copy.text("problem.status.\(status.rawValue)"))
                        .accessibilityIdentifier("payslip-problem-status")
                }
                if let category = report.category {
                    EmployeeNote(text: copy.text("problem.category.\(category.rawValue)"))
                }
                MessageThread(entries: report.messages.map(entry), language: model.context.language)
                if !report.canAsk {
                    EmployeeNote(text: copy.text("problem.replaced"))
                }
            }
        }
        if report.canAsk {
            FiveButton(copy.text(report.messages.isEmpty ? "problem.report" : "problem.again"), role: .secondary) {
                model.compose()
            }
            .accessibilityIdentifier("payslip-problem-report")
            .sheet(isPresented: $model.isWriting) {
                PayslipProblemSheet(model: model)
            }
        }
    }

    private func entry(_ message: PayslipProblem.Message) -> MessageThread.Entry {
        MessageThread.Entry(
            title: copy.text(message.isAnswer ? "problem.answer" : "problem.mine"),
            text: message.text, sentAt: message.sentAt,
            identifier: message.isAnswer ? "payslip-problem-answer" : "payslip-problem-mine"
        )
    }
}
