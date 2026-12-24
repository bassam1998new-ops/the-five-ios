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
            copy: copy, save: model.save, close: close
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
            if let key = model.errorKey {
                Text(copy(key))
                    .foregroundStyle(Color.five.destructive)
                    .accessibilityIdentifier("task-form-error")
            }
        }
    }

    /// A priority this version does not know is kept as it is until the person picks another.
    private var choices: [TaskPriority] {
        let current = model.task?.priority
        return TaskPriority.known + (current.map { TaskPriority.known.contains($0) ? [] : [$0] } ?? [])
    }

    private var due: some View {
        Section {
            Toggle(copy("field.due"), isOn: $model.hasDue)
                .disabled(model.keepsDue)
                .accessibilityIdentifier("task-form-due")
            if model.hasDue {
                WorkDatePicker(
                    label: copy("field.date"), date: $model.day, language: copy.language, identifier: "task-form-date"
                )
                Toggle(copy("field.hasTime"), isOn: $model.hasTime)
                    .disabled(model.keepsTime)
                    .accessibilityIdentifier("task-form-has-time")
                if model.hasTime {
                    WorkDatePicker(
                        label: copy("field.time"), date: $model.time, components: .hourAndMinute,
                        language: copy.language, identifier: "task-form-time"
                    )
                }
            }
        } footer: {
            Text(copy("cairo") + (model.keepsDue ? " " + copy("due.locked") : ""))
        }
    }
}
