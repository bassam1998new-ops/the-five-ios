import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

/// The preview server with one piece of its answers altered, as a broken server would send them.
private struct BrokenWork: ClientTransport {
    let server: PreviewServer
    let find: String
    let replacement: String

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let (response, content) = try await server.send(
            request, body: body, baseURL: baseURL, operationID: operationID
        )
        guard let content else { return (response, nil) }
        let text = try await String(collecting: content, upTo: 1024 * 1024)
        return (response, HTTPBody(text.replacingOccurrences(of: find, with: replacement)))
    }
}

@Suite("Work tool answers")
struct WorkToolsAPITests {
    private let features: Set<String> = ["tasks", "projects", "calendar", "assets", "billing"]

    private func owner() async throws -> SignedIn {
        try await SignedIn(.owner, server: PreviewServer(enabling: features))
    }

    private func broken(_ signedIn: SignedIn, _ find: String, _ replacement: String) -> LiveAPI {
        LiveAPI(
            serverURL: signedIn.api.serverURL, network: signedIn.api.network,
            authorization: signedIn.api.authorization,
            transport: BrokenWork(server: signedIn.server, find: find, replacement: replacement)
        )
    }

    @Test func malformedDatesAndTimesFailInsteadOfBeingGuessed() async throws {
        let me = try await owner()
        let unreachable = APIProblem(.unreachable)
        let task = await broken(me, "\"dueLocalDate\":\"", "\"dueLocalDate\":\"0").tasks(me.scope, .open)
        #expect(task == .failure(unreachable))
        let project = await broken(me, "\"startDate\":\"", "\"startDate\":\"soon ").projects(me.scope, status: nil)
        #expect(project == .failure(unreachable))
        let events = await broken(me, "\"startsAt\":\"", "\"startsAt\":\"at ")
            .calendarEvents(me.scope, from: Date().addingTimeInterval(-86400 * 2), to: Date().addingTimeInterval(86400))
        #expect(events == .failure(unreachable))
        let invoices = await broken(me, "\"currency\":\"EGP\"", "\"currency\":\"pounds\"")
            .billingInvoices(me.scope, offset: 0)
        #expect(invoices == .failure(unreachable))
    }

    @Test func unknownStatesStayNeutral() async throws {
        let me = try await owner()
        let assets = try await broken(me, "\"retired\"", "\"lost\"").assets(me.scope, status: nil).get()
        #expect(assets.assets.contains { $0.status == .other("lost") })
    }

    @Test func amountsFollowTheCurrencysSmallestUnit() throws {
        #expect(try BillingWire.amount(150_050, "EGP") == Decimal(string: "1500.5"))
        #expect(try BillingWire.amount(-1234, "KWD") == Decimal(string: "-1.234"))
        #expect(try BillingWire.amount(500, "JPY") == 500)
    }

    @Test func aPageWithoutItsFeatureIsNotAvailable() async throws {
        let me = try await SignedIn(.owner)
        #expect(await me.api.tasks(me.scope, .open).failureKind == .notAvailable)
        #expect(await me.api.supportTickets(me.scope, offset: 0).failureKind == .notAvailable)
    }
}

private extension Result where Failure == APIProblem {
    var failureKind: APIProblem.Kind? {
        if case let .failure(problem) = self {
            return problem.kind
        }
        return nil
    }
}
