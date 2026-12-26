import CoreAuth
@testable import CoreNetwork
import Foundation
import Testing

private func signedIn(_ server: PreviewServer) async throws -> (LiveAPI, SessionScope) {
    let connection = try #require(ServerConnection.preview(server))
    let session = AuthSession(store: OversightCredential(), transport: connection.sessionTransport)
    guard case let .authorized(scope) = await session.restore() else { throw SessionError.signedOut }
    return (connection.api(authorization: session), scope)
}

private struct OversightCredential: RefreshCredentialStore {
    func read() throws -> String? {
        PreviewPerson.owner.refreshCredential
    }

    func write(_: String) throws {}
    func clear() throws {}
}

@Suite("Finance, reports and audit adapters")
struct OversightAPITests {
    @Test func financeTotalsStayExact() async throws {
        let (api, scope) = try await signedIn(PreviewServer(enabling: ["finance"]))
        let now = try await api.financeSummary(scope).get()
        #expect(now.totals.isEmpty && now.latestPaidPeriod == "2026-11")
        let summary = try await api.financeSummary(scope, period: "2026-11").get()
        let total = try #require(summary.totals.first)
        #expect(total.net == Decimal(string: "1010000.05"))
        #expect(total.gross == Decimal(string: "1234567.89"))
        #expect(total.currency == "EGP" && total.payslips == 12)
    }

    @Test func anAreaThatIsOffIsNotAnEmptyOne() async throws {
        let (api, scope) = try await signedIn(PreviewServer())
        #expect(await api.financeSummary(scope) == .failure(.init(
            .notAvailable, message: "This is not available in the app yet."
        )))
    }

    @Test func reportsKeepAMissingCountMissing() async throws {
        let (api, scope) = try await signedIn(PreviewServer(enabling: ["reports"]))
        let reports = try await api.reports(scope).get()
        #expect(reports.first { $0.key == .auditTrail }?.records == nil)
        #expect(reports.first { $0.key == .assets }?.isAvailable == false)
    }

    @Test func auditFiltersAndPagesOnTheServer() async throws {
        let server = PreviewServer(enabling: ["audit"])
        let (api, scope) = try await signedIn(server)
        let first = try await api.auditTrail(scope).get()
        #expect(first.entries.count == 50 && first.hasMore)
        let rest = try await api.auditTrail(scope, offset: 50).get()
        #expect(rest.entries.count == 10 && !rest.hasMore)
        let filtered = try await api.auditTrail(scope, filter: .init(entity: "employee")).get()
        #expect(filtered.entries.count == 15)
        #expect(filtered.entries.allSatisfy { $0.action == "employee.archive" })
    }

    @Test(arguments: ["finance/summary", "reports", "audit"])
    func anUnreadableAnswerFails(path: String) async throws {
        let server = PreviewServer(enabling: ["finance", "reports", "audit"])
        let (api, scope) = try await signedIn(server)
        await server.failNext(path, .refused(status: 200, code: "broken"))
        let problem: APIProblem? = switch path {
        case "reports": await api.reports(scope).failure
        case "audit": await api.auditTrail(scope).failure
        default: await api.financeSummary(scope).failure
        }
        #expect(problem?.kind == .unreachable)
    }
}

private extension Result {
    var failure: Failure? {
        if case let .failure(failure) = self {
            return failure
        }
        return nil
    }
}
