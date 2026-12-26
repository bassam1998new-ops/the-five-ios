import CoreContracts
import CoreNetwork
import DesignSystem
import SwiftUI

private func homeText(_ key: String, _ language: FiveAppLanguage) -> String {
    FiveFeatureLocalization.text(key, language: language, table: "EmployeeHome")
}

struct HomeLeaveCard: View {
    let model: EmployeeHomeModel
    let copy: LeaveCopy

    var body: some View {
        EmployeeCard(title: homeText("home.leave", copy.language), page: .employee(.leave)) {
            LiveStateView(
                model.leave.requests, language: copy.language, retry: { await model.leave.loadRequests() },
                content: { _ in content }
            )
        }
        .accessibilityIdentifier("home-leave")
    }

    @ViewBuilder
    private var content: some View {
        if let next = model.nextLeave {
            row(homeText("home.leave.next", copy.language), next)
        }
        if let waiting = model.waitingLeave {
            row(homeText("home.leave.waiting", copy.language), waiting)
        }
        if model.nextLeave == nil, model.waitingLeave == nil {
            EmployeeNote(text: homeText("home.leave.none", copy.language))
        }
    }

    private func row(_ title: String, _ request: LeaveRequest) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            EmployeeNote(text: title)
            Text("\(copy.range(request.startDate, request.endDate)) · \(copy.typeName(request))")
                .font(Font.five.rowTitle)
                .foregroundStyle(Color.five.ink)
                .fixedSize(horizontal: false, vertical: true)
            FiveStatusBadge(kind: copy.badge(request.status), label: copy.status(request.status))
        }
        .accessibilityElement(children: .combine)
    }
}

struct HomeBalanceCard: View {
    let model: EmployeeHomeModel
    let copy: LeaveCopy

    var body: some View {
        EmployeeCard(title: copy.text("balances.title"), page: .employee(.leave)) {
            LiveStateView(
                model.leave.balances, language: copy.language, retry: { await model.leave.loadBalances() },
                content: { LeaveBalanceList(balances: $0.items, copy: copy) }
            )
        }
        .accessibilityIdentifier("home-balances")
    }
}

struct HomePayslipCard: View {
    let model: EmployeeHomeModel
    let copy: PayslipsCopy

    var body: some View {
        EmployeeCard(title: homeText("home.payslip", copy.language), page: .employee(.payslips)) {
            LiveStateView(
                model.payslips.payslips, language: copy.language, retry: { await model.payslips.load() },
                content: { _ in latest }
            )
        }
        .accessibilityIdentifier("home-payslip")
    }

    @ViewBuilder
    private var latest: some View {
        if let payslip = model.latestPayslip {
            PayslipRow(payslip: payslip, copy: copy) { model.context.open(.employee(.payslips)) }
        } else {
            EmployeeNote(text: copy.text("list.empty"))
        }
    }
}

struct EmployeeHomeLinks: View {
    let links: [HRSpaceDestination]
    let context: HRFeatureContext

    var body: some View {
        if !links.isEmpty {
            EmployeeCard(title: homeText("home.links", context.language)) {
                ForEach(links, id: \.self) { link in
                    Button {
                        context.open(link)
                    } label: {
                        FiveTileLabel(
                            FiveLocalization.text(link.entry.titleKey, language: context.language),
                            systemName: link.entry.symbol, tint: link.tint
                        )
                        .font(Font.five.rowTitle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("home-link-\(link.entry.testName)")
                }
            }
        }
    }
}
