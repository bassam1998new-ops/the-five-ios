import CoreNetwork
import DesignSystem
import SwiftUI

struct TaskFormSheet: View {
    @Bindable var model: TaskFormModel
    let copy: WorkCopy
    let close: () -> Void

    var body: some View {
        WorkFormSheet(
            title: copy(model.task == nil ? "add" : "edit"), identifier: "task-form", write: model.write,
            copy: copy, save: model.save, close: close, isAdmitted: model.context.isCurrent()
        ) {
            Section {
                WorkTextField(label: copy("field.title"), text: $model.title, identifier: "task-form-title")
                WorkTextField(
                    label: copy("field.notes"), text: $model.notes, identifier: "task-form-notes", lines: 2 ... 6
                )
                Picker(copy("priority"), selection: $model.priority) {
                    ForEach(choices, id: \.self) { Text(TaskPriorityText.name($0, copy)).tag($0) }
                }
                .accessibilityIdentifier("task-form-priority")
            }
            due
            if let links = model.links {
                TaskLinksSection(model: links, copy: copy)
            }
            if let key = model.errorKey {
                Text(copy(key))
                    .foregroundStyle(Color.five.destructive)
                    .accessibilityIdentifier("task-form-error")
            }
        }
        .task { await model.links?.reload() }
        .onDisappear { model.links?.retire() }
    }

    /// A priority this version does not know is kept as it is until the person picks another.
    private var choices: [TaskPriority] {
        let current = model.task?.priority
        return TaskPriority.known + (current.map { TaskPriority.known.contains($0) ? [] : [$0] } ?? [])
    }

    private var due: some View {
        Section {
            Toggle(copy("field.due"), isOn: $model.hasDue)
                .accessibilityIdentifier("task-form-due")
            if model.hasDue {
                WorkDatePicker(
                    label: copy("field.date"), date: $model.day, language: copy.language, identifier: "task-form-date",
                    zone: model.zone
                )
                Toggle(copy("field.hasTime"), isOn: $model.hasTime)
                    .accessibilityIdentifier("task-form-has-time")
                if model.hasTime {
                    WorkDatePicker(
                        label: copy("field.time"), date: $model.time, components: .hourAndMinute,
                        language: copy.language, identifier: "task-form-time", zone: model.zone
                    )
                }
            }
        } footer: {
            if model.zone.identifier == WorkplaceTime.zone.identifier {
                Text(copy("cairo"))
            } else {
                Text(copy("zone.other", FiveLocalization.isolateLTR(model.zone.identifier)))
            }
        }
    }
}
