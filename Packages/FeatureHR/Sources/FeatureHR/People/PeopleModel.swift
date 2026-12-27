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
    public let directory = LiveLoad<PeoplePage>()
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
    @ObservationIgnored private var people: [UUID: PersonModel] = [:]

    public init(context: HRFeatureContext, pageSize: Int = 50, dossier: PersonDossierAdmission? = nil) {
        self.context = context
        self.dossier = dossier
        self.pageSize = pageSize
    }

    /// The chosen department stays listed even when nobody is left in it.
    var departmentChoices: [String] {
        guard let chosen = query.department, !departments.contains(chosen) else { return departments }
        return departments + [chosen]
    }

    /// A failed read keeps what was there; the list itself says what is wrong.
    public func loadDepartments() async {
        switch await context.api.departments(context.scope) {
        case let .success(found): departments = found
        case let .failure(problem):
            if [.denied, .signedOut, .notAvailable].contains(problem.kind) {
                departments = []
            }
            context.noteEmployeeProblem(problem)
        }
    }

    public func loadOptions() async {
        switch await context.api.peopleOptions(context.scope) {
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
        guard canAdd, adding?.isLocked != true else { return }
        adding = PersonFormModel(context: context) { [weak self] in
            await self?.load()
            await self?.loadDepartments()
        }
    }

    public var isFiltered: Bool {
        query != PeopleQuery()
    }

    public var hasMore: Bool {
        guard let page = directory.value else { return false }
        return page.items.count < page.total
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
        let query = query
        let fresh = loaded.map { $0 != query } ?? false
        let shown = fresh ? 0 : directory.value?.items.count ?? 0
        let limit = min(max(shown, pageSize), Self.maximumPage)
        loaded = query
        moreProblem = nil
        await context.noteEmployeeProblem(
            directory.load(fresh: fresh) { await context.api.people(context.scope, query, limit: limit, offset: 0) }
        )
    }

    public func loadMore() async {
        guard !isLoadingMore, hasMore, let page = directory.value, let asked = loaded else { return }
        isLoadingMore = true
        moreProblem = nil
        let result = await context.api.people(context.scope, asked, limit: pageSize, offset: page.items.count)
        isLoadingMore = false
        // A newer question or refresh makes this page meaningless.
        guard asked == loaded, directory.value == page else { return }
        switch result {
        case let .success(next):
            let known = Set(page.items.map(\.id))
            let added = next.items.filter { !known.contains($0.id) }
            // Nothing new means the list moved under us; stop asking for more.
            let total = added.isEmpty ? page.items.count : next.total
            directory.replace(PeoplePage(items: page.items + added, total: total))
        case let .failure(problem):
            context.noteEmployeeProblem(problem)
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
