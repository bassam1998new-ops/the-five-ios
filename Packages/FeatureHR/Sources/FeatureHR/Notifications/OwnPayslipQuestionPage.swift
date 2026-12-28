import CoreNetwork
import DesignSystem
import SwiftUI

/// The notification points to one employee-owned issued item, even if a later payslip replaced it.
/// Do not pick the newest payslip or use a management request ID as a payslip item ID.
struct OwnPayslipQuestionPage: View {
    let itemID: UUID
    let context: HRFeatureContext
    @State private var thread = LiveLoad<PayslipQuestionThread>()

    var body: some View {
        List {
            if let value = thread.value {
                QuestionThreadSection(thread: value, language: context.language)
            } else {
                Section {
                    LiveStateView(thread, language: context.language, retry: load) { _ in EmptyView() }
                }
            }
        }
        .navigationTitle(ApprovalsCopy(language: context.language)("question.title"))
        .accessibilityIdentifier("own-payslip-question")
        .task(id: itemID) { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        let problem = await thread.load(fresh: true) {
            await context.api.ownPayslipQuestion(context.scope, itemID: itemID)
        }
        if let problem, problem.affectsAccount {
            context.report(problem)
        }
    }
}
