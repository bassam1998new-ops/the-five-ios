import CoreAuth
import Foundation
import OpenAPIRuntime

public extension LiveAPI {
    func payrollHub(_ scope: SessionScope) async -> Result<PayrollHub, APIProblem> {
        await read(scope) { client in
            let response = try await client.getHrPayrollHub().ok.body.json
            let data = response.data
            guard response.ok, let organization = UUID(uuidString: scope.organizationID),
                  try employeeUUID(data.orgId) == organization else { throw APIProblem(.unreachable) }
            let recentIDs = try data.recentRuns.map { try employeeUUID($0.id) }
            guard Set(recentIDs).count == recentIDs.count else { throw APIProblem(.unreachable) }
            let kpis = data.kpis
            return try PayrollHub(
                currency: payrollCurrency(data.currency), payDay: data.payDay.map(payrollDayOfMonth),
                enrolled: payrollCount(kpis.enrolledEmployees),
                waitingForReview: payrollCount(kpis.pendingReviewCount),
                waitingForApproval: payrollCount(kpis.pendingApprovalCount),
                latestPaidNet: kpis.latestPaidNetMinor.map(payrollAmount),
                activeRun: data.activeRun.map { row in
                    try PayrollRunSummary(
                        row.id, row.period, row.status.rawValue, row.currency, row.itemCount, row.netMinor
                    )
                },
                recent: data.recentRuns.map { row in
                    try PayrollRunSummary(
                        row.id, row.period, row.status.rawValue, row.currency, row.itemCount, row.netMinor
                    )
                }
            )
        }
    }

    func payrollRuns(
        _ scope: SessionScope, status: PayrollStatus?, page: Int, limit: Int = 25
    ) async -> Result<PayrollRunsPage, APIProblem> {
        await read(scope) { client in
            typealias Filter = Operations.listHrPayrollRuns.Input.Query.statusPayload
            let filter = status.flatMap { Filter(rawValue: $0.rawValue) }
            guard (1 ... 10000).contains(page), (1 ... 100).contains(limit) else { throw APIProblem(.invalid) }
            let response = try await client.listHrPayrollRuns(query: .init(status: filter, page: page, limit: limit))
                .ok.body.json
            let data = response.data
            guard response.ok, data.page == page, data.limit == limit, data.items.count <= limit,
                  data.total.map({ $0 >= 0 }) != false, !data.hasMore || !data.items.isEmpty
            else { throw APIProblem(.unreachable) }
            let offset = (page - 1) * limit
            if let total = data.total {
                guard data.items.count <= max(0, total - offset),
                      data.hasMore == (offset + data.items.count < total)
                else { throw APIProblem(.unreachable) }
            }
            let items = try data.items.map { row in
                try PayrollRunSummary(
                    row.id,
                    row.period,
                    row.status.rawValue,
                    row.currency,
                    row.itemCount,
                    row.netMinor
                )
            }
            guard Set(items.map(\.id)).count == items.count,
                  items.allSatisfy({ status == nil || $0.status == status })
            else { throw APIProblem(.unreachable) }
            return PayrollRunsPage(items: items, page: page, hasMore: data.hasMore, total: data.total)
        }
    }

    func payrollRun(_ scope: SessionScope, id: UUID) async -> Result<PayrollRunDetail, APIProblem> {
        await read(scope) { client in
            let response = try await client.getHrPayrollRunDetail(path: .init(id: id.uuidString.lowercased()))
                .ok.body.json
            let data = response.data
            guard response.ok, try employeeUUID(data.id) == id, ServerDate.isMonth(data.period),
                  let status = PayrollStatus(rawValue: data.status.rawValue), data.inputVersion > 0,
                  data.calculationVersion.map({ $0 >= 0 }) != false,
                  data.totals.itemCount == data.items.count
            else { throw APIProblem(.unreachable) }
            let lineIDs = try data.items.map { try employeeUUID($0.id) }
            guard Set(lineIDs).count == lineIDs.count else { throw APIProblem(.unreachable) }
            let totals = data.totals
            return try PayrollRunDetail(
                id: id, period: data.period, status: status, currency: payrollCurrency(data.currency),
                createdBy: data.createdBy.map(employeeUUID), reviewedBy: data.reviewedBy.map(employeeUUID),
                approvedBy: data.approvedBy.map(employeeUUID), reviewedAt: data.reviewedAt.map(employeeInstant),
                approvedAt: data.approvedAt.map(employeeInstant), paidAt: data.paidAt.map(employeeInstant),
                inputVersion: data.inputVersion, calculationVersion: data.calculationVersion,
                calculationState: employeeText(data.calculationState),
                calculatedAt: data.calculatedAt.map(employeeInstant), people: totals.itemCount,
                totals: PayrollAmounts(
                    gross: payrollAmount(totals.grossMinor), incomeTax: payrollAmount(totals.incomeTaxMinor),
                    employeeInsurance: payrollAmount(totals.employeeInsuranceMinor),
                    employerInsurance: payrollAmount(totals.employerInsuranceMinor),
                    martyrsFund: payrollAmount(totals.martyrsFundMinor),
                    totalDeductions: payrollAmount(totals.totalDeductionsMinor), net: payrollAmount(totals.netMinor),
                    employerCost: payrollAmount(totals.employerCostMinor)
                ),
                lines: data.items.map { row in
                    try PayrollLine(
                        id: employeeUUID(row.id), employeeID: employeeUUID(row.employeeId),
                        name: peopleOptional(row.employeeName), code: peopleOptional(row.empCode),
                        jobTitle: peopleOptional(row.jobTitle), branch: peopleOptional(row.branch),
                        method: peopleOptional(row.paymentMethod).map(PayslipPaymentMethod.init(_:)),
                        amounts: PayrollAmounts(
                            gross: payrollAmount(row.grossMinor), incomeTax: payrollAmount(row.incomeTaxMinor),
                            employeeInsurance: payrollAmount(row.employeeInsuranceMinor),
                            employerInsurance: payrollAmount(row.employerInsuranceMinor),
                            martyrsFund: payrollAmount(row.martyrsFundMinor),
                            totalDeductions: payrollAmount(row.totalDeductionsMinor),
                            net: payrollAmount(row.netMinor), employerCost: payrollAmount(row.employerCostMinor)
                        ),
                        note: peopleOptional(row.note)
                    )
                }
            )
        }
    }

    func payrollDelivery(_ scope: SessionScope, id: UUID) async -> Result<PayrollDelivery, APIProblem> {
        await read(scope) { client in
            let response = try await client.getHrPayrollRunDelivery(path: .init(id: id.uuidString.lowercased()))
                .ok.body.json
            let data = response.data
            guard response.ok, try employeeUUID(data.runId) == id, ServerDate.isMonth(data.period) else {
                throw APIProblem(.unreachable)
            }
            let items = try data.items.map { row in
                try PayrollDelivery.Item(
                    id: employeeUUID(row.itemId), employeeID: employeeUUID(row.employeeId),
                    name: peopleOptional(row.employeeName),
                    status: PayrollDeliveryStatus(row.emailStatus), sentAt: row.emailedAt.map(employeeInstant)
                )
            }
            let sent = items.count { [.sent, .delivered].contains($0.status) }
            let failed = items.count { [.failed, .bounced].contains($0.status) }
            let pending = items.count - sent - failed
            guard Set(items.map(\.id)).count == items.count, data.counts.total == items.count,
                  data.counts.sent == sent, data.counts.failed == failed, data.counts.pending == pending
            else { throw APIProblem(.unreachable) }
            return PayrollDelivery(
                runID: id, period: data.period, total: items.count, sent: sent,
                pending: pending, failed: failed, items: items
            )
        }
    }

    func payrollEmployees(
        _ scope: SessionScope, page: Int, limit: Int = 50
    ) async -> Result<PayrollEmployeesPage, APIProblem> {
        await read(scope) { client in
            let response = try await client.listHrPayrollEmployees(query: .init(page: page, limit: limit))
                .ok.body.json
            let data = response.data
            guard response.ok, data.page == page, data.limit == limit, (1 ... 10000).contains(page),
                  (1 ... 100).contains(limit), data.items.count <= limit,
                  data.total.map({ $0 >= 0 }) != false
            else { throw APIProblem(.unreachable) }
            let offset = (page - 1) * limit
            if let total = data.total {
                guard data.items.count <= max(total - offset, 0),
                      data.hasMore == (offset + data.items.count < total)
                else { throw APIProblem(.unreachable) }
            }
            guard !data.hasMore || !data.items.isEmpty else { throw APIProblem(.unreachable) }
            let profiles = try data.items.map { row in
                guard row.effectiveFrom.map(ServerDate.isDay) != false else {
                    throw APIProblem(.unreachable)
                }
                return try PayrollEmployee(
                    id: employeeUUID(row.id), employeeID: employeeUUID(row.employeeId),
                    enrollment: PayrollEnrollment(serverValue: row.enrollmentStatus),
                    active: row.active, baseSalary: payrollAmount(payrollCount(row.baseSalaryMinor)),
                    currency: payrollCurrency(row.currency),
                    method: PayslipPaymentMethod(row.paymentMethod),
                    calculation: PayrollProfileCalculation(serverValue: row.calcMethod),
                    effectiveFrom: row.effectiveFrom, updatedAt: employeeInstant(row.updatedAt)
                )
            }
            guard Set(profiles.map(\.id)).count == profiles.count else { throw APIProblem(.unreachable) }
            return PayrollEmployeesPage(
                items: profiles, page: page, hasMore: data.hasMore, total: data.total
            )
        }
    }

    func payrollSettings(_ scope: SessionScope) async -> Result<PayrollSettings, APIProblem> {
        await read(scope) { client in
            let response = try await client.getHrPayrollSettings().ok.body.json
            let data = response.data
            guard response.ok, let organization = UUID(uuidString: scope.organizationID),
                  try employeeUUID(data.orgId) == organization else { throw APIProblem(.unreachable) }
            return try PayrollSettings(
                calcMode: employeeText(data.calcMode), workingDaysBasis: employeeText(data.workingDaysBasis),
                dailyHours: payrollHours(data.dailyHours),
                requiredMonthlyHours: data.requiredMonthlyHours.map(payrollHours),
                payDay: data.payDay.map(payrollDayOfMonth), attendanceSource: employeeText(data.attendanceSource),
                attendanceClosingDay: data.attendanceClosingDay.map(payrollDayOfMonth),
                autoUnpaidLeave: data.autoUnpaidLeave, paymentMethods: data.paymentMethodsEnabled,
                payslipLanguage: peopleOptional(data.payslipLanguage)
            )
        }
    }
}

extension PayrollRunSummary {
    init(
        _ id: String, _ period: String, _ status: String, _ currency: String, _ people: Int, _ netMinor: Int
    ) throws {
        guard ServerDate.isMonth(period), let status = PayrollStatus(rawValue: status) else {
            throw APIProblem(.unreachable)
        }
        try self.init(
            id: employeeUUID(id), period: period, status: status, currency: payrollCurrency(currency),
            people: payrollCount(people), net: payrollAmount(netMinor)
        )
    }
}

private func payrollCount(_ value: Int) throws -> Int {
    guard value >= 0 else { throw APIProblem(.unreachable) }
    return value
}

private func payrollDayOfMonth(_ value: Int) throws -> Int {
    guard (1 ... 31).contains(value) else { throw APIProblem(.unreachable) }
    return value
}

private func payrollHours(_ value: Double) throws -> Decimal {
    guard value > 0, value.isFinite, let hours = Decimal(string: "\(value)") else { throw APIProblem(.unreachable) }
    return hours
}

private func payrollCurrency(_ text: String) throws -> String {
    guard text.range(of: "^[A-Z]{3}$", options: .regularExpression) != nil else { throw APIProblem(.unreachable) }
    return text
}
