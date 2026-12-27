import CoreNetwork
import DesignSystem
import SwiftUI

/// One colleague's leave: what is left, then every request.
struct EmployeeLeavePage: View {
    private let name: String
    @State private var model: EmployeeLeaveModel
    @State private var undoing: PastLeave?

    init(context: HRFeatureContext, person: UUID, name: String) {
        self.name = name
        _model = State(initialValue: EmployeeLeaveModel(context: context, person: person))
    }

    private var copy: LeaveCopy {
        LeaveCopy(language: model.context.language)
    }

    var body: some View {
        List {
            Section(copy.text("team.balances")) {
                RecordRows(load: model.balances, language: copy.language, retry: model.load) { value in
                    LeaveBalanceList(balances: value.items, copy: copy)
                }
            }
            Section(copy.text("team.history")) {
                RecordRows(load: model.history, language: copy.language, retry: model.load) { history in
                    rows(history)
                }
            }
        }
        .navigationTitle(name)
        .task { await model.load() }
        .refreshable { await model.load() }
        .sheet(item: $undoing) { item in
            UndoApprovalSheet(
                write: model.write, language: copy.language,
                send: { await model.undo(item.id, note: $0) }, checked: model.load,
                summary: { LeaveRequestSummary(request: item.request, copy: copy) }
            )
        }
    }

    @ViewBuilder
    private func rows(_ history: LeaveHistory) -> some View {
        if history.items.isEmpty {
            EmployeeNote(text: copy.text("team.noHistory"))
                .accessibilityIdentifier("employee-leave-empty")
        }
        ForEach(history.items) { item in
            PastLeaveRow(item: item, copy: copy)
            if model.hasOriginal(item.id) {
                Button(ApprovalsCopy(language: model.context.language)("list.checkOriginal")) {
                    Task { await model.recover(item.id) }
                }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("employee-leave-check-original")
            } else if model.canUndo(item), model.write.isOpen(to: item.id) {
                Button(copy.text("undo.button"), role: .destructive) {
                    model.write.clear()
                    undoing = item
                }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("employee-leave-undo")
            }
        }
        if let problem = model.moreProblem {
            LeaveWarning(message: problem.message ?? LiveCopy.title(problem, language: copy.language))
        }
        if history.hasMore {
            Button(copy.text("team.more")) {
                Task { await model.loadMore() }
            }
            .frame(minHeight: CGFloat.five.minTapTarget)
            .disabled(model.isLoadingMore)
            .accessibilityIdentifier("employee-leave-more")
        }
    }
}

/// One request in the history, with what was written about it.
struct PastLeaveRow: View {
    let item: PastLeave
    let copy: LeaveCopy

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            LeaveRequestSummary(request: item.request, copy: copy)
            if let reason = item.request.reason {
                EmployeeNote(text: reason)
            }
            if let note = item.request.decisionNote {
                EmployeeNote(text: copy.text("team.decisionNote", note))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("employee-leave-row")
    }
}
