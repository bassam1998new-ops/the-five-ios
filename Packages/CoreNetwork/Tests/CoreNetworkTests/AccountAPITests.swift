import CoreAuth
@testable import CoreNetwork
import CoreObservability
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

/// The preview server with one piece of its answer swapped, for answers a real server must never send.
private struct Garbling: ClientTransport {
    let server: PreviewServer
    let target: String
    let replacement: (String, String)

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let (response, content) = try await server.send(
            request, body: body, baseURL: baseURL, operationID: operationID
        )
        guard operationID == target, let content else { return (response, content) }
        let text = try await String(collecting: content, upTo: 1024 * 1024)
        return (response, HTTPBody(text.replacingOccurrences(of: replacement.0, with: replacement.1)))
    }
}

@Suite("Own account")
struct AccountAPITests {
    @Test func anAccountWithoutARecordIsNotFoundAndARefusedPhoneSavesNothing() async throws {
        let office = try await SignedIn(.office)
        guard case let .failure(problem) = await office.api.ownProfile(office.scope) else {
            Issue.record("an account without a record has no profile")
            return
        }
        #expect(problem.kind == .notFound)

        let me = try await SignedIn(.employee)
        let refused = await me.api.updateProfile(me.scope, key: UUID(), change: .phone("12"))
        #expect(refused.failure?.kind == .invalid)
        #expect(try await me.api.ownProfile(me.scope).get().phone == "01012345678")
    }

    @Test(arguments: [
        ("getOwnProfile", "2024-03-03", "03/03/2024"),
        ("listAccountSessions", "Z\"", "\""),
        ("listNotifications", "\"createdAt\":\"", "\"createdAt\":\"soon "),
    ])
    func anUnreadableDateFailsTheWholeAnswer(operation: String, from: String, to: String) async throws {
        let server = PreviewServer()
        let me = try await SignedIn(.employee, server: server)
        let transport = Garbling(server: server, target: operation, replacement: (from, to))
        let made = ServerConnection(
            address: "https://preview.example.invalid", build: 1, observability: Observability(),
            language: { "en" }, transport: transport
        )
        let connection = try #require(made)
        let api = connection.api(authorization: me.session)
        let problem: APIProblem? = switch operation {
        case "getOwnProfile": await api.ownProfile(me.scope).failure
        case "listAccountSessions": await api.accountSessions(me.scope).failure
        default: await api.notifications(me.scope, filter: .all).failure
        }
        #expect(problem?.kind == .unreachable)
    }

    @Test func thisDeviceCannotBeEndedFromTheList() async throws {
        let me = try await SignedIn(.employee)
        let sessions = try await me.api.accountSessions(me.scope).get()
        let current = try #require(sessions.first { $0.isCurrent })
        let before = await me.server.requests
        #expect(await me.api.signOutSession(me.scope, id: current.id).failure?.kind == .conflict)
        #expect(await me.server.requests == before)
        #expect(await me.api.accountScopeIsCurrent(me.scope))
        #expect(try await me.api.accountSessions(me.scope).get() == sessions)
        #expect(await me.api.signOutSession(me.scope, id: PreviewClock.id(999)).failure?.kind == .notFound)
        #expect(try await me.api.signOutOtherSessions(me.scope, key: UUID()).get() == sessions.count - 1)
        #expect(try await me.api.accountSessions(me.scope).get().map(\.id) == [current.id])
    }

    @Test func aBlockedAccountIsNotDeleted() async throws {
        let owner = try await SignedIn(.owner)
        #expect(try await owner.api.accountDeletionState(owner.scope).get().block == .founder)
        #expect(await owner.api.deleteAccount(owner.scope, key: UUID()).failure?.kind == .conflict)
        #expect(try await owner.api.ownProfile(owner.scope).get().name == "Omar Sample")
    }

    @Test func everyTypeTheServerSendsIsRecognised() {
        let types: [String: PushPayload.Kind] = [
            "leave_requested": .leaveRequested, "leave_withdrawn": .leaveWithdrawn,
            "leave_approved": .leaveApproved, "leave_rejected": .leaveRejected,
            "attendance_approved": .attendanceApproved, "attendance_rejected": .attendanceRejected,
            "hiring": .hiring, "payroll": .payroll, "leave": .leave, "attendance": .attendance,
            "approval": .approval, "permissions_updated": .permissionsUpdated,
        ]
        for (type, kind) in types {
            #expect(PushPayload(userInfo: ["id": "1", "type": type])?.kind == kind, "\(type)")
        }
    }

    @Test func thePushPayloadIsReadAndAnUnknownKindIsKept() {
        #expect(PushPayload(userInfo: ["id": "1", "type": "permissions_updated"])?.kind == .permissionsUpdated)
        #expect(PushPayload(userInfo: ["id": "1", "type": "brand_new"])?.kind == .other("brand_new"))
        #expect(PushPayload(userInfo: ["type": "leave"]) == nil)
    }
}

extension Result where Failure == APIProblem {
    var failure: APIProblem? {
        if case let .failure(problem) = self {
            return problem
        }
        return nil
    }
}
