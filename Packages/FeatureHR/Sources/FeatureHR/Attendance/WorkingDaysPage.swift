import CoreNetwork
import DesignSystem
import SwiftUI

struct WorkingDaysPage: View {
    let model: WorkingDaysModel
    @State private var showsPreview = false

    private var copy: AttendanceCopy {
        AttendanceCopy(language: model.context.language)
    }

    var body: some View {
        List {
            RecordRows(load: model.days, language: copy.language, retry: model.load) { value in
                week
                coming(value.coming)
            }
        }
        .fiveBoardList()
        .navigationTitle(copy("week.title"))
        .task { await model.load() }
        .refreshable { await model.load() }
        .sheet(isPresented: $showsPreview) {
            SchedulePreviewSheet(model: model.change, copy: copy, saved: model.saved) { showsPreview = false }
                .environment(\.layoutDirection, copy.language.layoutDirection)
        }
    }

    private var week: some View {
        Section(copy("week.days")) {
            ForEach(WeekDay.allCases, id: \.self) { day in
                Picker(copy("week.\(day.rawValue)"), selection: binding(day)) {
                    ForEach(WeekDayRule.allCases, id: \.self) { rule in
                        Text(copy("week.rule.\(rule.rawValue)")).tag(rule)
                    }
                }
                .disabled(model.change.waitsForAnswer)
                .accessibilityIdentifier("week-\(day.rawValue)")
            }
            Button(copy("schedule.preview")) {
                showsPreview = true
                if let change = model.edited {
                    Task { await model.change.makePreview(change) }
                }
            }
            .font(Font.five.button)
            .frame(minHeight: CGFloat.five.minTapTarget)
            .disabled(model.edited == nil && !model.change.waitsForAnswer)
            .accessibilityIdentifier("week-preview")
        }
    }

    private func coming(_ days: [WorkdayCount]) -> some View {
        Section(copy("week.coming")) {
            ForEach(days) { day in
                VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                    Text(copy.day(day.day))
                        .font(Font.five.headline)
                    Text("\(copy("week.rule.working")): \(copy.number(day.working))")
                    Text("\(copy("week.rule.off")): \(copy.number(day.off))")
                    Text("\(copy("summary.leave")): \(copy.number(day.onLeave))")
                }
                .font(Font.five.secondary)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func binding(_ day: WeekDay) -> Binding<WeekDayRule> {
        Binding(
            get: { model.week[day] ?? .inherits },
            set: { model.set(day, to: $0) }
        )
    }
}
