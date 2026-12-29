import CoreAuth
import Foundation

/// The existing Business feature operations, fenced through the original signed-in scope.
/// This is only a local lifetime constraint; the server remains responsible for every grant.
public struct BusinessPageAccess: Sendable {
    fileprivate let api: LiveAPI
    fileprivate let scope: SessionScope

    public func companySettings() async -> Result<CompanySettings, APIProblem> {
        await api.companySettings(scope)
    }

    public func updateCompanySettings(key: UUID, _ change: CompanyChange) async -> Result<String, APIProblem> {
        await api.updateCompanySettings(scope, key: key, change)
    }

    public func auditTrail(filter: AuditFilter, offset: Int = 0) async -> Result<AuditPage, APIProblem> {
        await api.auditTrail(scope, filter: filter, offset: offset)
    }

    public func reports() async -> Result<[ReportEntry], APIProblem> {
        await api.reports(scope)
    }

    public func reportCharts(
        includePaidPayroll: Bool, includeHiringExportPolicy: Bool = false
    ) async -> Result<ReportCharts, APIProblem> {
        await api.reportCharts(
            scope, includePaidPayroll: includePaidPayroll, includeHiringExportPolicy: includeHiringExportPolicy
        )
    }

    public func supportTickets(offset: Int) async -> Result<SupportTicketPage, APIProblem> {
        await api.supportTickets(scope, offset: offset)
    }

    public func supportThread(id: UUID) async -> Result<SupportThread, APIProblem> {
        await api.supportThread(scope, id: id)
    }

    public func createSupportTicket(key: UUID, _ request: SupportRequest) async -> Result<UUID, APIProblem> {
        await api.createSupportTicket(scope, key: key, request)
    }

    public func replyToSupport(key: UUID, id: UUID, text: String) async -> Result<UUID, APIProblem> {
        await api.replyToSupport(scope, key: key, id: id, text: text)
    }

    public func scopeIsCurrent() async -> Bool {
        await api.reportChartsScopeIsCurrent(scope)
    }
}

public extension LiveAPI {
    func businessPageAccess(
        _ scope: SessionScope, whileAdmitted: @escaping @MainActor @Sendable () -> Bool
    ) -> BusinessPageAccess {
        BusinessPageAccess(api: locallyAdmitted(whileAdmitted), scope: scope)
    }
}
