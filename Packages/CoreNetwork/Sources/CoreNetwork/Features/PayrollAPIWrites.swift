import CoreAuth
import Foundation
import OpenAPIRuntime

public extension LiveAPI {
    func createPayrollRun(
        _ scope: SessionScope, key: UUID, period: String, currency: String
    ) async -> Result<PayrollRunReceipt, APIProblem> {
        await write(scope, key: key) { client, header in
            let data = try await client.createHrPayrollRun(
                headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(period: period, currency: currency))
            ).created.body.json.data
            guard data.period == period, data.currency == currency else { throw APIProblem(.unreachable) }
            return try PayrollRunReceipt(id: employeeUUID(data.id), period: period, currency: data.currency)
        }
    }

    /// Calculates a draft run again and answers with the number of the new calculation.
    func calculatePayrollRun(_ scope: SessionScope, key: UUID, id: UUID) async -> Result<Int?, APIProblem> {
        await write(scope, key: key) { client, header in
            let response = try await client.postPayrollRunsIdCalculate(
                path: .init(id: id.uuidString.lowercased()), headers: .init(Idempotency_hyphen_Key: header)
            ).ok.body.json
            let data = response.data
            guard response.ok, try employeeUUID(data.id) == id, data.status == .draft,
                  PayrollCalculationTruth.isCurrent(
                      inputVersion: data.inputVersion, calculationVersion: data.calculationVersion,
                      state: data.calculationState
                  )
            else { throw APIProblem(.unreachable) }
            return data.calculationVersion
        }
    }

    /// Puts a reviewed or approved run back to draft. A repeated key only reads the run again.
    func reopenPayrollRun(_ scope: SessionScope, key: UUID, id: UUID) async -> Result<Int?, APIProblem> {
        await write(scope, key: key) { client, header in
            let data = try await client.postPayrollRunsIdReopen(
                path: .init(id: id.uuidString.lowercased()), headers: .init(Idempotency_hyphen_Key: header)
            ).ok.body.json.data
            guard try employeeUUID(data.id) == id else { throw APIProblem(.unreachable) }
            return data.calculationVersion
        }
    }

    /// `calculation` is the one on screen, so figures calculated again meanwhile are not agreed to.
    func performPayrollAction(
        _ scope: SessionScope, key: UUID, id: UUID, _ action: PayrollAction, calculation: Int? = nil
    ) async -> Result<PayrollActionReceipt, APIProblem> {
        await write(scope, key: key) { client, header in
            guard let value = Components.Schemas.PayrollRunActionRequest.actionPayload(rawValue: action.rawValue)
            else { throw APIProblem(.invalid) }
            let data = try await client.performHrPayrollRunAction(
                path: .init(id: id.uuidString.lowercased()), headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(action: value, calculationVersion: calculation))
            ).ok.body.json.data
            guard try employeeUUID(data.id) == id, data.status.rawValue == action.result.rawValue else {
                throw APIProblem(.unreachable)
            }
            return PayrollActionReceipt(id: id, status: action.result)
        }
    }

    func updatePayrollSettings(
        _ scope: SessionScope, key: UUID, _ change: PayrollSettingsChange
    ) async -> Result<Bool, APIProblem> {
        await write(scope, key: key) { client, header in
            typealias Body = Components.Schemas.UpdatePayrollSettingsRequest
            let body = Body(
                calcMode: change.calcMode.flatMap(Body.calcModePayload.init(rawValue:)),
                workingDaysBasis: change.workingDaysBasis,
                dailyHours: change.dailyHours.map(\.payrollWire),
                requiredMonthlyHours: change.requiredMonthlyHours.map(\.payrollWire),
                payDay: change.payDay, attendanceClosingDay: change.attendanceClosingDay,
                autoUnpaidLeave: change.autoUnpaidLeave, paymentMethodsEnabled: change.paymentMethods,
                payslipLanguage: change.payslipLanguage.flatMap(Body.payslipLanguagePayload.init(rawValue:))
            )
            let data = try await ExplicitNull.sending(Set(change.removed.map(\.rawValue))) {
                try await client.updateHrPayrollSettings(
                    headers: .init(Idempotency_hyphen_Key: header), body: .json(body)
                ).ok.body.json.data
            }
            guard let organization = UUID(uuidString: scope.organizationID),
                  try employeeUUID(data.id) == organization else { throw APIProblem(.unreachable) }
            return true
        }
    }

    /// The server's CSV file, as sent. It holds everyone's pay, so the caller keeps it only while sharing.
    func payrollCSV(_ scope: SessionScope, id: UUID) async -> Result<Data, APIProblem> {
        await read(scope) { client in
            let body = try await client.exportHrPayrollRunCsv(path: .init(id: id.uuidString.lowercased()))
                .ok.body.csv
            let data = try await Data(collecting: body, upTo: 5 * 1024 * 1024)
            guard !data.isEmpty else { throw APIProblem(.unreachable) }
            return data
        }
    }
}

private extension Decimal {
    var payrollWire: Double {
        NSDecimalNumber(decimal: self).doubleValue
    }
}
