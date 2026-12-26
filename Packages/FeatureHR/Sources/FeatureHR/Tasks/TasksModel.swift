import CoreNetwork
import Foundation
import Observation

enum TasksView: String, CaseIterable {
    case myDay, open, done
}

enum TaskGroup: String, CaseIterable {
    case overdue, today, upcoming, nodate, done

    static func of(_ task: WorkTask, today: String) -> TaskGroup {
        if task.isDone {
            return .done
        }
        guard let day = task.dueDay else { return .nodate }
        if day < today {
            return .overdue
        }
        return day == today ? .today : .upcoming
    }
}

struct TaskSection: Identifiable {
    let group: TaskGroup
    let tasks: [WorkTask]

    var id: TaskGroup {
        group
    }
}

@MainActor
@Observable
final class TasksModel {
    let context: HRFeatureContext
    let open = LiveLoad<[WorkTask]>()
    let done = LiveLoad<[WorkTask]>()
    let write = OnceWrite()
    var view = TasksView.myDay
    /// Someone who may see everyone's tasks still starts with their own.
    var mineOnly = true
    private let now: () -> Date

    init(context: HRFeatureContext, now: @escaping () -> Date = Date.init) {
        self.context = context
        self.now = now
    }

    var list: LiveLoad<[WorkTask]> {
        view == .done ? done : open
    }

    var today: String {
        WorkplaceTime.day(of: now())
    }

    private var myID: UUID? {
        UUID(uuidString: context.scope.userID)
    }

    var hasOthers: Bool {
        (list.value ?? []).contains { $0.ownerID != myID }
    }

    var sections: [TaskSection] {
        let today = today
        let rows = (list.value ?? []).filter { !mineOnly || $0.ownerID == myID }
        let grouped = Dictionary(grouping: rows) { TaskGroup.of($0, today: today) }
        let shown: [TaskGroup] = view == .myDay ? [.overdue, .today] : TaskGroup.allCases
        return shown.compactMap { group in
            guard let tasks = grouped[group], !tasks.isEmpty else { return nil }
            return TaskSection(group: group, tasks: tasks.sorted(by: Self.order))
        }
    }

    private static func order(_ first: WorkTask, _ second: WorkTask) -> Bool {
        if let one = first.doneAt, let two = second.doneAt {
            return one > two
        }
        let one = (first.dueDay ?? "9999", first.dueTime ?? "99:99", first.title)
        let two = (second.dueDay ?? "9999", second.dueTime ?? "99:99", second.title)
        return one < two
    }

    func load() async {
        let status: TaskListStatus = view == .done ? .done : .open
        let target = list
        await context.noteEmployeeProblem(
            target.load { [context] in await context.api.tasks(context.scope, status) }
        )
    }

    func toggle(_ task: WorkTask) async {
        await write.run(context, reload: load) { [context] in
            await context.api.setTaskDone(context.scope, id: task.id, version: task.version, done: !task.isDone)
        }
    }

    func archive(_ task: WorkTask) async {
        await write.run(context, reload: load) { [context] in
            await context.api.archiveTask(context.scope, id: task.id)
        }
    }
}
