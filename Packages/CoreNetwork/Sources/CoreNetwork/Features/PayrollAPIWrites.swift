import CoreAuth
import Foundation
import HTTPTypes
import OpenAPIRuntime

public extension LiveAPI {
    /// A repeated answer for this key carries only the new run's id, so the month and currency are put
    /// back from the request the server has matched that key to.
    func createPayrollRun(
        _ scope: SessionScope, key: UUID, period: String, currency: String
    ) async -> Result<PayrollRunReceipt, APIProblem> {
        let api = LiveAPI(
            serverURL: serverURL, network: network, authorization: authorization,
            transport: ReplayedRunReceipt(inner: transport, period: period, currency: currency)
        )
        return await api.write(scope, key: key) { client, header in
            let data = try await client.createHrPayrollRun(
                headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(period: period, currency: currency))
            ).created.body.json.data
            guard data.period == period else { throw APIProblem(.unreachable) }
            return try PayrollRunReceipt(id: employeeUUID(data.id), period: period, currency: data.currency)
        }
    }

    func performPayrollAction(
        _ scope: SessionScope, key: UUID, id: UUID, _ action: PayrollAction
    ) async -> Result<PayrollActionReceipt, APIProblem> {
        await write(scope, key: key) { client, header in
            guard let value = Components.Schemas.PayrollRunActionRequest.actionPayload(rawValue: action.rawValue)
            else { throw APIProblem(.invalid) }
            let data = try await client.performHrPayrollRunAction(
                path: .init(id: id.uuidString.lowercased()), headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(action: value))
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
            let data = try await client.updateHrPayrollSettings(
                headers: .init(Idempotency_hyphen_Key: header), body: .json(body)
            ).ok.body.json.data
            _ = try employeeUUID(data.id)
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

private struct ReplayedRunReceipt: ClientTransport {
    let inner: any ClientTransport
    let period: String
    let currency: String

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let (response, content) = try await inner.send(
            request, body: body, baseURL: baseURL, operationID: operationID
        )
        guard response.status == .created, let content,
              let replayed = HTTPField.Name("Idempotency-Replayed"), response.headerFields[replayed] == "true"
        else { return (response, content) }
        let bytes = try await Data(collecting: content, upTo: 64 * 1024)
        guard var envelope = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              var receipt = envelope["data"] as? [String: Any]
        else { return (response, HTTPBody(bytes)) }
        receipt["period"] = receipt["period"] ?? period
        receipt["currency"] = receipt["currency"] ?? currency
        envelope["data"] = receipt
        return try (response, HTTPBody(JSONSerialization.data(withJSONObject: envelope)))
    }
}
