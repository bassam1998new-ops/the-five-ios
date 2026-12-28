import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@Suite("Hiring offer timeline adapter")
struct HiringOfferTimelineAPITests {
    private func owner() async throws -> SignedIn {
        try await SignedIn(.owner, server: PreviewServer(enabling: ["hiring"]))
    }

    @Test func exactRecordedDatesAndExplicitNullsUseOnlyTheSelectedApplication() async throws {
        let me = try await owner()
        let draft = try #require(UUID(uuidString: PreviewClock.id(7201)))
        let absent = try #require(UUID(uuidString: PreviewClock.id(7202)))
        let signed = try #require(UUID(uuidString: PreviewClock.id(7203)))
        let writes = await me.server.writeKeys.count
        let first = try await me.api.applicationOfferTimeline(me.scope, application: draft).get()
        let pending = try #require(first.offer)
        #expect(first.applicationID == draft && pending.status == .draft)
        #expect(pending.sentAt == nil && pending.candidateSignedAt == nil && pending.expiresAt == nil)
        let none = try await me.api.applicationOfferTimeline(me.scope, application: absent).get()
        #expect(none.applicationID == absent && none.offer == nil)
        let last = try await me.api.applicationOfferTimeline(me.scope, application: signed).get()
        let recorded = try #require(last.offer)
        #expect(last.applicationID == signed && recorded.status == .signed)
        #expect(recorded.delivery == .sent && recorded.activated)
        let sentAt = try #require(ServerDate.instant("2026-12-20T08:00:00Z"))
        let signedAt = try #require(ServerDate.instant("2026-12-21T11:00:00Z"))
        let expiresAt = try #require(ServerDate.instant("2026-12-31T23:00:00Z"))
        #expect(recorded.sentAt == sentAt)
        #expect(recorded.candidateSignedAt == signedAt)
        #expect(recorded.expiresAt == expiresAt)
        let requests = await me.server.requests
        #expect(Array(requests.suffix(3)) == [draft, absent, signed].map {
            "GET /v1/hiring/applications/\($0.uuidString.lowercased())/offer-timeline"
        })
        #expect(await me.server.writeKeys.count == writes)
    }

    @Test func missingOfferWrongApplicationAndBadOrMissingDatesAreNotNulls() async throws {
        let me = try await owner()
        let app = try #require(UUID(uuidString: PreviewClock.id(7201)))
        let id = app.uuidString.lowercased()
        let other = PreviewClock.id(7202)
        let base = #""status":"draft","deliveryState":"not_sent","activated":false"#
        let offerPrefix = #"{"applicationId":"\#(id)","offer":{\#(base),"#
        let malformed = [
            #"{"applicationId":"\#(id)"}"#,
            #"{"applicationId":"\#(other)","offer":null}"#,
            #"{"applicationId":"\#(id)","offer":{\#(base),"candidateSignedAt":null,"expiresAt":null}}"#,
            #"{"applicationId":"\#(id)","offer":{\#(base),"sentAt":null,"expiresAt":null}}"#,
            #"{"applicationId":"\#(id)","offer":{\#(base),"sentAt":null,"candidateSignedAt":null}}"#,
            offerPrefix + #""sentAt":"not-a-date","candidateSignedAt":null,"expiresAt":null}}"#,
            #"{"applicationId":"\#(id)","offer":{\#(base),"sentAt":null,"candidateSignedAt":42,"expiresAt":null}}"#,
            offerPrefix + #""sentAt":null,"candidateSignedAt":null,"expiresAt":"not-a-date"}}"#,
        ]
        for data in malformed {
            let result = await wireAPI(me, data).applicationOfferTimeline(me.scope, application: app)
            #expect(result == .failure(APIProblem(.unreachable)))
        }
        let explicitNull = offerPrefix + #""sentAt":null,"candidateSignedAt":null,"expiresAt":null}}"#
        let result = try await wireAPI(me, explicitNull).applicationOfferTimeline(me.scope, application: app).get()
        #expect(result.offer != nil && result.offer?.sentAt == nil)
    }

    @Test func aRefusedOrRetiredSessionDoesNotBecomeANoOfferResult() async throws {
        let me = try await owner()
        let app = try #require(UUID(uuidString: PreviewClock.id(7201)))
        await me.server.setReach("pipeline", "none", for: .owner)
        let denied = await me.api.applicationOfferTimeline(me.scope, application: app)
        #expect(denied == .failure(APIProblem(.denied, message: "The sample server refused this.")))
        await me.server.setReach("pipeline", "all", for: .owner)
        let absent = await me.api.applicationOfferTimeline(me.scope, application: UUID())
        #expect(absent == .failure(APIProblem(.notFound, message: "This was not found.")))
        _ = await me.session.signOut()
        let count = await me.server.requests.count
        let retired = await me.api.applicationOfferTimeline(me.scope, application: app)
        #expect(retired == .failure(APIProblem(.signedOut)))
        #expect(await me.server.requests.count == count)
    }

    @Test func anHTTP200FalseEnvelopeCannotExposeAValidLookingOfferTimeline() async throws {
        let me = try await owner()
        let app = try #require(UUID(uuidString: PreviewClock.id(7201)))
        let data = """
        {"applicationId":"\(app.uuidString.lowercased())","offer":{
        "status":"signed","deliveryState":"sent","activated":true,
        "sentAt":"2026-12-20T08:00:00Z","candidateSignedAt":"2026-12-21T11:00:00Z",
        "expiresAt":"2026-12-31T23:00:00Z"}}
        """
        let valid = try await wireAPI(me, data).applicationOfferTimeline(me.scope, application: app).get()
        #expect(valid.applicationID == app && valid.offer?.status == .signed)
        #expect(valid.offer?.sentAt != nil && valid.offer?.candidateSignedAt != nil && valid.offer?.expiresAt != nil)
        let refused = await wireAPI(me, data, ok: false).applicationOfferTimeline(me.scope, application: app)
        #expect(refused == .failure(APIProblem(.unreachable)))
    }

    private func wireAPI(_ me: SignedIn, _ data: String, ok: Bool = true) -> LiveAPI {
        LiveAPI(
            serverURL: me.api.serverURL, network: me.api.network, authorization: me.session,
            transport: OfferTimelineWireFixture(data: data, server: me.server, ok: ok)
        )
    }
}

private struct OfferTimelineWireFixture: ClientTransport {
    let data: String
    let server: PreviewServer
    let ok: Bool

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        guard operationID == "getHiringApplicationsIdOffertimeline" else {
            return try await server.send(request, body: body, baseURL: baseURL, operationID: operationID)
        }
        let payload = """
        {"ok":\(ok),"data":\(data),"meta":{"requestId":"synthetic","serverTime":"2026-12-26T00:00:00Z"}}
        """
        return (.init(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(Data(payload.utf8)))
    }
}
