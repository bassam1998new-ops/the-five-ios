import CoreAuth
import CoreContracts
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
private final class ManualEligibilityReadGate {
    private var release: CheckedContinuation<Void, Never>?
    private var listeners: [CheckedContinuation<Void, Never>] = []

    func hold() async {
        await withCheckedContinuation { continuation in
            release = continuation
            listeners.forEach { $0.resume() }
            listeners.removeAll()
        }
    }

    func waitUntilHeld() async {
        if release != nil { return }
        await withCheckedContinuation { listeners.append($0) }
    }

    func finish() {
        release?.resume()
        release = nil
    }
}

@MainActor
@Suite("Selected manual attendance eligibility read lifecycle")
struct ManualAttendanceEligibilityModelTests {
    private typealias Model = ManualAttendanceEligibilityModel
    private let revision = 7
    private let evaluated = "2026-12-27"
    private let date = "2026-12-26"

    private func clock() throws -> Date {
        try #require(WorkplaceTime.noon(of: evaluated))
    }

    private func context(
        _ me: SignedIn, space: HRSpace = .management, feature: Bool = true, admitted: Bool = true,
        report: @escaping @MainActor (APIProblem) -> Void = { _ in }
    ) async throws -> HRFeatureContext {
        let authority = try #require(await me.session.authority(for: me.scope))
        return HRFeatureContext(
            scope: me.scope, api: me.api, space: space, organizationName: authority.organizationName,
            employeeID: authority.employeeID, destinations: admitted ? [.management(.attendance)] : [],
            features: feature ? [.attendanceTeam] : [], language: .english,
            open: { _ in }, report: report,
            account: HRAccountActions(setLanguage: { _ in }, signOut: {}),
            authorityRevision: revision
        )
    }

    private func fact(employee: UUID, date: String, eligible: Bool = true) throws -> ManualAttendanceEligibility {
        try #require(ManualAttendanceEligibility(employeeID: employee, date: date, evaluatedForCairoDate: evaluated,
                                                 reviewEligible: eligible))
    }

    @Test func onlyTheAdmittedCurrentManagementLeaseCanRequestTheFact() async throws {
        let me = try await SignedIn(.owner)
        let now = try clock()
        var calls = 0
        for (space, feature, admitted, current) in [
            (HRSpace.employee, true, true, true), (.management, false, true, true),
            (.management, true, false, true), (.management, true, true, false),
        ] {
            let context = try await context(me, space: space, feature: feature, admitted: admitted)
            let read: Model.Read = { _, _ in
                calls += 1
                return .failure(.init(.unreachable))
            }
            let model = Model(context: context, authorityRevision: revision, isCurrent: { _ in current },
                              now: { now }, read: read)
            await model.load(employeeID: UUID(), date: date)
            #expect(model.snapshot() == .retired)
        }
        #expect(calls == 0)
        #expect(await me.server.writeKeys.isEmpty)
    }

    @Test func falseFromTheServerUnavailableAndInvalidRemainDifferentStates() async throws {
        let me = try await SignedIn(.owner)
        let context = try await context(me)
        let now = try clock()
        let employee = UUID()
        let fact = try fact(employee: employee, date: date, eligible: false)
        let selection = Model.Selection(employeeID: employee, date: date)
        var result = Result<ManualAttendanceEligibility, APIProblem>.success(fact)
        var calls = 0
        let read: Model.Read = { _, _ in
            calls += 1
            return result
        }
        let model = Model(context: context, authorityRevision: revision, isCurrent: { _ in true },
                          now: { now }, read: read)
        await model.load(employeeID: employee, date: date)
        #expect(model.snapshot() == .reviewFact(fact))
        result = .failure(.init(.notAvailable))
        await model.load(employeeID: employee, date: date)
        #expect(model.snapshot() == .unavailable(selection, .notAvailable))
        result = .failure(.init(.notFound))
        await model.load(employeeID: employee, date: date)
        #expect(model.snapshot() == .unavailable(selection, .notFound))
        let invalid = Model.Selection(employeeID: employee, date: evaluated)
        await model.load(employeeID: employee, date: evaluated)
        #expect(model.snapshot() == .unavailable(invalid, .invalid))
        #expect(calls == 3)
    }

    @Test(arguments: [true, false])
    func aPreviousEmployeeOrDateResponseCannotReplaceTheNewSelection(sameEmployee: Bool) async throws {
        let me = try await SignedIn(.owner)
        let context = try await context(me)
        let now = try clock()
        let first = try fact(employee: UUID(), date: date)
        let second = try fact(employee: sameEmployee ? first.employeeID : UUID(),
                              date: sameEmployee ? "2026-12-25" : date, eligible: false)
        let gate = ManualEligibilityReadGate()
        let read: Model.Read = { employee, selectedDate in
            if employee == first.employeeID, selectedDate == first.date {
                await gate.hold()
                return .success(first)
            }
            return .success(second)
        }
        let model = Model(context: context, authorityRevision: revision, isCurrent: { _ in true },
                          now: { now }, read: read)
        let old = Task { await model.load(employeeID: first.employeeID, date: first.date) }
        await gate.waitUntilHeld()
        #expect(model.snapshot() == .loading(.init(employeeID: first.employeeID, date: first.date)))
        await model.load(employeeID: second.employeeID, date: second.date)
        #expect(model.snapshot() == .reviewFact(second))
        gate.finish()
        await old.value
        #expect(model.snapshot() == .reviewFact(second))
        model.clearSelection()
        #expect(model.snapshot() == .idle)
    }

    enum AuthorityChange: Sendable, CaseIterable { case revision, scope, space }

    @Test(arguments: AuthorityChange.allCases)
    func aChangedAuthorityDiscardsTheLateAnswerAndCannotRestoreTheRetiredLease(change: AuthorityChange) async throws {
        let me = try await SignedIn(.owner)
        let context = try await context(me)
        let now = try clock()
        let fact = try fact(employee: UUID(), date: date)
        let gate = ManualEligibilityReadGate()
        let original = Model.Lease(scope: context.scope, authorityRevision: revision, space: .management)
        var current = original
        let read: Model.Read = { _, _ in
            await gate.hold()
            return .success(fact)
        }
        let model = Model(context: context, authorityRevision: revision, isCurrent: { $0 == current },
                          now: { now }, read: read)
        let pending = Task { await model.load(employeeID: fact.employeeID, date: fact.date) }
        await gate.waitUntilHeld()
        switch change {
        case .revision:
            current = .init(scope: context.scope, authorityRevision: revision + 1, space: .management)
        case .scope:
            let other = SessionScope(userID: context.scope.userID, sessionID: context.scope.sessionID,
                                     organizationID: context.scope.organizationID, personID: context.scope.personID,
                                     generation: UUID())
            current = .init(scope: other, authorityRevision: revision, space: .management)
        case .space:
            current = .init(scope: context.scope, authorityRevision: revision, space: .employee)
        }
        #expect(model.snapshot() == .retired)
        gate.finish()
        await pending.value
        current = original
        #expect(model.snapshot() == .retired)
        await model.load(employeeID: fact.employeeID, date: fact.date)
        #expect(model.snapshot() == .retired)
    }

    @Test func wrongFactCairoRolloverAndRevocationNeverLeaveAnOldPositiveFact() async throws {
        let me = try await SignedIn(.owner)
        var problems: [APIProblem.Kind] = []
        let context = try await context(me, report: { problems.append($0.kind) })
        var now = try clock()
        let fact = try fact(employee: UUID(), date: date)
        let wrong = try self.fact(employee: UUID(), date: date)
        let selection = Model.Selection(employeeID: fact.employeeID, date: fact.date)
        var result = Result<ManualAttendanceEligibility, APIProblem>.success(wrong)
        let read: Model.Read = { _, _ in result }
        let model = Model(context: context, authorityRevision: revision, isCurrent: { _ in true },
                          now: { now }, read: read)
        await model.load(employeeID: fact.employeeID, date: fact.date)
        #expect(model.snapshot() == .unavailable(selection, .unreachable))
        result = .success(fact)
        await model.load(employeeID: fact.employeeID, date: fact.date)
        #expect(model.snapshot() == .reviewFact(fact))
        now = try #require(WorkplaceTime.noon(of: "2026-12-28"))
        #expect(model.snapshot() == .unavailable(selection, .unreachable))
        result = .failure(.init(.denied))
        await model.load(employeeID: fact.employeeID, date: fact.date)
        #expect(model.snapshot() == .retired && problems == [.denied])
        #expect(await me.server.writeKeys.isEmpty)
    }
}
