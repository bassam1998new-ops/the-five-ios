import CoreAuth
@testable import CoreNetwork
import CoreObservability
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@MainActor
@Suite("Active deletion local admission")
struct AccountDeletionAdmissionTests {
    private struct Fixture {
        let me: SignedIn
        let admission: DeletionTestAdmission
        let access: AccountDeletionAccess

        func perform(write: Bool) async -> Result<Bool, APIProblem> {
            if write {
                await access.delete(UUID()).map { $0.keeps.contains("payroll") && $0.removes.contains("sign_in") }
            } else {
                await access.state().map { $0.block == nil && $0.workspace == "Sample Company" }
            }
        }
    }

    private func fixture(_ cutoff: DeletionCutoff) async throws -> Fixture {
        let me = try await SignedIn(.employee)
        let admission = DeletionTestAdmission()
        let transport = DeletionRetiringWire(server: me.server, admission: admission, cutoff: cutoff)
        let candidate = ServerConnection(
            address: "https://preview.example.invalid", build: 1, observability: Observability(),
            language: { "en" }, transport: transport
        )
        let connection = try #require(candidate)
        let authorization = DeletionRetiringAuth(base: me.session, admission: admission, cutoff: cutoff)
        let access = connection.api(authorization: authorization).accountDeletion(me.scope) { admission.isAdmitted }
        return Fixture(me: me, admission: admission, access: access)
    }

    @Test(arguments: [false, true])
    func retiredBeforeTheFirstAttemptSendsNothing(write: Bool) async throws {
        let fixture = try await fixture(.never)
        fixture.admission.retire()
        let before = await fixture.me.server.requests
        #expect(await fixture.perform(write: write).failure?.kind == .signedOut)
        #expect(await fixture.me.server.requests == before)
        #expect(await fixture.me.server.writeKeys.isEmpty)
    }

    @Test(arguments: [false, true], [DeletionCutoff.response, .refresh])
    func localRetirementAroundA401PreventsEveryReplay(write: Bool, cutoff: DeletionCutoff) async throws {
        let fixture = try await fixture(cutoff)
        let before = await fixture.me.server.requests.count
        let path = write ? "POST /v1/account/deletion" : "GET /v1/account/deletion"
        await fixture.me.server.failNext("/v1/account/deletion", .refused(status: 401, code: "unauthenticated"))
        #expect(await fixture.perform(write: write).failure?.kind == .signedOut)
        let calls = await Array(fixture.me.server.requests.dropFirst(before))
        #expect(!fixture.admission.isAdmitted)
        #expect(calls.filter { $0 == path } == [path])
        if cutoff == .response {
            // The 401 arrived after local retirement: not even a new credential refresh is allowed.
            #expect(calls == [path])
        } else {
            // The original refresh was admitted, then local authority retired before it returned.
            #expect(calls.filter { $0 == "POST /v1/auth/refresh" }.count == 1)
        }
        #expect(await fixture.me.server.writeKeys.count == (write ? 1 : 0))
    }

    @Test(arguments: [false, true])
    func theAdmitted401StillUsesTheExistingRetryPolicy(write: Bool) async throws {
        let fixture = try await fixture(.never)
        let path = write ? "POST /v1/account/deletion" : "GET /v1/account/deletion"
        let before = await fixture.me.server.requests.count
        await fixture.me.server.failNext("/v1/account/deletion", .refused(status: 401, code: "unauthenticated"))
        #expect(try await fixture.perform(write: write).get())
        let calls = await Array(fixture.me.server.requests.dropFirst(before))
        #expect(calls.filter { $0 == path }.count == 2)
        let keys = await fixture.me.server.writeKeys
        if write {
            #expect(keys.count == 2 && keys.first == keys.last)
        } else {
            #expect(keys.isEmpty)
        }
    }

    @Test func aVerifiedOriginalWriteReturnsItsReceiptButAnOldReadIsDropped() async throws {
        let write = try await fixture(.response)
        #expect(try await write.perform(write: true).get())
        #expect(!write.admission.isAdmitted)
        #expect(await write.me.server.writeKeys.count == 1)
        let read = try await fixture(.response)
        #expect(await read.perform(write: false).failure?.kind == .signedOut)
        #expect(!read.admission.isAdmitted)
        #expect(await read.me.server.writeKeys.isEmpty)
    }
}

enum DeletionCutoff: Sendable, Equatable {
    case response
    case refresh
    case never
}

@MainActor
private final class DeletionTestAdmission {
    private(set) var isAdmitted = true

    func retire() {
        isAdmitted = false
    }
}

/// Retire after the real generated request reached PreviewServer, before its response is consumed.
private struct DeletionRetiringWire: ClientTransport {
    let server: PreviewServer
    let admission: DeletionTestAdmission
    let cutoff: DeletionCutoff

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let response = try await server.send(request, body: body, baseURL: baseURL, operationID: operationID)
        if cutoff == .response {
            await admission.retire()
        }
        return response
    }
}

/// Use the true preview session actor and retire as its already started credential refresh returns.
private struct DeletionRetiringAuth: SessionAuthorizationProviding {
    let base: AuthSession
    let admission: DeletionTestAdmission
    let cutoff: DeletionCutoff

    func authorizedCredential(for scope: SessionScope) async throws -> SessionCredential {
        try await base.authorizedCredential(for: scope)
    }

    func refreshCredential(after rejected: SessionCredential) async throws -> SessionCredential {
        let credential = try await base.refreshCredential(after: rejected)
        if cutoff == .refresh {
            await admission.retire()
        }
        return credential
    }

    func isCurrent(_ scope: SessionScope) async -> Bool {
        await base.isCurrent(scope)
    }

    func owns(_ scope: SessionScope) async -> Bool {
        await base.owns(scope)
    }

    func prepareRead(for scope: SessionScope) async -> Bool {
        await base.prepareRead(for: scope)
    }

    func rejectCredential(_ rejected: SessionCredential) async {
        await base.rejectCredential(rejected)
    }
}
