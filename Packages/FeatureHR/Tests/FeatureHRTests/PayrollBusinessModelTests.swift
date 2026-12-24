import CoreAuth
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
struct PayrollBusinessModelTests {
    @Test func missingOrDeniedGrantAndMissingRevisionDoNotRead() async {
        let scope = makeScope()
        let source = BusinessFixtureSource(snapshot: snapshot(scope, .runs(.init(rows: [], coverage: .complete))))
        let model = PayrollBusinessModel(api: source, authorization: BusinessFixtureAuthorization(scope))
        model.setAccess(scope: scope, grants: .init([.payrollRuns: .organizationRead(aggregateAmounts: true)]))
        await model.load(.payrollRuns)
        #expect(model.state == .unavailable)
        model.setAccess(scope: scope, grants: .init([.payrollRuns: .denied]), authorityRevision: revision)
        await model.load(.payrollRuns)
        #expect(model.state == .denied)
        model.setAccess(scope: scope, authorityRevision: revision)
        await model.load(.finance)
        #expect(model.state == .unavailable)
        #expect(await source.calls() == 0)
    }

    @Test func completeEmptyDiffersFromLimitedEmptyAndMalformedRows() async {
        let scope = makeScope()
        let source = BusinessFixtureSource(snapshot: snapshot(scope, .runs(.init(rows: [], coverage: .limited))))
        let model = PayrollBusinessModel(api: source, authorization: BusinessFixtureAuthorization(scope))
        model.setAccess(scope: scope, grants: readRuns, authorityRevision: revision)
        await model.load(.payrollRuns)
        #expect(model.state == .unavailable)
        await source.replace(snapshot(scope, .runs(.init(rows: [], coverage: .complete))))
        await model.load(.payrollRuns)
        #expect(model.state == .empty)
        let duplicate = run()
        await source.replace(snapshot(scope, .runs(.init(rows: [duplicate, duplicate], coverage: .complete))))
        await model.load(.payrollRuns)
        #expect(model.state == .unavailable)
        #expect(model.visibleRows.isEmpty)
        let malformed = run(period: "2026-13")
        await source.replace(snapshot(scope, .runs(.init(rows: [malformed], coverage: .complete))))
        await model.load(.payrollRuns)
        #expect(model.state == .unavailable)
    }

    @Test func aggregateAmountsNeedOwnGrantAndZeroIsNotUnavailable() async {
        let scope = makeScope()
        let record = run()
        let source = BusinessFixtureSource(snapshot: snapshot(scope, .runs(.init(rows: [record], coverage: .limited))))
        let model = PayrollBusinessModel(api: source, authorization: BusinessFixtureAuthorization(scope))
        model.setAccess(scope: scope, grants: readRuns, authorityRevision: revision)
        await model.load(.payrollRuns)
        guard case let .run(visible)? = model.visibleRows.first else { Issue.record("Expected record"); return }
        #expect(visible.net.verifiedMoney?.minorUnits == 0)
        #expect(visible.gross.verifiedMoney?.minorUnits == 100)
        #expect(model.isReviewData)
        let deniedAmounts = PayrollBusinessGrants([.payrollRuns: .organizationRead(aggregateAmounts: false)])
        model.setAccess(scope: scope, grants: deniedAmounts, authorityRevision: UUID())
        #expect(model.visibleRows.isEmpty)
        #expect(model.row(id: record.id) == nil)
        let newRevision = UUID()
        model.setAccess(scope: scope, grants: deniedAmounts, authorityRevision: newRevision)
        // Deliberately supply amounts in a fixture response despite a denied amount grant.
        await source.replace(.init(scope: scope, authorityRevision: newRevision,
                                   payload: .runs(.init(rows: [record], coverage: .limited)),
                                   provenance: .syntheticReview))
        await model.load(.payrollRuns)
        guard case let .run(redacted)? = model.visibleRows.first else { Issue.record("Expected redacted row"); return }
        #expect(redacted.net == .restricted)
        #expect(redacted.gross == .restricted)
        #expect(redacted.employees == .verified(0))
        #expect(await source.amountsAllowed() == false)
    }

    @Test func searchAndFilterRevealOnlyReceivedRows() async {
        let scope = makeScope()
        let first = run()
        let second = run(id: "00000000-0000-4000-8000-000000000002", period: "2026-12", status: .paid)
        let source = BusinessFixtureSource(snapshot: snapshot(
            scope,
            .runs(.init(rows: [first, second], coverage: .limited))
        ))
        let model = PayrollBusinessModel(api: source, authorization: BusinessFixtureAuthorization(scope), pageSize: 1)
        model.setAccess(scope: scope, grants: readRuns, authorityRevision: revision)
        await model.load(.payrollRuns)
        #expect(model.visibleRows == [.run(first)])
        #expect(model.canRevealMore)
        model.revealMore()
        #expect(model.visibleRows == [.run(first), .run(second)])
        model.setRunFilter(.paid)
        #expect(model.visibleRows == [.run(second)])
        model.setSearch("not-present")
        #expect(model.visibleRows.isEmpty)
        #expect(model.coverage == .limited)
        #expect(await source.calls() == 1)
    }

    @Test func rejectsForeignScopeRevisionAndArea() async {
        let scope = makeScope()
        let source = BusinessFixtureSource(snapshot: snapshot(
            makeScope(org: "foreign"),
            .runs(.init(rows: [run()], coverage: .complete))
        ))
        let model = PayrollBusinessModel(api: source, authorization: BusinessFixtureAuthorization(scope))
        model.setAccess(scope: scope, grants: readRuns, authorityRevision: revision)
        await model.load(.payrollRuns)
        #expect(model.state == .unavailable)
        await source.replace(.init(scope: scope, authorityRevision: UUID(),
                                   payload: .runs(.init(rows: [run()], coverage: .complete)),
                                   provenance: .syntheticReview))
        await model.load(.payrollRuns)
        #expect(model.state == .unavailable)
        await source.replace(snapshot(
            scope,
            .finance(.init(invoiceCount: .verified(0), paidInvoices: .unavailable, openInvoices: .unavailable))
        ))
        await model.load(.payrollRuns)
        #expect(model.state == .unavailable)
    }

    @Test func lateResponseCannotRestoreAfterGrantRetirementOrAccountSwitch() async {
        let scope = makeScope()
        let auth = BusinessFixtureAuthorization(scope)
        let source = DeferredBusinessSource()
        let model = PayrollBusinessModel(api: source, authorization: auth)
        model.setAccess(scope: scope, grants: readRuns, authorityRevision: revision)
        let loading = Task { await model.load(.payrollRuns) }
        await source.waitForRead()
        model.setAccess(scope: scope, grants: .init([.payrollRuns: .denied]), authorityRevision: UUID())
        await source.finish(.success(snapshot(scope, .runs(.init(rows: [run()], coverage: .complete)))))
        await loading.value
        #expect(model.state == .idle)
        #expect(model.visibleRows.isEmpty)
        let next = makeScope(org: "other-org")
        await auth.replace(next)
        model.setAccess(scope: next, grants: readRuns, authorityRevision: UUID())
        model.setAccess(scope: nil)
        #expect(model.state == .idle)
        #expect(model.row(id: run().id) == nil)
    }

    @Test func everySyntheticDestinationIsBoundAndReadOnly() async {
        let scope = makeScope()
        let source = PayrollBusinessReviewSource(scope: scope, authorityRevision: revision)
        for area in PayrollBusinessArea.allCases {
            let result = await source.read(
                area: area,
                scope: scope,
                authorityRevision: revision,
                aggregateAmountsAllowed: false
            )
            guard case let .success(snapshot) = result else { Issue.record("Expected synthetic record"); continue }
            #expect(snapshot.scope == scope)
            #expect(snapshot.authorityRevision == revision)
            #expect(snapshot.payload.isValid(for: area))
            #expect(snapshot.provenance == .syntheticReview)
            #expect(snapshot.payload.withoutAmounts == snapshot.payload)
        }
        let wrong = makeScope(org: "other")
        #expect(await source.read(area: .finance, scope: wrong, authorityRevision: revision,
                                  aggregateAmountsAllowed: true) == .authenticationRequired)
    }

    @Test func serverDenialRetiresDestinationUntilNewAuthorityRevision() async {
        let scope = makeScope()
        let source = DeniedBusinessSource()
        let model = PayrollBusinessModel(api: source, authorization: BusinessFixtureAuthorization(scope))
        model.setAccess(scope: scope, grants: readRuns, authorityRevision: revision)
        await model.load(.payrollRuns)
        #expect(model.state == .denied)
        #expect(!model.canOpen(.payrollRuns))
        await model.load(.payrollRuns)
        #expect(await source.calls() == 1)
        model.setAccess(scope: scope, grants: readRuns, authorityRevision: UUID())
        await model.load(.payrollRuns)
        #expect(await source.calls() == 2)
    }

    @Test func bilingualCopyDistinguishesZeroUnavailableAndPermissionDenied() {
        let arabic = PayrollBusinessCopy(language: .arabic)
        let english = PayrollBusinessCopy(language: .english)
        #expect(arabic.amount(money(0)).contains("0"))
        #expect(english.amount(money(0)).contains("EGP"))
        #expect(arabic.amount(.unavailable) != arabic.amount(.restricted))
        #expect(english.amount(.unavailable) != english.amount(.restricted))
        #expect(arabic.title(.payrollRuns) != english.title(.payrollRuns))
    }

    private let revision = UUID()
    private var readRuns: PayrollBusinessGrants {
        .init([.payrollRuns: .organizationRead(aggregateAmounts: true)])
    }

    private func makeScope(org: String = "fixture-org") -> SessionScope {
        .init(userID: "fixture-user", sessionID: "fixture-session", organizationID: org,
              personID: "fixture-person", generation: UUID())
    }

    private func snapshot(_ scope: SessionScope, _ payload: PayrollBusinessPayload) -> PayrollBusinessSnapshot {
        .init(scope: scope, authorityRevision: revision, payload: payload, provenance: .syntheticReview)
    }

    private func run(
        id: String = "00000000-0000-4000-8000-000000000001", period: String = "2027-01",
        status: PayrollBusinessRunStatus = .review
    ) -> PayrollBusinessRun {
        .init(id: id, period: period, status: status, employees: .verified(0),
              gross: money(100), deductions: money(100), net: money(0))
    }

    private func money(_ value: Int64) -> PayrollBusinessAmount {
        PayrollBusinessMoney(minorUnits: value, currency: "EGP", fractionDigits: 2)
            .map { .verified($0) } ?? .unavailable
    }
}

private actor BusinessFixtureAuthorization: SessionAuthorizationProviding {
    private var scope: SessionScope?

    init(_ scope: SessionScope) {
        self.scope = scope
    }

    func replace(_ scope: SessionScope?) {
        self.scope = scope
    }

    func isCurrent(_ value: SessionScope) async -> Bool {
        value == scope
    }

    func authorizedCredential(for scope: SessionScope) async throws -> SessionCredential {
        throw SessionError.signedOut
    }

    func refreshCredential(after rejected: SessionCredential) async throws -> SessionCredential {
        throw SessionError
            .signedOut
    }

    func rejectCredential(_ rejected: SessionCredential) async {
        if rejected.scope == scope {
            scope = nil
        }
    }
}

private actor BusinessFixtureSource: PayrollBusinessReadProviding {
    private var snapshot: PayrollBusinessSnapshot
    private var count = 0
    private var amounts: Bool?

    init(snapshot: PayrollBusinessSnapshot) {
        self.snapshot = snapshot
    }

    func replace(_ snapshot: PayrollBusinessSnapshot) {
        self.snapshot = snapshot
    }

    func calls() -> Int {
        count
    }

    func amountsAllowed() -> Bool? {
        amounts
    }

    func read(
        area: PayrollBusinessArea, scope: SessionScope, authorityRevision: UUID,
        aggregateAmountsAllowed: Bool
    ) async -> PayrollBusinessResult {
        count += 1
        amounts = aggregateAmountsAllowed
        return .success(snapshot)
    }
}

private actor DeferredBusinessSource: PayrollBusinessReadProviding {
    private var response: CheckedContinuation<PayrollBusinessResult, Never>?
    private var started: CheckedContinuation<Void, Never>?

    func read(
        area: PayrollBusinessArea, scope: SessionScope, authorityRevision: UUID,
        aggregateAmountsAllowed: Bool
    ) async -> PayrollBusinessResult {
        await withCheckedContinuation { continuation in
            response = continuation
            started?.resume()
            started = nil
        }
    }

    func waitForRead() async {
        if response != nil {
            return
        }
        await withCheckedContinuation { started = $0 }
    }

    func finish(_ value: PayrollBusinessResult) {
        response?.resume(returning: value)
        response = nil
    }
}

private actor DeniedBusinessSource: PayrollBusinessReadProviding {
    private var count = 0
    func calls() -> Int {
        count
    }

    func read(
        area: PayrollBusinessArea, scope: SessionScope, authorityRevision: UUID,
        aggregateAmountsAllowed: Bool
    ) async -> PayrollBusinessResult {
        count += 1
        return .denied
    }
}
