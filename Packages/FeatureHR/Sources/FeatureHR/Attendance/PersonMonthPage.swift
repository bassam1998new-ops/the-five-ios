import CoreNetwork
import DesignSystem
import SwiftUI

struct PersonMonthPage: View {
    @State private var model: PersonMonthModel

    init(context: HRFeatureContext, person: TeamPerson, month: String) {
        _model = State(initialValue: PersonMonthModel(context: context, person: person, month: month))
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
            RecordRows(load: model.month, language: copy.language, retry: reload) { value in
                if let minutes = value.workedMinutes {
                    Section {
                        LabeledContent(copy("summary.worked"), value: copy.duration(minutes: minutes))
                    }
                }
                days(value.days)
            }
        }
        .navigationTitle(model.person.name)
        .task { await model.load() }
        .refreshable { await model.load() }
    }

    private func reload() async {
        await model.load()
    }

    private func days(_ days: [PersonMonthDay]) -> some View {
        Section(copy("month.days")) {
            if days.isEmpty {
                Text(copy("month.empty"))
                    .foregroundStyle(Color.five.inkSecondary)
            }
            ForEach(days) { day in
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
                .accessibilityIdentifier("team-person-day-row")
            }
        }
    }
}
