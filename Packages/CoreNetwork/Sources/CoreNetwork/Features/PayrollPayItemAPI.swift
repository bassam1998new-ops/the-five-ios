import CoreAuth
import Foundation

public extension LiveAPI {
    func payItems(_ scope: SessionScope, _ subject: PayItemSubject) async -> Result<PayrollPayItems, APIProblem> {
        await read(scope) { client in
            let data = try await client.getPayrollRunsIdPeopleEmployeeIdPayitems(
                path: .init(
                    id: subject.run.uuidString.lowercased(),
                    employeeId: subject.employee.uuidString.lowercased()
                )
            ).ok.body.json.data
            guard try employeeUUID(data.runId) == subject.run, try employeeUUID(data.employeeId) == subject.employee,
                  data.inputVersion > 0, ServerDate.isMonth(data.period),
                  data.currency.range(of: "^[A-Z]{3}$", options: .regularExpression) != nil
            else { throw APIProblem(.unreachable) }
            let items = try data.items.map { row -> PayrollPayItem in
                guard let kind = PayItemKind(rawValue: row._type.rawValue), row.currency == data.currency,
                      row.amountMinor >= 0, row.totalMinor.map({ $0 >= 0 }) != false,
                      row.remainingMinor.map({ $0 >= 0 }) != false else { throw APIProblem(.unreachable) }
                return try PayrollPayItem(
                    id: employeeUUID(row.id), kind: kind, label: row.label, minor: row.amountMinor,
                    total: row.totalMinor,
                    remaining: row.remainingMinor, canChange: row.canChange, canRemove: row.canRemove
                )
            }
            guard Set(items.map(\.id)).count == items.count else { throw APIProblem(.unreachable) }
            let block: PayrollPayItems.Block? = try data.blocked.map {
                guard let reason = PayrollPayItems.Block(rawValue: $0.rawValue) else { throw APIProblem(.unreachable) }
                return reason
            }
            return PayrollPayItems(
                subject: subject,
                currency: data.currency,
                period: data.period,
                version: data.inputVersion,
                needsCalculation: data.needsCalculation,
                blocked: block,
                items: items
            )
        }
    }

    /// Only a newer, same-subject server receipt confirms a write. The page reloads the authoritative rows.
    func changePayItem(_ scope: SessionScope, key: UUID, _ intent: PayItemIntent) async -> Result<Int, APIProblem> {
        await write(scope, key: key) { client, header in
            let run = intent.subject.run.uuidString.lowercased()
            let employee = intent.subject.employee.uuidString.lowercased()
            let answer: PayItemReceipt
            switch intent.change {
            case let .add(kind, label, minor, installments):
                typealias Body = Components.Schemas.PostPayrollRunsIdPeopleEmployeeIdPayitemsBody
                guard let choice = Body._typePayload(rawValue: kind.rawValue) else { throw APIProblem(.invalid) }
                let data = try await client.postPayrollRunsIdPeopleEmployeeIdPayitems(
                    path: .init(id: run, employeeId: employee), headers: .init(Idempotency_hyphen_Key: header),
                    body: .json(.init(_type: choice, label: label, amountMinor: minor, installments: installments,
                                      inputVersion: intent.version))
                ).ok.body.json.data
                answer = PayItemReceipt(runID: data.runId, employeeID: data.employeeId, inputVersion: data.inputVersion)
            case let .edit(id, label, minor):
                let data = try await client.patchPayrollRunsIdPeopleEmployeeIdPayitemsItemId(
                    path: .init(id: run, employeeId: employee, itemId: id.uuidString.lowercased()),
                    headers: .init(Idempotency_hyphen_Key: header),
                    body: .json(.init(label: label, amountMinor: minor, inputVersion: intent.version))
                ).ok.body.json.data
                answer = PayItemReceipt(runID: data.runId, employeeID: data.employeeId, inputVersion: data.inputVersion)
            case let .remove(id):
                let data = try await client.postPayrollRunsIdPeopleEmployeeIdPayitemsItemIdRemove(
                    path: .init(id: run, employeeId: employee, itemId: id.uuidString.lowercased()),
                    headers: .init(Idempotency_hyphen_Key: header), body: .json(.init(inputVersion: intent.version))
                ).ok.body.json.data
                answer = PayItemReceipt(runID: data.runId, employeeID: data.employeeId, inputVersion: data.inputVersion)
            }
            guard try employeeUUID(answer.runID) == intent.subject.run,
                  try employeeUUID(answer.employeeID) == intent.subject.employee,
                  answer.inputVersion > intent.version else { throw APIProblem(.unreachable) }
            return answer.inputVersion
        }
    }
}

private struct PayItemReceipt {
    let runID: String
    let employeeID: String
    let inputVersion: Int
}
