import CoreNetwork
import DesignSystem
import SwiftUI

struct ShiftsPage: View {
    let model: ShiftsModel
    @State private var opened: WorkShift?

    private var copy: AttendanceCopy {
        AttendanceCopy(language: model.context.language)
    }

    var body: some View {
        List {
            RecordRows(load: model.shifts, language: copy.language, retry: model.load) { shifts in
                if shifts.isEmpty {
                    Text(copy("shifts.empty"))
                        .foregroundStyle(Color.five.inkSecondary)
                }
                ForEach(shifts) { shift in
                    Button {
                        opened = shift
                    } label: {
                        row(shift)
                    }
                    .accessibilityIdentifier("shift-row")
                }
            }
        }
        .navigationTitle(copy("shifts.title"))
        .task { await model.load() }
        .refreshable { await model.load() }
        .navigationDestination(item: $opened) { shift in
            ShiftPeoplePage(model: model, shift: shift)
        }
    }

    private func row(_ shift: WorkShift) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(shift.name)
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)
            if let start = shift.start, let end = shift.end {
                Text("\(copy.wallClock(start)) - \(copy.wallClock(end))")
            }
            Text(shift.days.map { copy("week.\($0.rawValue)") }.joined(separator: copy("week.separator")))
            Text("\(copy("shifts.assigned")): \(copy.number(shift.assigned))")
        }
        .font(Font.five.secondary)
        .foregroundStyle(Color.five.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Pick who works the shift, then look at what that would do.
struct ShiftPeoplePage: View {
    let model: ShiftsModel
    let shift: WorkShift
    @State private var showsPreview = false

    private var copy: AttendanceCopy {
        AttendanceCopy(language: model.context.language)
    }

    var body: some View {
        List {
            Section {
                Button(copy("schedule.preview")) {
                    showsPreview = true
                    if let change = model.selected {
                        Task { await model.change.makePreview(change) }
                    }
                }
                .font(Font.five.button)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .disabled(model.selected == nil && !model.change.waitsForAnswer)
                .accessibilityIdentifier("shift-preview")
                Text("\(copy("shifts.picked")): \(copy.number(model.picked.count))")
                    .foregroundStyle(Color.five.inkSecondary)
                if model.picked.count > ShiftsModel.limit {
                    Text(copy("shifts.tooMany"))
                        .foregroundStyle(Color.five.destructive)
                }
            }
            Section(copy("team.people")) {
                RecordRows(load: model.people, language: copy.language, retry: reload) { people in
                    if people.isEmpty {
                        Text(copy("team.empty"))
                            .foregroundStyle(Color.five.inkSecondary)
                    }
                    ForEach(people) { row($0) }
                }
            }
        }
        .navigationTitle(shift.name)
        .task { await reload() }
        .refreshable { await reload() }
        .sheet(isPresented: $showsPreview) {
            SchedulePreviewSheet(model: model.change, copy: copy, saved: model.saved) { showsPreview = false }
                .environment(\.layoutDirection, copy.language.layoutDirection)
        }
    }

    private func reload() async {
        await model.open(shift.id)
    }

    private func row(_ person: ShiftPerson) -> some View {
        let isPicked = model.picked.contains(person.id)
        return Button {
            model.toggle(person.id)
        } label: {
            HStack(spacing: CGFloat.five.space8) {
                Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                    Text(person.name)
                        .foregroundStyle(Color.five.ink)
                    if person.assigned {
                        Text(copy("shifts.onThisShift"))
                            .font(Font.five.secondary)
                            .foregroundStyle(Color.five.inkSecondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: CGFloat.five.minTapTarget)
        }
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .accessibilityIdentifier("shift-person-row")
    }
}
