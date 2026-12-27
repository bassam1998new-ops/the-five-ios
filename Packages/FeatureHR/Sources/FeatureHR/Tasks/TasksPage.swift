import CoreNetwork
import DesignSystem
import SwiftUI

struct TasksPage: View {
    @State private var model: TasksModel
    @State private var form: TaskFormModel?
    @State private var archiving: WorkTask?

    init(context: HRFeatureContext) {
        _model = State(initialValue: TasksModel(context: context))
    }

    private var copy: WorkCopy {
        WorkCopy(language: model.context.language, table: "Tasks")
    }

    var body: some View {
        List {
            header
            RecordRows(load: model.list, language: copy.language, retry: model.load) { _ in
                if model.sections.isEmpty, model.nextOffset == nil {
                    FiveEmptyRow(systemName: "checklist", text: copy("empty.\(model.view.rawValue)"))
                        .accessibilityIdentifier("tasks-empty")
                }
                ForEach(model.sections) { section in
                    Section(copy("group.\(section.group.rawValue)")) {
                        ForEach(section.tasks) { row($0, overdue: section.group == .overdue) }
                    }
                }
                if model.nextOffset != nil {
                    HiringNote(copy.shared("truncated", copy.number(model.list.value?.count ?? 0)))
                    if let problem = model.moreProblem {
                        LiveProblemView(problem: problem, language: copy.language, retry: model.more)
                    }
                    Button(copy.shared("more")) { Task { await model.more() } }
                        .disabled(model.isLoadingMore)
                        .frame(minHeight: CGFloat.five.minTapTarget)
                        .accessibilityIdentifier("tasks-more")
                }
            }
        }
        .task(id: model.view) { await model.load() }
        .refreshable { await model.load() }
        .sheet(item: $form) { form in
            TaskFormSheet(model: form, copy: copy) { self.form = nil }
        }
        .confirmationDialog(
            copy("archive.title"), isPresented: archiveShown, titleVisibility: .visible, presenting: archiving
        ) { task in
            Button(copy("archive"), role: .destructive) {
                Task { await model.archive(task) }
            }
            .accessibilityIdentifier("tasks-archive-confirm")
        } message: { _ in
            Text(copy("archive.body"))
        }
    }

    private var archiveShown: Binding<Bool> {
        Binding(get: { archiving != nil }, set: {
            if !$0 {
                archiving = nil
            }
        })
    }

    private var header: some View {
        Section {
            Picker(copy("view"), selection: $model.view) {
                ForEach(TasksView.allCases, id: \.self) { Text(copy("view.\($0.rawValue)")).tag($0) }
            }
            .accessibilityIdentifier("tasks-view")
            if model.hasOthers {
                Toggle(copy("mine"), isOn: $model.mineOnly)
                    .accessibilityIdentifier("tasks-mine")
            }
            Button {
                model.write.clear()
                form = TaskFormModel(context: model.context, task: nil, write: model.write, reload: model.load)
            } label: {
                Label(copy("add"), systemImage: "plus")
                    .frame(minHeight: CGFloat.five.minTapTarget)
            }
            .disabled(model.write.isLocked || !model.context.isCurrent())
            .accessibilityIdentifier("tasks-add")
            OnceWriteNotice(write: model.write, language: copy.language)
        }
    }

    private func row(_ task: WorkTask, overdue: Bool) -> some View {
        HStack(alignment: .top, spacing: CGFloat.five.space12) {
            Button {
                Task { await model.toggle(task) }
            } label: {
                Image(systemName: task.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .frame(minWidth: CGFloat.five.minTapTarget, minHeight: CGFloat.five.minTapTarget)
            }
            .disabled(model.write.isLocked)
            .accessibilityLabel(copy(task.isDone ? "reopen" : "complete", task.title))
            .accessibilityIdentifier("tasks-toggle")
            Button {
                model.write.clear()
                form = TaskFormModel(context: model.context, task: task, write: model.write, reload: model.load)
            } label: {
                TaskRow(task: task, overdue: overdue, copy: copy)
            }
            .disabled(model.write.isLocked)
            .accessibilityIdentifier("tasks-row")
        }
        .buttonStyle(.borderless)
        .swipeActions {
            Button(copy("archive"), role: .destructive) { archiving = task }.disabled(model.write.isLocked)
        }
    }
}

struct TaskRow: View {
    let task: WorkTask
    let overdue: Bool
    let copy: WorkCopy

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(task.title)
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)
                .strikethrough(task.isDone)
            if let notes = task.notes {
                Text(notes)
                    .lineLimit(2)
            }
            if let doneAt = task.doneAt {
                Text(copy("done.line", copy.day(of: doneAt)))
            } else if let due {
                Text(copy("due.line", due))
                    .foregroundStyle(overdue ? Color.five.destructive : Color.five.inkSecondary)
            }
            if task.priority != .normal {
                Text("\(copy("priority")): \(TaskPriorityText.name(task.priority, copy))")
            }
        }
        .font(Font.five.secondary)
        .foregroundStyle(Color.five.inkSecondary)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var due: String? {
        guard let day = task.dueDay else { return nil }
        let date = copy.day(day)
        guard let clock = task.dueTime, let instant = WorkplaceTime.instant(day: day, clock: clock) else {
            return date
        }
        let line = "\(date) · \(copy.time(of: instant))"
        // The reading is the task's own; name its zone when that is not the workplace's.
        guard let zone = task.dueZone, zone != WorkplaceTime.zone.identifier else { return line }
        return "\(line) (\(FiveLocalization.isolateLTR(zone)))"
    }
}

enum TaskPriorityText {
    static func name(_ priority: TaskPriority, _ copy: WorkCopy) -> String {
        switch priority {
        case .low: copy("priority.low")
        case .normal: copy("priority.normal")
        case .high: copy("priority.high")
        case .other: copy("priority.other")
        }
    }
}
