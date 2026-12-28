import CoreNetwork
import DesignSystem
import SwiftUI

struct ShiftsPage: View {
    let model: ShiftsModel
    @State private var opened: WorkShift?
    @State private var recovering: ShiftTemplateModel?
    @State private var showsRecovery = false

    private var copy: AttendanceCopy {
        AttendanceCopy(language: model.context.language)
    }

    var body: some View {
        List {
            if let id = model.templates.waitingShift {
                Button(copy("template.checkOriginal")) {
                    recovering = model.templates.model(id: id, context: model.context)
                    showsRecovery = true
                }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("shift-template-recover")
            }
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
        .sheet(isPresented: $showsRecovery) {
            if let recovering {
                ShiftTemplateEditor(model: recovering, copy: copy, saved: model.saved) { showsRecovery = false }
            }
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
    @State private var template: ShiftTemplateModel?
    @State private var showsTemplate = false

    private var copy: AttendanceCopy {
        AttendanceCopy(language: model.context.language)
    }

    var body: some View {
        List {
            if model.context.can(.management(.attendance)), model.context.has(.attendanceTeam) {
                Section {
                    Button {
                        template = model.templates.model(id: shift.id, context: model.context)
                        showsTemplate = true
                    } label: {
                        Label(
                            copy(model.templates.waitingShift == shift.id ? "template.checkOriginal" : "template.edit"),
                            systemImage: "pencil"
                        )
                        .frame(minHeight: CGFloat.five.minTapTarget)
                    }
                    .disabled(model.change.waitsForAnswer || model.templates.waitingShift
                        .map { $0 != shift.id } == true)
                    .accessibilityIdentifier("shift-template-edit")
                }
            }
            Section {
                Button(copy("schedule.preview")) {
                    showsPreview = true
                    if let change = model.selected {
                        Task { await model.change.makePreview(change) }
                    }
                }
                .font(Font.five.button)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .disabled(model.templates
                    .waitingShift != nil || (model.selected == nil && !model.change.waitsForAnswer))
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
        .navigationTitle(model.shifts.value?.first(where: { $0.id == shift.id })?.name ?? shift.name)
        .task { await reload() }
        .refreshable { await reload() }
        .sheet(isPresented: $showsTemplate) {
            if let template {
                ShiftTemplateEditor(model: template, copy: copy, saved: model.saved) { showsTemplate = false }
            }
        }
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
        .disabled(model.templates.waitingShift != nil)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .accessibilityIdentifier("shift-person-row")
    }
}
