import CoreNetwork
import DesignSystem
import SwiftUI

/// What each colleague has left this year, opening one person's leave.
struct TeamBalancesPage: View {
    private let context: HRFeatureContext
    private let year = LeaveDay.today().year
    @State private var team = LiveLoad<TeamLeaveBalances>()
    @State private var selected: UUID?
    @State private var registeredRetirement = false

    init(context: HRFeatureContext) {
        self.context = context
    }

    private var copy: LeaveCopy {
        LeaveCopy(language: context.language)
    }

    var body: some View {
        List {
            RecordRows(load: team, language: context.language, retry: load) { value in
                if value.people.isEmpty {
                    EmployeeNote(text: copy.text("team.noPeople"))
                        .accessibilityIdentifier("team-balances-empty")
                }
                ForEach(value.people) { row($0) }
            }
        }
        .navigationTitle(copy.text("team.balances"))
        .task {
            if !registeredRetirement {
                registeredRetirement = true
                context.onRetirement { [weak team] in team?.retire() }
            }
            await load()
        }
        .refreshable { await load() }
        .navigationDestination(item: $selected) { id in
            EmployeeLeavePage(context: context, person: id, name: name(id))
        }
    }

    private func load() async {
        guard context.isCurrent() else { return }
        await context.reportManagementProblem(
            team.load { await context.managementAPI.teamLeaveBalances(context.scope, year: year) }
        )
    }

    private func name(_ id: UUID) -> String {
        team.value?.people.first { $0.id == id }?.name ?? ""
    }

    private func row(_ person: TeamMemberBalances) -> some View {
        Button {
            selected = person.id
        } label: {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(person.name)
                    .font(Font.five.rowTitle)
                    .foregroundStyle(Color.five.ink)
                ForEach(person.balances) { balance in
                    EmployeeNote(text: copy.text("team.left", balance.typeName, copy.days(balance.remaining)))
                }
            }
            .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("team-balance-row")
    }
}
