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
        EmployeeBoardCard(title: homeText("home.leave", copy.language), symbol: "calendar") {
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
            if model.nextLeave != nil { Divider() }
            row(homeText("home.leave.waiting", copy.language), waiting)
        }
        if model.nextLeave == nil, model.waitingLeave == nil {
            EmployeeNote(text: homeText("home.leave.none", copy.language))
        }
    }

    private func row(_ title: String, _ request: LeaveRequest) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: CGFloat.five.space8) {
                facts(title, request)
                Spacer(minLength: CGFloat.five.space4)
                status(request)
            }
            VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                facts(title, request)
                status(request)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func facts(_ title: String, _ request: LeaveRequest) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            EmployeeNote(text: title)
            Text(copy.typeName(request)).font(Font.five.rowTitle).foregroundStyle(Color.five.ink)
            EmployeeNote(text: copy.range(request.startDate, request.endDate))
        }
    }

    private func status(_ request: LeaveRequest) -> some View {
        FiveStatusBadge(kind: copy.badge(request.status), label: copy.status(request.status))
    }
}

struct HomeBalanceCard: View {
    let model: EmployeeHomeModel
    let copy: LeaveCopy
    let request: () -> Void

    var body: some View {
        EmployeeBoardCard(title: copy.text("balances.title"), symbol: "calendar") {
            LiveStateView(
                model.leave.balances, language: copy.language, retry: { await model.leave.loadBalances() },
                content: { LeaveBalanceList(balances: $0.items, copy: copy, focusesRemaining: true) }
            )
            .accessibilityIdentifier("home-balances")
            // Keep the existing action when the type read is unavailable so the form can explain it.
            if model.leave.types.value?.isEmpty != true {
                FiveButton(copy.text("request.action"), systemName: "plus", action: request)
                    .accessibilityIdentifier("home-request-leave")
            }
        }
    }
}

struct HomePayslipCard: View {
    let model: EmployeeHomeModel
    let copy: PayslipsCopy

    var body: some View {
        EmployeeBoardCard(title: homeText("home.payslip", copy.language), symbol: "doc.text") {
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
            EmployeeBoardCard(title: homeText("home.links", context.language)) {
                ForEach(links, id: \.self) { link in
                    EmployeeHomeLink(destination: link, context: context, insideCard: true)
                    if link != links.last { Divider() }
                }
            }
        }
    }
}

struct EmployeeHomeLink: View {
    let destination: HRSpaceDestination
    let context: HRFeatureContext
    var insideCard = false

    var body: some View {
        if insideCard {
            link
        } else {
            EmployeeBoardCard {
                link
            }
        }
    }

    private var link: some View {
        Button {
            context.open(destination)
        } label: {
            FiveRecordRow(
                FiveLocalization.text(destination.entry.titleKey, language: context.language),
                leading: .symbol(destination.entry.symbol), showsChevron: true
            )
            .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home-link-\(destination.entry.testName)")
    }
}
