import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

/// Answers every request with one fixed body.
private struct CannedTransport: ClientTransport {
    let json: String

    func send(
        _: HTTPRequest, body _: HTTPBody?, baseURL _: URL, operationID _: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(json))
    }
}

@Suite("Requests inbox and team leave on the wire")
struct ApprovalsAPITests {
    private func dashboard(_ user: SignedIn) async throws -> Result<ManagementDashboard, APIProblem> {
        let authority = try #require(await user.session.authority(for: user.scope))
        return await user.api.managementDashboard(
            user.scope, employeeID: authority.employeeID, authorityRevision: authority.revision,
            on: WorkplaceTime.day(of: Date())
        )
    }

    private func inbox(_ user: SignedIn) async throws -> [ApprovalItem] {
        try await user.api.approvalInbox(user.scope).get()
    }

    private func leave(_ items: [ApprovalItem], _ head: String) throws -> ApprovalItem {
        try #require(items.first { $0.number == "LV-\(head)" })
    }

    @Test func theInboxMergesBothKindsNewestFirstWithoutOwnRows() async throws {
        let owner = try await SignedIn(.owner)
        let items = try await inbox(owner)
        #expect(items.map(\.createdAt) == items.map(\.createdAt).sorted(by: >))
        #expect(items.filter { $0.id.kind == .attendance }.count == 3)
        #expect(!items.contains { $0.personName == "Omar Sample" })
        #expect(items.contains { $0.number == "REQ-2B3C4D" && $0.needsWitness })
        #expect(try leave(items, "A1F3C2").canDecide)
    }

    @Test func aTeamReachSeesTheTeamAndAnEmployeeIsRefused() async throws {
        let lead = try await SignedIn(.lead)
        let names = try await inbox(lead).compactMap(\.personName)
        #expect(Set(names) == ["Mona Sample", "Youssef Example", "Nour Example"])

        let employee = try await SignedIn(.employee)
        #expect(await employee.api.approvalInbox(employee.scope) == .failure(.init(
            .denied, message: "You do not have access to requests."
        )))
        guard case let .failure(problem) = await employee.api.teamLeave(employee.scope, status: nil) else {
            Issue.record("an employee read team leave")
            return
        }
        #expect(problem.kind == .denied)
    }

    @Test func theServerRefusesWhatItShouldAndSavesTheRest() async throws {
        let owner = try await SignedIn(.owner)
        let items = try await inbox(owner)
        let balance = try leave(items, "C3D5E2").id.id
        let witness = try #require(items.first { $0.needsWitness }).id.id

        let refused = await owner.api.decideLeave(
            owner.scope, key: UUID(), id: balance, verdict: .approve, note: nil
        )
        #expect(refused.failure?.kind == .conflict)
        let inPerson = await owner.api.decideCorrection(
            owner.scope, key: UUID(), id: witness, verdict: .approve, note: nil
        )
        #expect(inPerson.failure?.kind == .conflict)
        let silent = await owner.api.decideLeave(owner.scope, key: UUID(), id: balance, verdict: .reject, note: " ")
        #expect(silent.failure?.kind == .invalid)

        let lead = try await SignedIn(.lead, server: owner.server)
        let ownLeave = try leave(items, "D4C6F3").id.id
        let own = await lead.api.decideLeave(lead.scope, key: UUID(), id: ownLeave, verdict: .approve, note: nil)
        #expect(own.failure?.kind == .denied)

        let unpaid = try leave(items, "B2E4D1").id.id
        let receipt = try await owner.api.decideLeave(
            owner.scope, key: UUID(), id: unpaid, verdict: .approve, note: nil
        ).get()
        #expect(receipt.payrollRevisionPeriods.count == 1)
        let again = await owner.api.decideLeave(owner.scope, key: UUID(), id: unpaid, verdict: .reject, note: "no")
        #expect(again.failure?.kind == .conflict)
        let approved = try await owner.api.teamLeave(owner.scope, status: .approved).get()
        #expect(approved.contains { $0.id.id == unpaid && !$0.canDecide })
    }

    @Test func homeFiguresAreNotAvailableUntilTheFeatureIsOn() async throws {
        let off = try await SignedIn(.owner)
        let refused = try await dashboard(off)
        #expect(refused.failure?.kind == .notAvailable)
        let on = try await SignedIn(.owner, server: PreviewServer(enabling: ["home"]))
        let figures = try await dashboard(on).get()
        #expect(figures.daysPresent == 4)
        #expect(figures.activity.count == 1)
    }

    @Test func aCorrectedWeekIsNotCountedRatherThanZero() async throws {
        let owner = try await SignedIn(.owner, server: PreviewServer(enabling: ["home"]))
        let items = try await owner.api.approvalInbox(owner.scope).get()
        let correction = try #require(items.first { $0.id.kind == .attendance && !$0.needsWitness })
        _ = try await owner.api.decideCorrection(
            owner.scope, key: UUID(), id: correction.id.id, verdict: .approve, note: nil
        ).get()
        let figures = try await dashboard(owner).get()
        #expect(figures.weekNotCounted)
        #expect(figures.daysPresent == nil)
        #expect(figures.daysLate == nil)
    }

    @Test(arguments: [
        ("startDate", "2026-02-30"), ("startDate", "2027-01-01"), ("createdAt", "yesterday"), ("id", "7"),
    ])
    func oneMalformedValueFailsTheWholeRead(field: String, value: String) async throws {
        var row = [
            "id": "a1f3c2d0-0000-4000-8000-000000000000", "startDate": "2026-03-01", "endDate": "2026-03-02",
            "createdAt": "2026-01-01T10:00:00.000Z",
        ]
        let good = try await read(row)
        #expect(try good.get().count == 1)
        row[field] = value
        #expect(try await read(row).failure?.kind == .unreachable)
    }

    private func read(_ row: [String: String]) async throws -> Result<[ApprovalItem], APIProblem> {
        let user = try await SignedIn(.owner)
        let fields = row.map { "\"\($0.key)\":\"\($0.value)\"" }.joined(separator: ",")
        let json = """
        {"ok":true,"meta":{"requestId":"1","serverTime":"2026-01-01T00:00:00Z"},"data":{"items":[{\(fields),
        "employeeId":null,"employeeName":null,"leaveTypeId":"x","leaveTypeName":null,"workdays":1,
        "status":"pending","reason":null,"decisionNote":null,"decidedAt":null,"canDecide":true,
        "canUndo":false,"messages":[]}]}}
        """
        let api = LiveAPI(
            serverURL: user.api.serverURL, network: user.api.network, authorization: user.api.authorization,
            transport: CannedTransport(json: json)
        )
        return await api.teamLeave(user.scope, status: nil)
    }

    @Test func aReceiptForAnotherOutcomeIsNotAConfirmation() {
        let id = UUID()
        #expect(throws: APIProblem.self) {
            try DecisionReceipt(id: id.uuidString, status: "rejected", periods: [], expecting: (id, .approve))
        }
        #expect(throws: APIProblem.self) {
            try DecisionReceipt(id: UUID().uuidString, status: "approved", periods: [], expecting: (id, .approve))
        }
    }
}

private extension Result {
    var failure: Failure? {
        if case let .failure(value) = self {
            return value
        }
        return nil
    }
}
