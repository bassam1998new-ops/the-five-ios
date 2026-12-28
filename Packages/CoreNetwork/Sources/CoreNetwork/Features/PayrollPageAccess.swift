import CoreAuth
import Foundation

/// A lifetime fence for existing payroll operations. It adds no salary, approval or payment grant.
public struct PayrollPageAccess: Sendable {
    fileprivate let api: LiveAPI
    fileprivate let scope: SessionScope

    public func hub() async -> Result<PayrollHub, APIProblem> {
        await api.payrollHub(scope)
    }

    public func runs(status: PayrollStatus?, page: Int, limit: Int) async -> Result<PayrollRunsPage, APIProblem> {
        await api.payrollRuns(scope, status: status, page: page, limit: limit)
    }

    public func run(id: UUID) async -> Result<PayrollRunDetail, APIProblem> {
        await api.payrollRun(scope, id: id)
    }

    public func delivery(id: UUID) async -> Result<PayrollDelivery, APIProblem> {
        await api.payrollDelivery(scope, id: id)
    }

    public func employees(page: Int, limit: Int) async -> Result<PayrollEmployeesPage, APIProblem> {
        await api.payrollEmployees(scope, page: page, limit: limit)
    }

    public func settings() async -> Result<PayrollSettings, APIProblem> {
        await api.payrollSettings(scope)
    }

    public func people(limit: Int, offset: Int) async -> Result<PeoplePage, APIProblem> {
        await api.people(scope, PeopleQuery(), limit: limit, offset: offset)
    }

    public func payItems(_ subject: PayItemSubject) async -> Result<PayrollPayItems, APIProblem> {
        await api.payItems(scope, subject)
    }

    public func create(key: UUID, period: String, currency: String) async -> Result<PayrollRunReceipt, APIProblem> {
        await api.createPayrollRun(scope, key: key, period: period, currency: currency)
    }

    public func updateSettings(key: UUID, _ change: PayrollSettingsChange) async -> Result<Bool, APIProblem> {
        await api.updatePayrollSettings(scope, key: key, change)
    }

    public func action(
        key: UUID, id: UUID, _ action: PayrollAction, calculation: Int?
    ) async -> Result<PayrollActionReceipt, APIProblem> {
        await api.performPayrollAction(scope, key: key, id: id, action, calculation: calculation)
    }

    public func calculate(key: UUID, id: UUID) async -> Result<Int?, APIProblem> {
        await api.calculatePayrollRun(scope, key: key, id: id)
    }

    public func reopen(key: UUID, id: UUID) async -> Result<Int?, APIProblem> {
        await api.reopenPayrollRun(scope, key: key, id: id)
    }

    public func changePayItem(key: UUID, _ intent: PayItemIntent) async -> Result<Int, APIProblem> {
        await api.changePayItem(scope, key: key, intent)
    }

    /// Fence the existing export by the original reviewed run through credential preparation.
    public func csv(
        id: UUID, whileCurrent: @escaping @MainActor @Sendable () -> Bool
    ) async -> Result<Data, APIProblem> {
        await api.locallyAdmitted(whileCurrent).payrollCSV(scope, id: id)
    }

    public func scopeIsCurrent() async -> Bool {
        await api.reportChartsScopeIsCurrent(scope)
    }
}

public extension LiveAPI {
    func payrollPageAccess(
        _ scope: SessionScope, whileAdmitted: @escaping @MainActor @Sendable () -> Bool
    ) -> PayrollPageAccess {
        PayrollPageAccess(api: locallyAdmitted(whileAdmitted), scope: scope)
    }
}
