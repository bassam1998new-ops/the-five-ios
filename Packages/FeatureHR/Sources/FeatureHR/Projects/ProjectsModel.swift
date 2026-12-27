import CoreNetwork
import Foundation
import Observation

@MainActor
@Observable
final class ProjectsModel {
    let context: HRFeatureContext
    private(set) var list = LiveLoad<ProjectList>()
    let write = OnceWrite()
    /// Nil shows every status.
    var filter: ProjectStatus?
    var search = ""
    @ObservationIgnored private var loadedFilter: ProjectStatus??

    init(context: HRFeatureContext) {
        self.context = context
        _ = context.onRetirement { [weak self] in self?.list = LiveLoad() }
    }

    var rows: [Project] {
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return (list.value?.projects ?? []).filter { text.isEmpty || $0.name.localizedStandardContains(text) }
    }

    func load() async {
        guard context.isCurrent() else { list = LiveLoad(); return }
        let status = filter
        // Another filter is another question: the old rows would be wrong under it.
        let fresh = loadedFilter.map { $0 != status } ?? false
        loadedFilter = status
        await context.noteWorkProblem(
            list
                .load(fresh: fresh) { [context] in
                    await context.currentWorkAPI.projects(context.scope, status: status)
                }
        )
    }
}

@MainActor
@Observable
final class ProjectDetailModel {
    let context: HRFeatureContext
    let id: UUID
    private(set) var detail = LiveLoad<ProjectDetail>()
    let write: OnceWrite
    let removal: SafeWrite<UUID, UUID>
    private(set) var names: [UUID: String] = [:]
    private(set) var isArchived = false
    private var pendingMember: ProjectMemberFormModel?
    private let listChanged: @MainActor () async -> Void

    init(
        context: HRFeatureContext, id: UUID, write: OnceWrite = OnceWrite(),
        listChanged: @escaping @MainActor () async -> Void
    ) {
        self.context = context
        self.id = id
        self.write = write
        self.listChanged = listChanged
        removal = SafeWrite { member, key in
            await context.currentWorkAPI.removeProjectMember(context.scope, key: key, project: id, member: member)
        }
        _ = context.onRetirement { [weak self] in self?.retire() }
    }

    private func retire() {
        detail.retire()
        detail = LiveLoad()
        names = [:]
        removal.retire()
        pendingMember?.write.retire()
        pendingMember = nil
    }

    var hasPendingMember: Bool {
        pendingMember?.write.isSending == true || pendingMember?.write.unconfirmedDraft != nil
    }

    func load() async {
        guard context.isCurrent(), !isArchived else { return }
        await context.noteWorkProblem(
            detail.load { [context, id] in await context.currentWorkAPI.project(context.scope, id: id) }
        )
        guard context.isCurrent(), detail.problem == nil, let value = detail.value else {
            names = [:]
            return
        }
        if !value.members.isEmpty || value.canChangeMembers {
            let found = await context.peopleNames()
            if context.isCurrent(), detail.value == value { names = found }
        } else { names = [:] }
    }

    private func reload() async {
        await load()
        await listChanged()
    }

    func setStatus(_ status: ProjectStatus) async {
        guard context.isCurrent(), detail.value?.canManage == true, detail.problem == nil, !detail.isLoading,
              let project = detail.value?.project, project.status != status else { return }
        let fields = ProjectFields(
            name: project.name, status: status, startDay: project.startDay, dueDay: project.dueDay
        )
        await write.runReviewed(context, reload: reload) { [context] key in
            await context.currentWorkAPI.updateProject(
                context.scope,
                key: key,
                id: project.id,
                stamp: project.stamp,
                fields
            )
        }
    }

    func archive() async {
        guard context.isCurrent(), detail.value?.canManage == true, detail.problem == nil,
              !detail.isLoading, let project = detail.value?.project else { return }
        // A confirmed archive leaves nothing to read here, so only the list is loaded again.
        let done: UUID? = await write.runReviewed(context, reload: reload) { [context] key in
            await context.currentWorkAPI.archiveProject(context.scope, key: key, id: project.id, stamp: project.stamp)
        }
        if done != nil {
            isArchived = true
            await listChanged()
        } else if write.phase != .idle {
            await reload()
        }
    }

    func remove(_ member: ProjectMember) async {
        guard context.isCurrent(), !write.isLocked, !hasPendingMember, detail.value?.canChangeMembers == true,
              detail.value?.members.contains(member) == true, !detail.isLoading, detail.problem == nil else { return }
        await removal.send(member.id)
        if removal.isSaved {
            await load()
        } else if case let .refused(problem) = removal.phase {
            context.noteWorkProblem(problem)
            await load()
        }
    }

    /// The people who can still be put on the project, by name.
    func memberForm() -> ProjectMemberFormModel {
        if hasPendingMember, let pendingMember { return pendingMember }
        removal.clear()
        let members = Set(detail.value?.members.map(\.employeeID) ?? [])
        let choices = names.filter { !members.contains($0.key) }
            .sorted { $0.value.localizedStandardCompare($1.value) == .orderedAscending }
            .map { (id: $0.key, name: $0.value) }
        let form = ProjectMemberFormModel(context: context, project: id, choices: choices, reload: load)
        pendingMember = form
        return form
    }

    func form() -> ProjectFormModel {
        write.clear()
        return ProjectFormModel(context: context, project: detail.value?.project, write: write, reload: reload)
    }
}

@MainActor
@Observable
final class ProjectFormModel: Identifiable {
    let context: HRFeatureContext
    /// Nil adds a new project.
    let project: Project?
    let write: OnceWrite
    var name = ""
    var status = ProjectStatus.active
    var hasStart = false
    var hasDue = false
    var start = Date()
    var due = Date()
    private(set) var errorKey: String?
    private let reload: @MainActor () async -> Void

    init(
        context: HRFeatureContext, project: Project?, write: OnceWrite = OnceWrite(),
        reload: @escaping @MainActor () async -> Void
    ) {
        self.context = context
        self.project = project
        self.write = write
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
        guard context.isCurrent(), !write.savedEarlier else { return false }
        guard let fields else {
            errorKey = datesReversed ? "error.dates" : "error.name"
            return false
        }
        errorKey = nil
        let saved: UUID? = await write.runReviewed(context, reload: reload) { [context, project] key in
            if let project {
                await context.currentWorkAPI.updateProject(
                    context.scope,
                    key: key,
                    id: project.id,
                    stamp: project.stamp,
                    fields
                )
            } else {
                await context.currentWorkAPI.createProject(context.scope, key: key, fields)
            }
        }
        return saved != nil
    }
}
