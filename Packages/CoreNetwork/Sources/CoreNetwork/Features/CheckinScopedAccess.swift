import CoreAuth
import CoreContracts
import Foundation
import HTTPTypes
import OpenAPIRuntime

/// Only the existing check-in operations for this exact scope and current local feature admission.
/// The regular generated client and AuthSession still enforce real server authority.
public struct CheckinScopedAccess: Sendable {
    let api: LiveAPI
    let scope: SessionScope

    public func day(_ day: String) async -> Result<AttendanceDayDetail, APIProblem> {
        await api.myAttendanceDay(scope, day: day)
    }

    public func location(_ fix: DeviceFix) async -> Result<CheckinPlace, CheckinRefusal> {
        await api.previewCheckinLocation(scope, fix: fix)
    }

    public func redeem(_ code: String, kind: PunchKind) async -> Result<UUID, CheckinRefusal> {
        await api.redeemOfficeCode(scope, code: code, kind: kind)
    }

    public func start(key: UUID, _ draft: CheckinDraft) async -> Result<CheckinStart, CheckinRefusal> {
        await api.startCheckin(scope, key: key, draft)
    }

    public func confirm(_ id: String) async -> Result<Void, CheckinRefusal> {
        await api.confirmCheckin(scope, attempt: id)
    }

    public func commit(_ id: String) async -> Result<CheckinOutcome, CheckinRefusal> {
        await api.commitCheckin(scope, attempt: id)
    }

    public func status(_ id: String) async -> Result<CheckinOutcome, CheckinRefusal> {
        await api.readCheckin(scope, attempt: id)
    }
}

public extension LiveAPI {
    /// A feature-only fence around the actual existing client. No change to other routes' auth or retries.
    func checkinAccess(
        _ scope: SessionScope, whileAdmitted: @escaping @MainActor @Sendable () -> Bool
    ) -> CheckinScopedAccess {
        let admission = CheckinAdmission(permits: whileAdmitted)
        return CheckinScopedAccess(api: LiveAPI(
            serverURL: serverURL, network: network,
            authorization: CheckinAuthorization(base: authorization, admission: admission),
            transport: CheckinTransport(base: transport, admission: admission)
        ), scope: scope)
    }
}

private struct CheckinAdmission: Sendable {
    let permits: @MainActor @Sendable () -> Bool

    func allows() async -> Bool {
        guard !Task.isCancelled else { return false }
        return await permits()
    }

    func require() async throws {
        guard await allows() else { throw SessionError.staleSession }
    }
}

/// Refuse any new credential request/retry when the check-in lease is retired. A started response
/// may still settle its original attempt; it cannot authorize the next step by itself.
private struct CheckinAuthorization: SessionAuthorizationProviding {
    let base: any SessionAuthorizationProviding
    let admission: CheckinAdmission

    func authorizedCredential(for scope: SessionScope) async throws -> SessionCredential {
        try await admission.require()
        let result = try await base.authorizedCredential(for: scope)
        try await admission.require()
        return result
    }

    func refreshCredential(after rejected: SessionCredential) async throws -> SessionCredential {
        try await admission.require()
        let result = try await base.refreshCredential(after: rejected)
        try await admission.require()
        return result
    }

    func isCurrent(_ scope: SessionScope) async -> Bool {
        guard await admission.allows(), await base.isCurrent(scope) else { return false }
        return await admission.allows()
    }

    func owns(_ scope: SessionScope) async -> Bool {
        guard await admission.allows(), await base.owns(scope) else { return false }
        return await admission.allows()
    }

    func prepareRead(for scope: SessionScope) async -> Bool {
        guard await admission.allows(), await base.prepareRead(for: scope) else { return false }
        return await admission.allows()
    }

    func rejectCredential(_ rejected: SessionCredential) async {
        await base.rejectCredential(rejected)
    }
}

private struct CheckinTransport: ClientTransport {
    let base: any ClientTransport
    let admission: CheckinAdmission

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        try await admission.require()
        return try await base.send(request, body: body, baseURL: baseURL, operationID: operationID)
    }
}
