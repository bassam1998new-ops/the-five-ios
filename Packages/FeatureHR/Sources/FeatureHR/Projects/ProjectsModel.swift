import CoreNetwork
import Foundation
import Observation

@MainActor
@Observable
final class ProjectsModel {
    let context: HRFeatureContext
    let list = LiveLoad<ProjectList>()
    /// Nil shows every status.
    var filter: ProjectStatus?
    var search = ""
    @ObservationIgnored private var loadedFilter: ProjectStatus??

    init(context: HRFeatureContext) {
        self.context = context
    }

    var rows: [Project] {
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return (list.value?.projects ?? []).filter { text.isEmpty || $0.name.localizedStandardContains(text) }
    }

    func load() async {
        let status = filter
        // Another filter is another question: the old rows would be wrong under it.
        let fresh = loadedFilter.map { $0 != status } ?? false
        loadedFilter = status
        await context.noteEmployeeProblem(
            list.load(fresh: fresh) { [context] in await context.api.projects(context.scope, status: status) }
        )
    }
}

@MainActor
@Observable
final class ProjectDetailModel {
    let context: HRFeatureContext
    let id: UUID
    let detail = LiveLoad<ProjectDetail>()
    let write = OnceWrite()
    let removal: SafeWrite<UUID, UUID>
    private(set) var names: [UUID: String] = [:]
    private(set) var isArchived = false
    private let listChanged: @MainActor () async -> Void

    init(context: HRFeatureContext, id: UUID, listChanged: @escaping @MainActor () async -> Void) {
        self.context = context
        self.id = id
        self.listChanged = listChanged
        removal = SafeWrite { member, key in
            await context.api.removeProjectMember(context.scope, key: key, project: id, member: member)
        }
    }

    func load() async {
        guard !isArchived else { return }
        await context.noteEmployeeProblem(
            detail.load { [context, id] in await context.api.project(context.scope, id: id) }
        )
        let needsNames = detail.value?.members.isEmpty == false || detail.value?.canChangeMembers == true
        if needsNames, names.isEmpty {
            names = await context.peopleNames()
        }
    }

    private func reload() async {
        await load()
        await listChanged()
    }

    func setStatus(_ status: ProjectStatus) async {
        guard let project = detail.value?.project, project.status != status else { return }
        let fields = ProjectFields(
            name: project.name, status: status, startDay: project.startDay, dueDay: project.dueDay
        )
        await write.run(context, reload: reload) { [context] in
            await context.api.updateProject(context.scope, id: project.id, stamp: project.stamp, fields)
        }
    }

    func archive() async {
        guard let project = detail.value?.project else { return }
        // A confirmed archive leaves nothing to read here, so only the list is loaded again.
        let done: UUID? = await write.run(context, reload: {}, { [context] in
            await context.api.archiveProject(context.scope, id: project.id, stamp: project.stamp)
        })
        if done != nil {
            isArchived = true
            await listChanged()
        } else if write.phase != .idle {
            await reload()
        }
    }

    func remove(_ member: ProjectMember) async {
        guard detail.value?.canChangeMembers == true else { return }
        await removal.send(member.id)
        if removal.isSaved {
            await load()
        } else if case let .refused(problem) = removal.phase {
            context.noteEmployeeProblem(problem)
            await load()
        }
    }

    /// The people who can still be put on the project, by name.
    func memberForm() -> ProjectMemberFormModel {
        removal.clear()
        let members = Set(detail.value?.members.map(\.employeeID) ?? [])
        let choices = names.filter { !members.contains($0.key) }
            .sorted { $0.value.localizedStandardCompare($1.value) == .orderedAscending }
            .map { (id: $0.key, name: $0.value) }
        return ProjectMemberFormModel(context: context, project: id, choices: choices, reload: load)
    }

    func form() -> ProjectFormModel {
        write.clear()
        return ProjectFormModel(context: context, project: detail.value?.project, reload: reload)
    }
}

@MainActor
@Observable
final class ProjectFormModel: Identifiable {
    let context: HRFeatureContext
    /// Nil adds a new project.
    let project: Project?
    let write = OnceWrite()
    var name = ""
    var status = ProjectStatus.active
    var hasStart = false
    var hasDue = false
    var start = Date()
    var due = Date()
    private(set) var errorKey: String?
    private let reload: @MainActor () async -> Void

    init(context: HRFeatureContext, project: Project?, reload: @escaping @MainActor () async -> Void) {
        self.context = context
        self.project = project
        self.reload = reload
        guard let project else { return }
        name = project.name
        status = project.status
        if let date = project.startDay.flatMap(WorkplaceTime.noon(of:)) {
            (hasStart, start) = (true, date)
        }
        if let date = project.dueDay.flatMap(WorkplaceTime.noon(of:)) {
            (hasDue, due) = (true, date)
        }
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var fields: ProjectFields? {
        guard (1 ... 200).contains(trimmedName.utf16.count), !datesReversed else { return nil }
        return ProjectFields(
            name: trimmedName, status: status, startDay: hasStart ? WorkplaceTime.day(of: start) : nil,
            dueDay: hasDue ? WorkplaceTime.day(of: due) : nil
        )
    }

    private var datesReversed: Bool {
        hasStart && hasDue && WorkplaceTime.day(of: due) < WorkplaceTime.day(of: start)
    }

    func save() async -> Bool {
        guard let fields else {
            errorKey = datesReversed ? "error.dates" : "error.name"
            return false
        }
        errorKey = nil
        let saved: UUID? = await write.run(context, reload: reload) { [context, project] in
            if let project {
                await context.api.updateProject(context.scope, id: project.id, stamp: project.stamp, fields)
            } else {
                await context.api.createProject(context.scope, fields)
            }
        }
        return saved != nil
    }
}
