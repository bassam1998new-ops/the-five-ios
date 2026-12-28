import CoreNetwork
import Foundation
import Observation

/// The staff directory: one question at a time, read in pages.
@MainActor
@Observable
public final class PeopleModel {
    public static let maximumPage = 100

    public let context: HRFeatureContext
    let dossier: PersonDossierAdmission?
    public private(set) var directory = LiveLoad<PeoplePage>()
    public var query = PeopleQuery()
    /// The server's answer on adding, false until it says so.
    private(set) var canAdd = false
    /// Kept here, so an addition whose answer is unknown survives closing the sheet.
    private(set) var adding: PersonFormModel?
    /// Empty until read, and then the filter is offered.
    private(set) var departments: [String] = []
    public private(set) var isLoadingMore = false
    public private(set) var moreProblem: APIProblem?
    let pageSize: Int
    private var loaded: PeopleQuery?
    private var consumed = 0
    private var reachedEnd = false
    @ObservationIgnored private var directoryTicket = UUID()
    @ObservationIgnored private var moreTicket: UUID?
    @ObservationIgnored private var people: [UUID: PersonModel] = [:]

    public init(context: HRFeatureContext, pageSize: Int = 50, dossier: PersonDossierAdmission? = nil) {
        self.context = context
        self.dossier = dossier
        self.pageSize = min(max(pageSize, 1), Self.maximumPage)
        context.onRetirement { [weak self] in self?.retireDirectory() }
    }

    private func retireDirectory() {
        directoryTicket = UUID()
        moreTicket = nil
        directory = LiveLoad()
        departments = []
        canAdd = false
        adding = nil
        people = [:]
        isLoadingMore = false
        reachedEnd = true
        consumed = 0
        moreProblem = nil
    }

    /// The chosen department stays listed even when nobody is left in it.
    var departmentChoices: [String] {
        guard let chosen = query.department, !departments.contains(chosen) else { return departments }
        return departments + [chosen]
    }

    /// A failed read keeps what was there; the list itself says what is wrong.
    public func loadDepartments() async {
        guard context.isCurrent() else { departments = []; return }
        let result = await context.managementAPI.departments(context.scope)
        guard context.isCurrent() else { departments = []; return }
        switch result {
        case let .success(found): departments = found
        case let .failure(problem):
            if [.denied, .signedOut, .notAvailable].contains(problem.kind) {
                departments = []
            }
            context.reportManagementProblem(problem)
        }
    }

    public func loadOptions() async {
        guard context.isCurrent() else { canAdd = false; return }
        let result = await context.managementAPI.peopleOptions(context.scope)
        guard context.isCurrent() else { canAdd = false; return }
        switch result {
        case let .success(options): canAdd = options.canAdd
        case let .failure(problem):
            canAdd = false
            // A refusal only means the person may not add; the directory stays.
            if problem.kind != .denied {
                context.noteEmployeeProblem(problem)
            }
        }
    }

    public func beginAdding() {
        guard context.isCurrent(), canAdd, adding?.isLocked != true else { return }
        adding = PersonFormModel(
            context: context, stillCurrent: { [weak self] in self?.canAdd == true },
            onSaved: { [weak self] in
                await self?.load()
                await self?.loadDepartments()
            }
        )
    }

    public var isFiltered: Bool {
        query != PeopleQuery()
    }

    public var hasMore: Bool {
        guard let page = directory.value else { return false }
        return context.isCurrent() && !reachedEnd && consumed < page.total
    }

    /// Waits for the person to stop typing before asking for new search text.
    public func queryChanged(debounce: Duration = .milliseconds(350)) async {
        if let loaded, loaded.search != query.search, debounce > .zero {
            try? await Task.sleep(for: debounce)
        }
        guard !Task.isCancelled else { return }
        await load()
    }

    /// Reads again from the first row, keeping as many rows as one request allows.
    public func load() async {
        let current = UUID()
        directoryTicket = current
        moreTicket = nil
        isLoadingMore = false
        guard context.isCurrent() else {
            _ = await directory.load(fresh: true) { .failure(APIProblem(.denied)) }
            return
        }
        let query = query
        let fresh = loaded.map { $0 != query } ?? false
        let shown = fresh ? 0 : directory.value?.items.count ?? 0
        let limit = min(max(shown, pageSize), Self.maximumPage)
        loaded = query
        moreProblem = nil
        let problem = await directory.load(fresh: fresh) {
            let answer = await context.managementAPI.people(context.scope, query, limit: limit, offset: 0)
            return context.isCurrent() ? answer : .failure(APIProblem(.denied))
        }
        guard directoryTicket == current, context.isCurrent() else { return }
        if problem == nil, let page = directory.value {
            consumed = page.items.count
            reachedEnd = page.items.isEmpty || consumed >= page.total
        } else if directory.value == nil {
            consumed = 0
            reachedEnd = true
        }
        context.reportManagementProblem(problem)
    }

    public func loadMore() async {
        guard context.isCurrent(), !isLoadingMore, !directory.isLoading, directory.problem == nil,
              hasMore, let page = directory.value, let asked = loaded, asked == query else { return }
        let current = UUID()
        let originalRead = directoryTicket
        let offset = consumed
        moreTicket = current
        isLoadingMore = true
        moreProblem = nil
        let result = await context.managementAPI.people(context.scope, asked, limit: pageSize, offset: offset)
        guard moreTicket == current, directoryTicket == originalRead else { return }
        moreTicket = nil
        isLoadingMore = false
        guard context.isCurrent(), asked == loaded, asked == query, directory.value == page else { return }
        switch result {
        case let .success(next):
            consumed = offset + next.items.count
            let known = Set(page.items.map(\.id))
            let added = next.items.filter { !known.contains($0.id) }
            // Offset advances by consumed server rows, not displayed unique rows. Never invent a total.
            let combined = page.items + added
            reachedEnd = next.items.isEmpty || consumed >= next.total
            guard combined.count <= next.total else {
                reachedEnd = true
                moreProblem = .init(.conflict)
                return
            }
            directory.replace(PeoplePage(items: combined, total: next.total))
            if reachedEnd, combined.count < next.total { moreProblem = .init(.conflict) }
        case let .failure(problem):
            if [.denied, .signedOut, .updateRequired].contains(problem.kind) {
                _ = await directory.load(fresh: true) { .failure(problem) }
                reachedEnd = true
            }
            context.reportManagementProblem(problem)
            moreProblem = problem
        }
    }

    /// One model per record, so an unconfirmed change survives leaving its page.
    public func person(_ id: UUID) -> PersonModel {
        if let model = people[id] {
            return model
        }
        let model = PersonModel(context: context, id: id, dossier: dossier) { [weak self] in
            // Only a directory that has been read needs reading again.
            guard self?.directory.value != nil else { return }
            await self?.load()
            await self?.loadDepartments()
        }
        people[id] = model
        return model
    }
}
