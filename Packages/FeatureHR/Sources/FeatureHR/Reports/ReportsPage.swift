import CoreNetwork
import DesignSystem
import Observation
import SwiftUI

@MainActor
@Observable
final class ReportsModel {
    let context: HRFeatureContext
    let reports = LiveLoad<[ReportEntry]>()
    @ObservationIgnored private let access: BusinessPageAccess

    init(context: HRFeatureContext) {
        self.context = context
        access = context.businessAccess(.reports)
        context.onRetirement { [weak self] in self?.reports.retire(APIProblem(.notAvailable)) }
    }

    func load() async {
        guard context.has(.reports) else { return }
        let includePayroll = context.canViewPaidPayrollReports
        // Verify access again before displaying even a count from a protected report.
        let problem = await reports.load(fresh: true) {
            let result = await access.reports()
            return result.map { entries in
                entries.filter { includePayroll || $0.key != .payrollSummary }
            }
        }
        context.noteBusinessProblem(problem)
    }

    /// Only reports the server offers, grouped in a fixed order.
    static func groups(_ reports: [ReportEntry]) -> [(category: ReportEntry.Category, entries: [ReportEntry])] {
        ReportEntry.Category.allCases.compactMap { category in
            let entries = reports.filter { $0.category == category && $0.isAvailable }
            return entries.isEmpty ? nil : (category, entries)
        }
    }
}

/// The website's charts, then how many records each report covers.
struct ReportsPage: View {
    @State private var model: ReportsModel
    @State private var charts: ReportChartsModel

    init(context: HRFeatureContext) {
        _model = State(initialValue: ReportsModel(context: context))
        _charts = State(initialValue: ReportChartsModel(context: context))
    }

    private var language: FiveAppLanguage {
        model.context.language
    }

    private func copy(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: language, table: "Reports")
    }

    var body: some View {
        ScrollView {
            VStack(spacing: CGFloat.five.space16) {
                if charts.isOffered {
                    ReportChartsSection(model: charts)
                }
                LiveStateView(model.reports, language: language, retry: { await model.load() }, content: { list($0) })
            }
            .padding(CGFloat.five.screenMargin)
        }
        .background(Color.five.canvas)
        .toolbar {
            if charts.isPaidPayrollOffered {
                ToolbarItem(placement: .primaryAction) {
                    AmountPrivacyButton(copy: PayslipsCopy(language: language))
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .accessibilityIdentifier("reports-page")
    }

    private func load() async {
        await model.load()
        await charts.load()
    }

    @ViewBuilder
    private func list(_ reports: [ReportEntry]) -> some View {
        let groups = ReportsModel.groups(reports)
        if groups.isEmpty {
            FiveSurface {
                FiveEmptyRow(systemName: "chart.bar", text: copy("empty"))
                    .accessibilityIdentifier("reports-empty")
            }
        } else {
            ForEach(groups, id: \.category) { group in
                FiveSurface {
                    VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                        FiveSectionHeading(copy("category.\(group.category.rawValue)"))
                        ForEach(group.entries) { entry in
                            FinanceFact(
                                label: copy("report.\(entry.key.rawValue)"),
                                value: entry.records.map {
                                    FiveLocale.formatInteger($0, locale: language.locale)
                                } ?? copy("count.unknown")
                            )
                            .accessibilityIdentifier("reports-row")
                        }
                    }
                }
            }
            EmployeeNote(text: copy("counts.note"))
        }
    }
}
