import CoreNetwork
import DesignSystem
import Observation
import SwiftUI

/// Who has approved leave on one day, worked out on the phone from the team's approved requests.
@MainActor
@Observable
final class AwayModel {
    let context: HRFeatureContext
    private(set) var leave = LiveLoad<[TeamLeaveRequest]>()
    private(set) var day: String

    init(context: HRFeatureContext, now: Date = Date()) {
        self.context = context
        day = WorkplaceTime.day(of: now)
        context.onRetirement { [weak self] in self?.leave = LiveLoad() }
    }

    /// Both ends of a leave count. Day keys sort as dates.
    var away: [TeamLeaveRequest] {
        guard context.isCurrent() else { return [] }
        return (leave.value ?? [])
            .filter { $0.status == .approved && $0.startDate <= day && day <= $0.endDate }
            .sorted { ($0.employeeName ?? "").localizedStandardCompare($1.employeeName ?? "") == .orderedAscending }
    }

    func load() async {
        guard context.isCurrent() else { return }
        let problem = await leave.load { [context] in
            await context.managementAPI.teamLeave(context.scope, status: .approved).map { items in
                items.compactMap { item in
                    guard case let .leave(request) = item else { return nil }
                    return request
                }
            }
        }
        context.reportManagementProblem(problem)
    }

    /// Every approved request is already loaded, so another day needs no new read.
    func move(_ delta: Int) {
        day = WorkplaceTime.day(day, adding: delta) ?? day
    }
}

struct AwayPage: View {
    @State private var model: AwayModel

    init(context: HRFeatureContext) {
        _model = State(initialValue: AwayModel(context: context))
    }

    private var copy: ApprovalsCopy {
        ApprovalsCopy(language: model.context.language)
    }

    var body: some View {
        List {
            Section {
                PeriodStepper(
                    title: copy.day(model.day), previous: copy("away.previous"), next: copy("away.next"),
                    canNext: true, identifier: "away-day", move: model.move
                )
            }
            RecordRows(load: model.leave, language: copy.language, retry: model.load) { _ in
                if model.away.isEmpty {
                    FiveEmptyRow(systemName: "sun.max", text: copy("away.empty"))
                        .accessibilityIdentifier("away-empty")
                }
                ForEach(model.away) { row($0) }
            }
        }
        .fiveBoardList()
        .navigationTitle(copy("away.title"))
        .task { await model.load() }
        .refreshable { await model.load() }
    }

    private func row(_ request: TeamLeaveRequest) -> some View {
        let name = request.employeeName ?? copy("row.unnamed")
        return FiveRecordRow(
            name, subtitle: request.leaveTypeName ?? copy("kind.leave"),
            detail: copy.range(request.startDate, request.endDate),
            leading: .initials(ManagementRecordPresentation.initials(name))
        )
        .accessibilityIdentifier("away-row")
    }
}
