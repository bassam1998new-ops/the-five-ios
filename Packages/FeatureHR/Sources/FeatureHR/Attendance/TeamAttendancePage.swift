import CoreNetwork
import DesignSystem
import Observation
import SwiftUI

@MainActor
@Observable
final class TeamAttendanceModel {
    static let filters: [AttendanceState] = [.present, .late, .absent, .leave, .notStarted]

    let context: HRFeatureContext
    let team = LiveLoad<TeamDay>()
    private(set) var day: String
    var search = ""
    /// Nil shows everyone.
    var filter: AttendanceState?

    private let now: () -> Date

    init(context: HRFeatureContext, now: @escaping () -> Date = Date.init) {
        self.context = context
        self.now = now
        day = WorkplaceTime.day(of: now())
    }

    var canGoForward: Bool {
        day < WorkplaceTime.day(of: now())
    }

    var members: [TeamMemberDay] {
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return (team.value?.members ?? []).filter { member in
            (filter == nil || member.state == filter)
                && (text.isEmpty || member.name.localizedStandardContains(text))
        }
    }

    func load(fresh: Bool = false) async {
        let wanted = day
        let problem = await team.load(fresh: fresh) { [context] in
            await context.api.teamAttendance(context.scope, day: wanted)
        }
        if let problem, [.signedOut, .denied, .updateRequired].contains(problem.kind) {
            context.report(problem)
        }
    }

    func move(_ delta: Int) async {
        guard delta < 0 || canGoForward, let next = WorkplaceTime.day(day, adding: delta) else { return }
        day = next
        await load(fresh: true)
    }
}

struct TeamAttendancePage: View {
    @State private var model: TeamAttendanceModel

    init(context: HRFeatureContext) {
        _model = State(initialValue: TeamAttendanceModel(context: context))
    }

    private var copy: AttendanceCopy {
        AttendanceCopy(language: model.context.language)
    }

    var body: some View {
        List {
            Section {
                PeriodStepper(
                    title: copy.day(model.day), previous: copy("team.previous"), next: copy("team.next"),
                    canNext: model.canGoForward, identifier: "team-attendance-day"
                ) { delta in
                    Task { await model.move(delta) }
                }
            }
            RecordRows(load: model.team, language: copy.language, retry: reload) { value in
                summary(value)
                people(value)
            }
        }
        .searchable(text: $model.search, prompt: copy("team.search"))
        .task { await model.load() }
        .refreshable { await model.load() }
    }

    private func reload() async {
        await model.load()
    }

    private func summary(_ value: TeamDay) -> some View {
        Section(copy("summary.title")) {
            LabeledContent(copy("summary.total"), value: copy.number(value.total))
            LabeledContent(copy("summary.present"), value: copy.number(value.present))
            LabeledContent(copy("summary.late"), value: copy.number(value.late))
            LabeledContent(copy("summary.notStarted"), value: copy.number(value.notStarted))
            LabeledContent(copy("summary.absent"), value: copy.number(value.absent))
            LabeledContent(copy("summary.leave"), value: copy.number(value.leave))
        }
    }

    private func people(_ value: TeamDay) -> some View {
        Section(copy("team.people")) {
            Picker(selection: $model.filter) {
                Text(copy("team.filterAll")).tag(AttendanceState?.none)
                ForEach(TeamAttendanceModel.filters, id: \.self) { state in
                    Text(copy.state(state)).tag(AttendanceState?.some(state))
                }
            } label: {
                Text(copy("team.filter"))
            }
            .accessibilityIdentifier("team-attendance-filter")
            if model.members.isEmpty {
                Text(copy(value.members.isEmpty ? "team.empty" : "team.noMatch"))
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityIdentifier("team-attendance-empty")
            }
            ForEach(model.members) { TeamMemberRow(member: $0, copy: copy) }
        }
    }
}

struct TeamMemberRow: View {
    let member: TeamMemberDay
    let copy: AttendanceCopy

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(member.name)
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)
            Text(copy.state(member.state))
                .font(Font.five.secondary.weight(.semibold))
                .foregroundStyle(Color.five.ink)
            if member.checkInAt != nil || member.checkOutAt != nil {
                Text("\(copy("day.checkIn")): \(copy.time(member.checkInAt))")
                Text("\(copy("day.checkOut")): \(copy.time(member.checkOutAt))")
            }
            if let place = member.placeName {
                Text(place)
            }
        }
        .font(Font.five.secondary)
        .foregroundStyle(Color.five.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("team-attendance-row")
    }
}
