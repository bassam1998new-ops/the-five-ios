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
    private(set) var open = LiveLoad<[WorkTask]>()
    private(set) var done = LiveLoad<[WorkTask]>()
    private(set) var nextOffset: Int?
    private(set) var moreProblem: APIProblem?
    private(set) var isLoadingMore = false
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var loadedStatus: TaskListStatus?
    @ObservationIgnored private weak var openedLinks: TaskLinksModel?
    let write = OnceWrite()
    var view = TasksView.myDay
    /// Someone who may see everyone's tasks still starts with their own.
    var mineOnly = true
    private let now: () -> Date

    init(context: HRFeatureContext, now: @escaping () -> Date = Date.init) {
        self.context = context
        self.now = now
        _ = context.onRetirement { [weak self] in self?.retire() }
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

    private var status: TaskListStatus { view == .done ? .done : .open }

    func load() async {
        retireLinks()
        let asked = status
        let target = list
        let ticket = UUID()
        generation = ticket
        loadedStatus = asked
        nextOffset = nil
        moreProblem = nil
        isLoadingMore = false
        guard context.isCurrent() else { retire(); return }
        await context.noteWorkProblem(target.load(fresh: true) { [context] in
            let result = await context.currentWorkAPI.taskPage(context.scope, asked)
            guard generation == ticket, target === list, context.isCurrent(), !Task.isCancelled else {
                return .failure(APIProblem(.unreachable))
            }
            return result.map { page in
                nextOffset = page.nextOffset
                return page.tasks
            }
        })
    }

    func more() async {
        guard context.isCurrent(), loadedStatus == status, !isLoadingMore, !list.isLoading,
              let offset = nextOffset, let previous = list.value else { return }
        let ticket = generation
        let target = list
        isLoadingMore = true
        moreProblem = nil
        let result = await context.currentWorkAPI.taskPage(context.scope, status, offset: offset)
        guard generation == ticket else { return }
        isLoadingMore = false
        guard loadedStatus == status, target === list, context.isCurrent(), !Task.isCancelled else { return }
        switch result {
        case let .success(page):
            var rows = previous
            for task in page.tasks {
                if let index = rows.firstIndex(where: { $0.id == task.id }) {
                    rows[index] = task
                } else {
                    rows.append(task)
                }
            }
            nextOffset = page.nextOffset
            target.replace(rows)
            if let openedLinks, !openedLinks.isCurrent { retireLinks() }
        case let .failure(problem):
            if problem.removesAccess {
                retire()
                list.retire(problem)
            }
            moreProblem = problem
            context.noteWorkProblem(problem)
        }
    }

    func retire() {
        retireLinks()
        generation = UUID()
        loadedStatus = nil
        open.retire()
        done.retire()
        open = LiveLoad()
        done = LiveLoad()
        nextOffset = nil
        isLoadingMore = false
        moreProblem = nil
        write.retireReviewed()
    }

    func form(for task: WorkTask?) -> TaskFormModel? {
        guard context.isCurrent(), !write.isLocked else { return nil }
        if let task, !sections.contains(where: { $0.tasks.contains(task) }) || list.problem != nil || list.isLoading {
            return nil
        }
        retireLinks()
        write.clear()
        let links = task.map { selected in
            TaskLinksModel(context: context, task: selected) { [weak self] in
                guard let self else { return false }
                return sections.contains(where: { $0.tasks.contains(selected) }) && list.problem == nil && !list
                    .isLoading
            }
        }
        openedLinks = links
        return TaskFormModel(context: context, task: task, write: write, links: links, reload: load)
    }

    private func retireLinks() {
        openedLinks?.retire()
        openedLinks = nil
    }

    func toggle(_ task: WorkTask) async {
        guard context.isCurrent(), list.value?.contains(task) == true, list.problem == nil,
              !list.isLoading else { return }
        await write.runReviewed(context, reload: load) { [context] key in
            await context.currentWorkAPI.setTaskDone(
                context.scope,
                key: key,
                id: task.id,
                version: task.version,
                done: !task.isDone
            )
        }
    }

    func archive(_ task: WorkTask) async {
        guard context.isCurrent(), list.value?.contains(task) == true, list.problem == nil,
              !list.isLoading else { return }
        let submit: @MainActor (UUID) async -> Result<UUID, APIProblem> = { [context] key in
            await context.currentWorkAPI.archiveTask(context.scope, key: key, id: task.id)
        }
        await write.runReviewed(
            context, reload: load, retryReview: { [context] in
                await Self.reviewArchive(task, context: context)
            }, submit
        )
    }

    /// This DELETE has no expected version. The original exact caller-visible row must still
    /// be present before retrying its key. A missing record proves neither a receipt nor a safe resend.
    private static func reviewArchive(
        _ original: WorkTask, context: HRFeatureContext
    ) async -> Result<Bool, APIProblem> {
        var offset = 0
        let status: TaskListStatus = original.isDone ? .done : .open
        for _ in 0 ..< 10 {
            guard context.isCurrent(), !Task.isCancelled else { return .failure(APIProblem(.signedOut)) }
            let result = await context.currentWorkAPI.taskPage(context.scope, status, offset: offset)
            guard context.isCurrent(), !Task.isCancelled else { return .failure(APIProblem(.signedOut)) }
            switch result {
            case let .success(page):
                if let row = page.tasks.first(where: { $0.id == original.id }) {
                    return .success(row == original)
                }
                guard let next = page.nextOffset else { return .success(false) }
                offset = next
            case let .failure(problem):
                return .failure(problem)
            }
        }
        return .failure(APIProblem(.unreachable))
    }
}
