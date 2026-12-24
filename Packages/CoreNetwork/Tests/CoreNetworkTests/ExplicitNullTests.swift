import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

/// The preview server, remembering the body of every change it was sent.
private actor RecordingTransport: ClientTransport {
    let server: PreviewServer
    private(set) var bodies: [String] = []

    init(_ server: PreviewServer) {
        self.server = server
    }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        var data: Data?
        if let body {
            let bytes = try await Data(collecting: body, upTo: 1024 * 1024)
            bodies.append(String(bytes: bytes, encoding: .utf8) ?? "")
            data = bytes
        }
        return try await server.send(
            request, body: data.map { HTTPBody($0) }, baseURL: baseURL, operationID: operationID
        )
    }
}

@Suite("Emptied fields")
struct ExplicitNullTests {
    private struct Setup {
        let me: SignedIn
        let api: LiveAPI
        let wire: RecordingTransport
    }

    private func owner() async throws -> Setup {
        let me = try await SignedIn(.owner, server: PreviewServer(enabling: ["assets", "company"]))
        let wire = RecordingTransport(me.server)
        let api = LiveAPI(
            serverURL: me.api.serverURL, network: me.api.network, authorization: me.api.authorization,
            transport: wire
        )
        return Setup(me: me, api: api, wire: wire)
    }

    private func fields(_ body: String) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])
    }

    @Test func onlyEndingCustodySendsANullHolderAndTheServerKeepsItOtherwise() async throws {
        let setup = try await owner()
        let (me, api, wire) = (setup.me, setup.api, setup.wire)
        func held() async throws -> Asset {
            let list = try await api.assets(me.scope, status: nil).get()
            return try #require(list.assets.first { $0.code == "PH-001" })
        }
        let asset = try await held()
        let holder = try #require(asset.holderID)

        let renamed = AssetFields(name: "Renamed", code: "PH-001", category: "", location: "Desk", notes: "")
        _ = try await api.updateAsset(me.scope, id: asset.id, stamp: asset.stamp, renamed).get()
        let edited = try await held()
        #expect(edited.holderID == holder && edited.category == nil && edited.location == "Desk")
        let edit = try await fields(wire.bodies.last ?? "")
        #expect(edit["category"] is NSNull && edit["notes"] is NSNull && edit["assignedEmployeeId"] == nil)

        _ = try await api.moveAsset(me.scope, id: asset.id, stamp: edited.stamp, .giveBack).get()
        let returned = try await held()
        #expect(returned.holderID == nil && returned.status == .inStock && returned.canArchive)
        let giveBack = try await fields(wire.bodies.last ?? "")
        #expect(giveBack["assignedEmployeeId"] is NSNull)

        _ = try await api.moveAsset(me.scope, id: asset.id, stamp: returned.stamp, .assign(to: holder)).get()
        let again = try await held()
        #expect(again.holderID == holder)
        _ = try await api.moveAsset(me.scope, id: asset.id, stamp: again.stamp, .retire).get()
        #expect(try await held().holderID == nil)
    }

    @Test func aRepeatWithTheSameKeySendsTheSameBytes() async throws {
        let setup = try await owner()
        let (me, api, wire) = (setup.me, setup.api, setup.wire)
        let settings = try await api.companySettings(me.scope).get()
        let change = CompanyChange(values: [.phone: "", .taxId: "", .cityAr: ""], stamp: settings.stamp)
        let key = UUID()
        await me.server.failNext("/v1/company/settings", .answerLost)
        _ = await api.updateCompanySettings(me.scope, key: key, change)
        let repeated = await api.updateCompanySettings(me.scope, key: key, change)
        guard case let .failure(problem) = repeated else {
            Issue.record("a repeat gets only the stored fields back")
            return
        }
        #expect(problem.kind == .savedEarlier)
        let bodies = await wire.bodies
        #expect(bodies.count == 2 && Set(bodies).count == 1)
        #expect(try fields(bodies[0])["phone"] is NSNull)
    }
}
