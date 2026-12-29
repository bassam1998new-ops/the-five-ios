import CoreNetwork
import DesignSystem
import SwiftUI

/// One employee's leave data stays inside the selected record. A denied balance is not guessed from history.
struct PersonLeaveDetailsPage: View {
    @State private var model: PersonLeaveDetailsModel
    private let name: String

    init(context: HRFeatureContext, person: PersonRecord, admission: PersonDossierAdmission) {
        name = person.name
        _model = State(initialValue: PersonLeaveDetailsModel(context: context, person: person.id, admission: admission))
    }

    private var copy: LeaveCopy { LeaveCopy(language: model.context.language) }
    private var peopleCopy: PeopleCopy { PeopleCopy(language: model.context.language) }

    var body: some View {
        List {
            Section {
                Text(name)
                    .font(Font.five.headline)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("person-leave-subject")
            }
            Section(copy.text("team.balances")) {
                RecordRows(load: model.balances, language: copy.language, retry: model.load) { balance in
                    switch balance {
                    case let .visible(value):
                        if value.items.isEmpty {
                            EmployeeNote(text: copy.text("balances.empty"))
                        }
                        ForEach(value.items) { balance in
                            FiveMetricTile(balance.typeName, value: copy.days(balance.remaining))
                                .accessibilityIdentifier("person-leave-balance-\(balance.id.uuidString.lowercased())")
                        }
                    case .notReturned:
                        EmployeeNote(text: peopleCopy.text("record.balanceNotReturned"))
                            .accessibilityIdentifier("person-leave-balance-unavailable")
                    }
                }
            }
            Section(copy.text("team.history")) {
                RecordRows(load: model.history, language: copy.language, retry: model.load) { history in
                    historyRows(history)
                }
            }
        }
        .fiveBoardList()
        .task { await model.load() }
        .refreshable { await model.load() }
    }

    @ViewBuilder private func historyRows(_ history: LeaveHistory) -> some View {
        if history.items.isEmpty {
            let key = model.hasReturnedBalance ? "record.historyEmpty" : "record.historyNotReturned"
            EmployeeNote(text: peopleCopy.text(key))
                .accessibilityIdentifier("person-leave-empty")
        }
        ForEach(history.items) { item in
            LeaveRequestSummary(request: item.request, copy: copy)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("person-leave-row-\(item.id.uuidString.lowercased())")
        }
        if let problem = model.moreProblem {
            LeaveWarning(message: problem.message ?? LiveCopy.title(problem, language: copy.language))
        }
        if history.hasMore {
            Button(copy.text("team.more")) { Task { await model.loadMore() } }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .disabled(model.isLoadingMore)
                .accessibilityIdentifier("person-leave-more")
        }
    }
}
