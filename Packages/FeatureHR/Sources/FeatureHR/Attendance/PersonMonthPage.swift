import CoreNetwork
import DesignSystem
import SwiftUI

struct PersonMonthPage: View {
    @State private var model: PersonMonthModel

    init(
        context: HRFeatureContext, person: TeamPerson, month: String, initialDay: String? = nil,
        latestMonth: String? = nil
    ) {
        _model = State(initialValue: PersonMonthModel(context: context, person: person, month: month,
                                                      initialDay: initialDay, latestMonth: latestMonth))
    }

    private var copy: AttendanceCopy {
        AttendanceCopy(language: model.context.language)
    }

    var body: some View {
        List {
            Section {
                PeriodStepper(
                    title: copy.month(model.shownMonth), previous: copy("month.previous"), next: copy("month.next"),
                    canNext: model.canGoForward, identifier: "team-person-month"
                ) { delta in
                    Task { await model.move(delta) }
                }
            }
            SelectedTeamDaySection(model: model.selectedDay, copy: copy)
            RecordRows(load: model.month, language: copy.language, retry: reload) { value in
                if let minutes = value.workedMinutes {
                    Section {
                        FiveMetricTile(copy("summary.worked"), value: copy.duration(minutes: minutes), symbol: "clock")
                    }
                }
                days(value.days)
            }
        }
        .fiveBoardList()
        .navigationTitle(model.person.name)
        .task { await model.load() }
        .refreshable { await reload() }
    }

    private func reload() async {
        await model.load()
        await model.selectedDay.load()
    }

    private func days(_ days: [PersonMonthDay]) -> some View {
        Section(copy("month.days")) {
            if days.isEmpty {
                Text(copy("month.empty"))
                    .foregroundStyle(Color.five.inkSecondary)
            }
            ForEach(days) { day in
                Button { model.selectedDay.select(day.day) } label: {
                    VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                        Text(copy.day(day.day))
                            .font(Font.five.headline)
                            .foregroundStyle(Color.five.ink)
                        TeamReadings(
                            state: day.state, firstIn: day.firstIn, lastOut: day.lastOut,
                            lateMinutes: day.lateMinutes, copy: copy
                        )
                    }
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("team-person-day-row")
            }
        }
    }
}
