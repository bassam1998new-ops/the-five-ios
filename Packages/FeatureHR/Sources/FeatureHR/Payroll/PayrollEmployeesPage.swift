import CoreContracts
import CoreNetwork
import DesignSystem
import Foundation
import Observation
import SwiftUI

enum PayrollRosterFilter: String, CaseIterable, Hashable {
    case all, review, excluded, inactive, unknown

    func includes(_ profile: PayrollEmployee) -> Bool {
        switch self {
        case .all: true
        case .review: [.pending, .needsReview].contains(profile.enrollment)
        case .excluded: profile.enrollment == .excluded
        case .inactive: !profile.active
        case .unknown: profile.enrollment == .unknown
        }
    }
}

/// A page locator, not a new permission or an invented single-profile endpoint.
struct PayrollProfileSelection: Identifiable, Hashable {
    let id: UUID
    let employeeID: UUID
    let page: Int
}

/// Read-only projection. The detail does not retain any salary or bank value.
struct PayrollProfileSummary: Sendable {
    let id: UUID
    let employeeID: UUID
    let enrollment: PayrollEnrollment
    let active: Bool
    let method: PayslipPaymentMethod
    let calculation: PayrollProfileCalculation
    let effectiveFrom: String?
    let updatedAt: Date
    let name: String?

    init(profile: PayrollEmployee, name: String?) {
        id = profile.id
        employeeID = profile.employeeID
        enrollment = profile.enrollment
        active = profile.active
        method = profile.method
        calculation = profile.calculation
        effectiveFrom = profile.effectiveFrom
        updatedAt = profile.updatedAt
        self.name = name
    }
}

@MainActor
@Observable
final class PayrollEmployeesModel {
    let context: HRFeatureContext
    let employees = LiveLoad<PayrollEmployeesPage>()
    @ObservationIgnored private let session: PayrollSession
    /// Employee id to name, from the authorized People list only.
    private(set) var names: [UUID: String] = [:]
    private(set) var moreProblem: APIProblem?
    private(set) var isLoadingMore = false
    private(set) var namesUnavailable = false
    var search = ""
    var filter = PayrollRosterFilter.all
    private let pageSize: Int
    @ObservationIgnored private var ticket = UUID()
    @ObservationIgnored private var profilePages: [UUID: Int] = [:]

    init(context: HRFeatureContext, pageSize: Int = 50) {
        self.context = context
        self.pageSize = pageSize
        session = PayrollSession.of(context)
        session.follow { [weak self] in self?.retireDisplay() }
    }

    var canName: Bool {
        session.isCurrent && context.can(.management(.people))
    }

    var shown: [PayrollEmployee] {
        guard session.isCurrent, context.has(.payroll) else { return [] }
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return (employees.value?.items ?? []).filter { profile in
            filter.includes(profile) &&
                (query.isEmpty || names[profile.employeeID]?.localizedStandardContains(query) == true)
        }
    }

    func selection(for profile: PayrollEmployee) -> PayrollProfileSelection? {
        guard session.isCurrent, context.has(.payroll) else { return nil }
        return profilePages[profile.id].map { .init(id: profile.id, employeeID: profile.employeeID, page: $0) }
    }

    func load() async {
        guard session.isCurrent, context.has(.payroll) else { return }
        let current = UUID()
        ticket = current
        names = [:]
        profilePages = [:]
        moreProblem = nil
        namesUnavailable = false
        isLoadingMore = false
        let problem = await employees.load(fresh: true) {
            await session.read.employees(page: 1, limit: pageSize)
        }
        guard session.isCurrent, context.has(.payroll), ticket == current, !Task.isCancelled else { return }
        await note(problem)
        for profile in employees.value?.items ?? [] { profilePages[profile.id] = 1 }
        await resolveNames(ticket: current)
    }

    func loadMore() async {
        guard session.isCurrent, context.has(.payroll), let shown = employees.value, shown.hasMore, moreProblem == nil,
              !isLoadingMore, !employees.isLoading else { return }
        let current = ticket
        isLoadingMore = true
        defer { if ticket == current { isLoadingMore = false } }
        let result = await session.read.employees(page: shown.page + 1, limit: pageSize)
        guard session.isCurrent, context.has(.payroll), ticket == current,
              employees.value == shown, !Task.isCancelled else { return }
        switch result {
        case let .success(next):
            let known = Set(shown.items.map(\.id))
            // The service sorts by updated date, and the roster may move between reads. Do not
            // silently drop overlapping rows or call a changing paginated result complete.
            guard known.isDisjoint(with: next.items.map(\.id)),
                  shown.total == nil || next.total == nil || shown.total == next.total,
                  !next.items.isEmpty
            else {
                moreProblem = APIProblem(.conflict)
                return
            }
            for profile in next.items { profilePages[profile.id] = next.page }
            employees.replace(PayrollEmployeesPage(
                items: shown.items + next.items, page: next.page, hasMore: next.hasMore,
                total: next.total
            ))
            await resolveNames(ticket: current)
        case let .failure(problem):
            moreProblem = problem
            await note(problem)
        }
    }

    /// Opens only the exact selected profile and employee; a moved or deleted row asks for a new
    /// roster read. A stale selection never opens whichever profile now occupies its page.
    func readProfile(_ selection: PayrollProfileSelection) async -> Result<PayrollProfileSummary, APIProblem> {
        guard session.isCurrent, context.has(.payroll), context.space == .management,
              context.can(.management(.payrollEmployees))
        else {
            return .failure(APIProblem(.denied))
        }
        guard profilePages[selection.id] == selection.page,
              employees.value?.items.contains(where: {
                  $0.id == selection.id && $0.employeeID == selection.employeeID
              }) == true else { return .failure(APIProblem(.notFound)) }
        let current = ticket
        let result = await session.read.employees(page: selection.page, limit: pageSize)
        guard session.isCurrent, context.has(.payroll), ticket == current, !Task.isCancelled
        else { return .failure(APIProblem(.notAvailable)) }
        switch result {
        case let .failure(problem):
            await note(problem)
            return .failure(problem)
        case let .success(page):
            guard let profile = page.items.first(where: {
                $0.id == selection.id && $0.employeeID == selection.employeeID
            }) else { return .failure(APIProblem(.notFound)) }
            var name: String?
            if canName {
                switch await lookupNames([profile.employeeID]) {
                case let .success(found): name = found[profile.employeeID]
                case let .failure(problem):
                    guard session.isCurrent, context.has(.payroll), ticket == current, !Task.isCancelled
                    else { return .failure(APIProblem(.notAvailable)) }
                    if [.signedOut, .updateRequired].contains(problem.kind) {
                        await note(problem)
                        return .failure(problem)
                    }
                    // A separate People denial never substitutes an old name.
                    names = [:]
                    namesUnavailable = true
                }
            }
            guard session.isCurrent, context.has(.payroll), ticket == current, !Task.isCancelled
            else { return .failure(APIProblem(.notAvailable)) }
            return .success(PayrollProfileSummary(profile: profile, name: name))
        }
    }

    private func resolveNames(ticket current: UUID) async {
        guard canName else { return }
        let ids = Set((employees.value?.items ?? []).map(\.employeeID))
        let result = await lookupNames(ids)
        guard session.isCurrent, context.has(.payroll), ticket == current, !Task.isCancelled else { return }
        switch result {
        case let .success(found):
            names = found
            namesUnavailable = found.count != ids.count
        case let .failure(problem):
            names = [:]
            namesUnavailable = true
            if [.signedOut, .updateRequired].contains(problem.kind) { await note(problem) }
        }
    }

    /// Keep only names of the payroll profiles being shown. Never read a full People record for a name.
    private func lookupNames(_ ids: Set<UUID>) async -> Result<[UUID: String], APIProblem> {
        var missing = ids
        var found: [UUID: String] = [:]
        var offset = 0
        while !missing.isEmpty, offset < 1000, !Task.isCancelled {
            guard session.isCurrent, canName else { return .failure(APIProblem(.notAvailable)) }
            switch await session.names.people(limit: 100, offset: offset) {
            case let .failure(problem): return .failure(problem)
            case let .success(page):
                if page.items.isEmpty { return .success(found) }
                for person in page.items where missing.remove(person.id) != nil { found[person.id] = person.name }
                offset += page.items.count
                if offset >= page.total { return .success(found) }
            }
        }
        return .success(found)
    }

    func onRetirement(_ action: @escaping @MainActor () -> Void) {
        session.follow(action)
    }

    private func retireDisplay() {
        ticket = UUID()
        employees.retire(APIProblem(.notAvailable))
        names = [:]
        profilePages = [:]
        isLoadingMore = false
        moreProblem = nil
        namesUnavailable = false
        search = ""
        filter = .all
    }

    private func note(_ problem: APIProblem?) async {
        guard let problem, context.payrollProblem(problem) || [.notFound, .updateRequired].contains(problem.kind)
        else { return }
        session.retire()
        ticket = UUID()
        names = [:]
        profilePages = [:]
        isLoadingMore = false
        moreProblem = nil
        employees.retire(problem)
    }
}

struct PayrollEmployeesListPage: View {
    @State private var model: PayrollEmployeesModel
    @State private var selected: PayrollProfileSelection?

    init(context: HRFeatureContext) {
        _model = State(initialValue: PayrollEmployeesModel(context: context))
    }

    private var copy: PayrollRosterCopy { PayrollRosterCopy(language: model.context.language) }

    var body: some View {
        List {
            if model.employees.value == nil || model.employees.problem != nil {
                LiveStateView(model.employees, language: copy.language, retry: model.load) { _ in
                    EmptyView()
                }
            }
            if let page = model.employees.value {
                filters(page)
                profiles(page)
            }
        }
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .navigationTitle(copy("title"))
        .searchable(text: $model.search, prompt: copy("search"))
        .modifier(PayrollPrivacyToolbar(copy: copy.payroll))
        .task { await model.load() }
        .refreshable { await model.load() }
        .navigationDestination(item: $selected) { selection in
            PayrollProfileSummaryPage(model: model, selection: selection)
        }
        .accessibilityIdentifier("payroll-employees")
    }

    private func filters(_ page: PayrollEmployeesPage) -> some View {
        Section {
            BoardMenuFilter(
                title: copy("filter"), selection: $model.filter, options: PayrollRosterFilter.allCases,
                name: { copy("filter." + $0.rawValue) }, showsTitle: true
            )
            .accessibilityIdentifier("payroll-roster-filter")
            FinanceFact(label: copy("loaded"), value: copy.count(page))
            if page.hasMore || model.namesUnavailable { EmployeeNote(text: copy("partial")) }
            if !model.canName {
                EmployeeNote(text: copy.payroll("employees.noNames"))
            } else if model.namesUnavailable {
                EmployeeNote(text: copy("namesUnavailable"))
            }
        }
    }

    private func profiles(_ page: PayrollEmployeesPage) -> some View {
        Section {
            if page.items.isEmpty {
                EmployeeNote(text: copy.payroll("employees.empty"))
            } else if model.shown.isEmpty {
                EmployeeNote(text: copy("noMatch"))
            }
            ForEach(model.shown) { employee in
                Button {
                    selected = model.selection(for: employee)
                } label: {
                    row(employee)
                }.buttonStyle(.plain).accessibilityIdentifier("payroll-employee")
            }
            if let problem = model.moreProblem {
                EmployeeNote(text: problem.kind == .conflict ? copy("changed") : LiveCopy.title(
                    problem,
                    language: copy.language
                ))
                Button(copy("refresh")) { Task { await model.load() } }
            } else if page.hasMore {
                Button(copy.payroll("runs.more")) { Task { await model.loadMore() } }
                    .disabled(model.isLoadingMore)
                    .frame(minHeight: CGFloat.five.minTapTarget)
            }
        } footer: {
            Text(copy("scope"))
        }
    }

    private func row(_ employee: PayrollEmployee) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            let name = model.names[employee.employeeID]
            FiveRecordRow(
                name ?? copy.payroll("name.unknown"), subtitle: copy.status(employee),
                leading: BoardRecordPresentation.leading(name), showsChevron: true
            )
            AmountRow(label: copy("recordedBase"), amount: employee.baseSalary, currency: employee.currency,
                      copy: copy.payroll.amounts)
            FinanceFact(label: copy.payroll("person.method"), value: copy.payroll.method(employee.method))
        }
        .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
