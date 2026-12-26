import CoreContracts
import CoreNetwork
import DesignSystem
import Observation
import SwiftUI

@MainActor
@Observable
final class PayrollEmployeesModel {
    let context: HRFeatureContext
    let employees = LiveLoad<PayrollEmployeesPage>()
    /// Employee id to name, from the People list. Empty without that access.
    private(set) var names: [UUID: String] = [:]
    private(set) var moreProblem: APIProblem?
    private(set) var isLoadingMore = false
    private let pageSize: Int

    init(context: HRFeatureContext, pageSize: Int = 50) {
        self.context = context
        self.pageSize = pageSize
    }

    var canName: Bool {
        context.can(.management(.people))
    }

    func load() async {
        moreProblem = nil
        let problem = await employees.load {
            await context.api.payrollEmployees(context.scope, page: 1, limit: pageSize)
        }
        await note(problem)
        await resolveNames()
    }

    func loadMore() async {
        guard let shown = employees.value, shown.hasMore, !isLoadingMore, !employees.isLoading else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let result = await context.api.payrollEmployees(context.scope, page: shown.page + 1, limit: pageSize)
        guard employees.value == shown else { return }
        switch result {
        case let .success(next):
            let known = Set(shown.items.map(\.id))
            employees.replace(PayrollEmployeesPage(
                items: shown.items + next.items.filter { !known.contains($0.id) },
                page: next.page, hasMore: next.hasMore
            ))
            moreProblem = nil
            await resolveNames()
        case let .failure(problem):
            moreProblem = problem
            await note(problem)
        }
    }

    /// The pay list carries ids only. A name that cannot be read stays unnamed; it is never guessed.
    private func resolveNames() async {
        guard canName else { return }
        var missing = Set((employees.value?.items ?? []).map(\.employeeID)).subtracting(names.keys)
        var offset = 0
        while !missing.isEmpty, offset < 1000, employees.value != nil {
            let result = await context.api.people(context.scope, PeopleQuery(), limit: 100, offset: offset)
            guard case let .success(page) = result, !page.items.isEmpty else { return }
            for person in page.items where missing.remove(person.id) != nil {
                names[person.id] = person.name
            }
            offset += page.items.count
            if offset >= page.total {
                return
            }
        }
    }

    private func note(_ problem: APIProblem?) async {
        guard context.payrollProblem(problem), let problem else { return }
        PayrollSession.of(context).retire()
        names = [:]
        await employees.load(fresh: true) { .failure(problem) }
    }
}

struct PayrollEmployeesListPage: View {
    @State private var model: PayrollEmployeesModel

    init(context: HRFeatureContext) {
        _model = State(initialValue: PayrollEmployeesModel(context: context))
    }

    private var copy: PayrollCopy {
        PayrollCopy(language: model.context.language)
    }

    var body: some View {
        List {
            if model.employees.value == nil || model.employees.problem != nil {
                LiveStateView(model.employees, language: copy.language, retry: { await model.load() }, content: { _ in
                    EmptyView()
                })
            }
            if let page = model.employees.value {
                if !model.canName {
                    EmployeeNote(text: copy("employees.noNames"))
                }
                if page.items.isEmpty {
                    EmployeeNote(text: copy("employees.empty"))
                }
                ForEach(page.items) { employee in
                    row(employee)
                }
                if let problem = model.moreProblem {
                    EmployeeNote(text: problem.message ?? LiveCopy.title(problem, language: copy.language))
                }
                if page.hasMore {
                    Button(copy("runs.more")) { Task { await model.loadMore() } }
                        .disabled(model.isLoadingMore)
                        .frame(minHeight: CGFloat.five.minTapTarget)
                }
            }
        }
        .modifier(PayrollPrivacyToolbar(copy: copy))
        .task { await model.load() }
        .refreshable { await model.load() }
        .accessibilityIdentifier("payroll-employees")
    }

    private func row(_ employee: PayrollEmployee) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(model.names[employee.employeeID] ?? copy("name.unknown"))
                .font(Font.five.rowTitle)
                .foregroundStyle(Color.five.ink)
            AmountRow(
                label: copy("employees.salary"), amount: employee.baseSalary, currency: employee.currency,
                copy: copy.amounts
            )
            FinanceFact(label: copy("person.method"), value: copy.method(employee.method))
            Text(state(employee))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("payroll-employee")
    }

    private func state(_ employee: PayrollEmployee) -> String {
        let setup = switch employee.confirmed {
        case true?: copy("employees.confirmed")
        case false?: copy("employees.pending")
        case nil: copy("employees.unknownState")
        }
        return employee.active ? setup : "\(setup) · \(copy("employees.inactive"))"
    }
}
