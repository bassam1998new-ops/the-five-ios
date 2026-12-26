import CoreNetwork
import DesignSystem
import SwiftUI

struct PayrollRosterCopy {
    let language: FiveAppLanguage
    var payroll: PayrollCopy { PayrollCopy(language: language) }

    func callAsFunction(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: language, table: "PayrollRoster")
    }

    func count(_ page: PayrollEmployeesPage) -> String {
        let loaded = payroll.number(page.items.count)
        guard let total = page.total else { return loaded }
        return String(format: callAsFunction("count"), loaded, payroll.number(total))
    }

    func status(_ profile: PayrollEmployee) -> String {
        let enrollment = callAsFunction("status." + profile.enrollment.rawValue)
        return profile.active ? enrollment : "\(enrollment) · \(callAsFunction("inactive"))"
    }
}

/// Re-reads the selected profile through the authorized roster, never a guessed endpoint.
/// Does not display or retain base amounts: the server does not project a separate pay-read grant.
struct PayrollProfileSummaryPage: View {
    let model: PayrollEmployeesModel
    let selection: PayrollProfileSelection
    @State private var summary = LiveLoad<PayrollProfileSummary>()

    private var copy: PayrollRosterCopy { PayrollRosterCopy(language: model.context.language) }

    var body: some View {
        ScrollView {
            VStack(spacing: CGFloat.five.space16) {
                LiveStateView(summary, language: copy.language, retry: { await load() }, content: { profile($0) })
                if summary.problem?.kind == .notFound {
                    EmployeeNote(text: copy("moved"))
                }
            }.padding(CGFloat.five.screenMargin)
        }
        .background(Color.five.grouped)
        .navigationTitle(copy("detail"))
        .task { await load() }
        .refreshable { await load() }
        .accessibilityIdentifier("payroll-profile-summary")
    }

    private func load() async {
        await summary.load(fresh: true) { await model.readProfile(selection) }
    }

    @ViewBuilder private func profile(_ result: PayrollProfileSummary) -> some View {
        let row = result
        EmployeeCard(title: result.name ?? copy.payroll("name.unknown")) {
            FinanceFact(label: copy("enrollment"), value: copy("status." + row.enrollment.rawValue))
                .accessibilityIdentifier("payroll-profile-enrollment")
            FinanceFact(label: copy("profileState"), value: copy(row.active ? "active" : "inactive"))
            FinanceFact(label: copy.payroll("person.method"), value: copy.payroll.method(row.method))
        }
        EmployeeCard(title: copy("calculation")) {
            FinanceFact(label: copy("basis"), value: copy("basis." + row.calculation.rawValue))
                .accessibilityIdentifier("payroll-profile-basis")
            FinanceFact(
                label: copy("effective"),
                value: row.effectiveFrom
                    .flatMap { FiveLocalization.dateOnly($0, language: copy.language) } ?? copy("notGiven")
            )
            FinanceFact(label: copy("updated"), value: copy.payroll.instant(row.updatedAt))
        }
        EmployeeNote(text: copy("detailScope"))
            .accessibilityIdentifier("payroll-profile-limits")
    }
}
