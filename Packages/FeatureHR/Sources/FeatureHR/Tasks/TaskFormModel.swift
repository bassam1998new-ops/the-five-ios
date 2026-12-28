import CoreNetwork
import Foundation
import Observation

@MainActor
@Observable
final class TaskFormModel: Identifiable {
    let context: HRFeatureContext
    /// Nil adds a new task.
    let task: WorkTask?
    /// The task keeps its own zone; a new one is read at the workplace.
    let zone: TimeZone
    let write: OnceWrite
    let links: TaskLinksModel?
    var title = ""
    var notes = ""
    var priority = TaskPriority.normal
    var hasDue = false
    var hasTime = false
    var day = Date()
    var time = Date()
    private(set) var errorKey: String?
    private let reload: @MainActor () async -> Void

    init(
        context: HRFeatureContext,
        task: WorkTask?,
        write: OnceWrite = OnceWrite(), links: TaskLinksModel? = nil,
        reload: @escaping @MainActor () async -> Void
    ) {
        self.context = context
        self.write = write
        self.links = links
        self.task = task
        zone = WorkplaceTime.zone(named: task?.dueZone)
        self.reload = reload
        guard let task else { return }
        title = task.title
        notes = task.notes ?? ""
        priority = task.priority
        if let due = task.dueDay, let noon = WorkplaceTime.instant(day: due, clock: "12:00", in: zone) {
            hasDue = true
            day = noon
            if let clock = task.dueTime, let instant = WorkplaceTime.instant(day: due, clock: clock, in: zone) {
                hasTime = true
                time = instant
            }
        }
    }

    var fields: TaskFields? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1 ... 200).contains(title.utf16.count), notes.utf16.count <= 2000 else { return nil }
        let due = hasDue ? WorkplaceTime.day(of: day, in: zone) : nil
        let clock = hasDue && hasTime ? WorkplaceTime.clock(of: time, in: zone) : nil
        if let due, let clock, WorkplaceTime.instant(day: due, clock: clock, in: zone) == nil {
            return nil
        }
        return TaskFields(
            title: title, notes: notes, priority: priority, dueDay: due, dueTime: clock, dueZone: task?.dueZone
        )
    }

    private var invalidKey: String {
        let count = title.trimmingCharacters(in: .whitespacesAndNewlines).utf16.count
        if !(1 ... 200).contains(count) {
            return "error.title"
        }
        return notes.utf16.count > 2000 ? "error.notes" : "error.time"
    }

    func save() async -> Bool {
        guard context.isCurrent(), !write.savedEarlier else { return false }
        guard let fields else {
            errorKey = invalidKey
            return false
        }
        errorKey = nil
        let saved: UUID? = await write.runReviewed(context, reload: reload) { [context, task, links] key in
            links?.retire()
            if let task {
                return await context.currentWorkAPI.updateTask(
                    context.scope,
                    key: key,
                    id: task.id,
                    version: task.version,
                    fields
                )
            } else {
                return await context.currentWorkAPI.createTask(context.scope, key: key, fields)
            }
        }
        return saved != nil
    }
}
