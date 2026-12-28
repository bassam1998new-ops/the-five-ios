import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@Suite("Hiring offer status adapter")
struct HiringOfferStatusAPITests {
    private func owner() async throws -> SignedIn {
        try await SignedIn(.owner, server: PreviewServer(enabling: ["hiring"]))
    }

    @Test func onlyTheSelectedApplicationIsReadWithoutWrites() async throws {
        let me = try await owner()
        let app = try #require(UUID(uuidString: PreviewClock.id(7201)))
        let empty = try #require(UUID(uuidString: PreviewClock.id(7202)))
        let activated = try #require(UUID(uuidString: PreviewClock.id(7203)))
        let before = await me.server.writeKeys.count
        let first = try await me.api.applicationOfferStatus(me.scope, application: app).get()
        #expect(first.applicationID == app)
        #expect(first.offer?.status == .draft && first.offer?.delivery == .notSent && first.offer?.activated == false)
        let absent = try await me.api.applicationOfferStatus(me.scope, application: empty).get()
        #expect(absent.applicationID == empty && absent.offer == nil)
        let last = try await me.api.applicationOfferStatus(me.scope, application: activated).get()
        #expect(last.offer?.status == .signed && last.offer?.delivery == .sent && last.offer?.activated == true)
        let requests = await me.server.requests
        #expect(Array(requests.suffix(3)) == [app, empty, activated].map {
            "GET /v1/hiring/applications/\($0.uuidString.lowercased())/offer-status"
        })
        #expect(await me.server.writeKeys.count == before)
    }

    @Test func aRefusedOrMissingApplicationIsNotAnEmptyOffer() async throws {
        let me = try await owner()
        let app = try #require(UUID(uuidString: PreviewClock.id(7201)))
        await me.server.setReach("pipeline", "none", for: .owner)
        let denied = await me.api.applicationOfferStatus(me.scope, application: app)
        #expect(throws: APIProblem.self) { try denied.get() }
        if case let .failure(problem) = denied { #expect(problem.kind == .denied) }
        await me.server.setReach("pipeline", "all", for: .owner)
        let missing = await me.api.applicationOfferStatus(me.scope, application: UUID())
        #expect(throws: APIProblem.self) { try missing.get() }
        if case let .failure(problem) = missing { #expect(problem.kind == .notFound) }
    }

    @Test func missingNullKeyOrWrongRecordCannotBeReadAsNoOffer() async throws {
        let me = try await owner()
        let app = try #require(UUID(uuidString: PreviewClock.id(7201)))
        let id = app.uuidString.lowercased()
        let other = PreviewClock.id(7202)
        let malformed = [
            #"{"applicationId":"\#(id)"}"#,
            #"{"applicationId":"\#(other)","offer":null}"#,
            #"{"applicationId":"\#(id)","offer":{"status":"new_value","deliveryState":"sent","activated":false}}"#,
            #"{"applicationId":"\#(id)","offer":{"status":"draft","deliveryState":"not_sent"}}"#,
            #"{"applicationId":"\#(id)","offer":{"status":"draft","deliveryState":"future","activated":true}}"#,
        ]
        for data in malformed {
            let api = wireAPI(me, data: data)
            let result = await api.applicationOfferStatus(me.scope, application: app)
            #expect(result == .failure(APIProblem(.unreachable)))
        }
        let api = wireAPI(me, data: #"{"applicationId":"\#(id)","offer":null}"#)
        let result = try await api.applicationOfferStatus(me.scope, application: app).get()
        #expect(result.offer == nil && result.applicationID == app)
    }

    @Test func theFiveStatusAndDeliveryWordsComeFromTheWire() async throws {
        let me = try await owner()
        let app = try #require(UUID(uuidString: PreviewClock.id(7201)))
        for (status, delivery) in zip(
            ApplicationOfferStatus.Offer.Status.allCases, ApplicationOfferStatus.Offer.Delivery.allCases
        ) {
            let data = """
            {"applicationId":"\(app.uuidString.lowercased())","offer":{
            "status":"\(status.rawValue)","deliveryState":"\(delivery.rawValue)","activated":false}}
            """
            let result = try await wireAPI(me, data: data).applicationOfferStatus(me.scope, application: app).get()
            #expect(result.offer?.status == status && result.offer?.delivery == delivery)
            #expect(result.offer?.activated == false)
        }
    }

    @Test func anEndedScopeCannotReadTheStatus() async throws {
        let me = try await owner()
        let app = try #require(UUID(uuidString: PreviewClock.id(7201)))
        _ = await me.session.signOut()
        let before = await me.server.requests.count
        let result = await me.api.applicationOfferStatus(me.scope, application: app)
        #expect(result == .failure(APIProblem(.signedOut)))
        #expect(await me.server.requests.count == before)
    }

    private func wireAPI(_ me: SignedIn, data: String) -> LiveAPI {
        LiveAPI(
            serverURL: me.api.serverURL, network: me.api.network, authorization: me.session,
            transport: OfferWireFixture(data: data, server: me.server)
        )
    }
}

private struct OfferWireFixture: ClientTransport {
    let data: String
    let server: PreviewServer

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        guard operationID == "getHiringApplicationsIdOfferstatus" else {
            return try await server.send(request, body: body, baseURL: baseURL, operationID: operationID)
        }
        let payload = """
        {"ok":true,"data":\(data),"meta":{"requestId":"synthetic", "serverTime":"2026-12-26T00:00:00Z"}}
        """
        return (.init(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(Data(payload.utf8)))
    }
}
