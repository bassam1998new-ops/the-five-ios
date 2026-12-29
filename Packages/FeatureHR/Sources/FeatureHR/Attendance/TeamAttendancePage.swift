import CoreNetwork
import DesignSystem
import SwiftUI

struct TeamAttendancePage: View {
    @State private var model: TeamAttendanceModel
    @State private var opened: OpenedPerson?

    private struct OpenedPerson: Hashable {
        let person: TeamPerson
        let day: String?
    }

    @State private var schedule: Schedule?

    private enum Schedule: Hashable {
        case shifts, week
    }

    init(context: HRFeatureContext, templates: ShiftTemplateStore? = nil) {
        _model = State(initialValue: TeamAttendanceModel(context: context, templates: templates))
    }

    private var copy: AttendanceCopy {
        AttendanceCopy(language: model.context.language)
    }

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            attendanceList(evaluatedForCairoDate: WorkplaceTime.day(of: timeline.date))
        }
        .task(id: model.tab) { await model.load() }
        .navigationDestination(item: $opened) { opened in
            PersonMonthPage(
                context: model.context, person: opened.person,
                month: opened.day.map { String($0.prefix(7)) } ?? model.thisMonth,
                initialDay: opened.day, latestMonth: model.thisMonth
            )
        }
        .navigationDestination(item: $schedule) { page in
            switch page {
            case .shifts: ShiftsPage(model: model.shifts)
            case .week: WorkingDaysPage(model: model.week)
            }
        }
    }

    private func attendanceList(evaluatedForCairoDate: String) -> some View {
        List {
            Section {
                Picker(copy("team.view"), selection: $model.tab) {
                    Text(copy("team.view.day")).tag(TeamAttendanceModel.Tab.day)
                    Text(copy("team.view.people")).tag(TeamAttendanceModel.Tab.people)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("team-attendance-view")
            }
            Section {
                link("shifts.title", symbol: "clock.arrow.2.circlepath", .shifts, id: "team-shifts")
                link("week.title", symbol: "calendar", .week, id: "team-week")
            }
            switch model.tab {
            case .day:
                TeamDaySections(model: model, copy: copy, evaluatedForCairoDate: evaluatedForCairoDate) {
                    opened = OpenedPerson(person: $0, day: model.day)
                }
            case .people:
                TeamPeopleSection(model: model, copy: copy) { opened = OpenedPerson(person: $0, day: nil) }
            }
        }
        .fiveBoardList()
        .searchable(text: $model.search, prompt: copy("team.search"))
        .refreshable { await model.load() }
    }

    private func link(_ title: String, symbol: String, _ page: Schedule, id: String) -> some View {
        Button {
            schedule = page
        } label: {
            FiveRecordRow(copy(title), leading: .symbol(symbol), showsChevron: true)
        }
        .accessibilityIdentifier(id)
    }
}

struct TeamDaySections: View {
    @Bindable var model: TeamAttendanceModel
    let copy: AttendanceCopy
    let evaluatedForCairoDate: String
    let open: (TeamPerson) -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Section {
            PeriodStepper(
                title: copy.day(model.day), previous: copy("team.previous"), next: copy("team.next"),
                canNext: model.canGoForward, identifier: "team-attendance-day"
            ) { delta in
                Task { await model.move(delta) }
            }
        }
        RecordRows(load: model.sheet, language: copy.language, retry: reload) { sheet in
            if sheet.evaluatedForCairoDate == evaluatedForCairoDate {
                numbers(sheet.numbers)
                people(sheet)
            } else {
                Text(copy("team.selectedUnavailable"))
                Button(LiveCopy.retry(copy.language)) { Task { await reload() } }
            }
        }
    }

    private func reload() async {
        await model.load()
    }

    private func numbers(_ value: TeamDayNumbers?) -> some View {
        Section(copy("summary.title")) {
            if let value {
                LazyVGrid(
                    columns: Array(
                        repeating: GridItem(.flexible(), spacing: CGFloat.five.space8),
                        count: textSize.isAccessibilitySize ? 1 : 2
                    ),
                    spacing: CGFloat.five.space8
                ) {
                    FiveMetricTile(copy("summary.present"), value: copy.number(value.present))
                    FiveMetricTile(copy("summary.late"), value: copy.number(value.late))
                    FiveMetricTile(copy("summary.absent"), value: copy.number(value.absent))
                    FiveMetricTile(copy("summary.leave"), value: copy.number(value.onLeave))
                    FiveMetricTile(copy("summary.pending"), value: copy.number(value.pending))
                        .accessibilityIdentifier("team-attendance-pending")
                }
            } else {
                Text(copy("team.numbersUnknown"))
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityIdentifier("team-attendance-numbers-unknown")
            }
        }
    }

    private func people(_ sheet: TeamDaySheet) -> some View {
        Section(copy("team.people")) {
            Picker(selection: $model.filter) {
                Text(copy("team.filterAll")).tag(TeamDayState?.none)
                ForEach(TeamAttendanceModel.filters, id: \.self) { state in
                    Text(copy.state(state)).tag(TeamDayState?.some(state))
                }
            } label: {
                Text(copy("team.filter"))
            }
            .accessibilityIdentifier("team-attendance-filter")
            if model.rows.isEmpty {
                FiveEmptyRow(systemName: "clock", text: copy(sheet.people.isEmpty ? "team.empty" : "team.noMatch"))
                    .accessibilityIdentifier("team-attendance-empty")
            }
            ForEach(model.rows) { row in
                Button {
                    open(TeamPerson(id: row.id, name: row.name))
                } label: {
                    TeamDayRowView(row: row, copy: copy, showsChevron: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("team-attendance-row")
            }
        }
    }
}

struct TeamPeopleSection: View {
    let model: TeamAttendanceModel
    let copy: AttendanceCopy
    let open: (TeamPerson) -> Void

    var body: some View {
        Section(copy("team.people")) {
            RecordRows(load: model.roster, language: copy.language, retry: reload) { all in
                if model.people.isEmpty {
                    Text(copy(all.isEmpty ? "team.empty" : "team.noMatch"))
                        .foregroundStyle(Color.five.inkSecondary)
                }
                ForEach(model.people) { person in
                    Button {
                        open(person)
                    } label: {
                        FiveRecordRow(
                            person.name, subtitle: person.position,
                            leading: .initials(ManagementRecordPresentation.initials(person.name)),
                            showsChevron: true
                        )
                    }
                    .accessibilityIdentifier("team-person-row")
                }
            }
        }
    }

    private func reload() async {
        await model.load()
    }
}
