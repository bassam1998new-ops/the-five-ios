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
                    Section {
                        ForEach(section.tasks) { row($0, overdue: section.group == .overdue) }
                    } header: {
                        FiveSectionHeading(copy("group.\(section.group.rawValue)"))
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
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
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
            FiveButton(
                copy("add"), isDisabled: model.write.isLocked || !model.context.isCurrent(), systemName: "plus"
            ) {
                form = model.form(for: nil)
            }
            .accessibilityIdentifier("tasks-add")
            BoardSegments(
                selection: $model.view, options: TasksView.allCases, name: { copy("view.\($0.rawValue)") }
            )
            .accessibilityIdentifier("tasks-view")
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            if model.hasOthers {
                FiveToggle(copy("mine"), isOn: $model.mineOnly)
                    .accessibilityIdentifier("tasks-mine")
            }
            OnceWriteNotice(write: model.write, language: copy.language)
        }
    }

    private func row(_ task: WorkTask, overdue: Bool) -> some View {
        HStack(alignment: .center, spacing: CGFloat.five.space8) {
            Button {
                Task { await model.toggle(task) }
            } label: {
                Image(systemName: task.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Color.five.primaryAction)
                    .frame(minWidth: CGFloat.five.minTapTarget, minHeight: CGFloat.five.minTapTarget)
                    .fiveAnimation(FiveMotion.tabSwitch, value: task.isDone)
            }
            .disabled(model.write.isLocked)
            .accessibilityLabel(copy(task.isDone ? "reopen" : "complete", task.title))
            .accessibilityIdentifier("tasks-toggle")
            Button {
                form = model.form(for: task)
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
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: CGFloat.five.space8) {
                    title
                    priority
                    chevron
                }
                VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                    HStack { title; chevron }
                    priority
                }
            }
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
        }
        .font(Font.five.secondary)
        .foregroundStyle(Color.five.inkSecondary)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var title: some View {
        Text(task.title)
            .font(Font.five.rowTitle)
            .foregroundStyle(Color.five.ink)
            .strikethrough(task.isDone)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var priority: some View {
        if task.priority != .normal {
            FiveStatusBadge(
                kind: task.priority == .high ? .pending : .draft,
                label: TaskPriorityText.name(task.priority, copy)
            )
            .accessibilityLabel("\(copy("priority")): \(TaskPriorityText.name(task.priority, copy))")
        }
    }

    private var chevron: some View {
        Image(systemName: "chevron.forward")
            .font(Font.five.caption.weight(.semibold))
            .foregroundStyle(Color.five.inkSecondary)
            .accessibilityHidden(true)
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
