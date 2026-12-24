import CoreAuth
import Foundation
import HTTPTypes
import OpenAPIRuntime

public extension LiveAPI {
    func moveCandidate(
        _ scope: SessionScope, key: UUID, _ move: HiringStageMove
    ) async -> Result<HiringStageReceipt, APIProblem> {
        await hiringWrite(scope, key: key) { client in
            guard let stage = Components.Schemas.TransitionCandidateStageRequest.toStagePayload(
                rawValue: move.to.wireValue
            ) else { throw APIProblem(.invalid) }
            let data = try await client.transitionHiringCandidateStage(
                path: .init(id: move.candidateID.uuidString.lowercased()),
                body: .json(.init(
                    applicationId: move.applicationID.uuidString.lowercased(), toStage: stage, reason: move.reason
                ))
            ).ok.body.json.data
            let application = try AttendanceWire.id(data.applicationId)
            guard application == move.applicationID, data.toStage.rawValue == move.to.wireValue else {
                throw APIProblem(.unreachable)
            }
            return HiringStageReceipt(applicationID: application, from: HiringStage(data.fromStage), to: move.to)
        }
    }

    func createHiringRole(
        _ scope: SessionScope, key: UUID, _ fields: HiringRoleFields
    ) async -> Result<HiringRole, APIProblem> {
        await hiringWrite(scope, key: key) { client in
            guard let title = fields.title else { throw APIProblem(.invalid) }
            let data = try await client.createHiringRole(body: .json(.init(
                title: title, dept: fields.department, city: fields.city, seniority: fields.seniority,
                experience: fields.experience,
                priority: fields.priority.flatMap { .init(rawValue: $0.rawValue) }, vacancies: fields.vacancies,
                salaryMin: fields.salaryMin?.wireNumber, salaryMax: fields.salaryMax?.wireNumber,
                skills: fields.skills, deadline: fields.deadline
            ))).created.body.json.data
            return try HiringRole(data)
        }
    }

    func updateHiringRole(
        _ scope: SessionScope, key: UUID, id: UUID, _ fields: HiringRoleFields
    ) async -> Result<HiringRole, APIProblem> {
        await patchRole(scope, key: key, id: id, .init(
            title: fields.title, dept: fields.department, city: fields.city, seniority: fields.seniority,
            experience: fields.experience, priority: fields.priority.flatMap { .init(rawValue: $0.rawValue) },
            vacancies: fields.vacancies, salaryMin: fields.salaryMin?.wireNumber,
            salaryMax: fields.salaryMax?.wireNumber, skills: fields.skills, deadline: fields.deadline
        ))
    }

    /// Marks a role filled (`placed`) or opens it again. Archiving has its own call.
    func setHiringRoleStatus(
        _ scope: SessionScope, key: UUID, id: UUID, _ status: HiringRole.Status
    ) async -> Result<HiringRole, APIProblem> {
        guard let value = Components.Schemas.UpdateHiringRoleRequest.statusPayload(rawValue: status.rawValue) else {
            return .failure(APIProblem(.invalid))
        }
        return await patchRole(scope, key: key, id: id, .init(status: value))
    }

    func archiveHiringRole(_ scope: SessionScope, key: UUID, id: UUID) async -> Result<UUID, APIProblem> {
        await hiringWrite(scope, key: key) { client in
            let data = try await client.archiveHiringRole(path: .init(id: id.uuidString.lowercased()))
                .ok.body.json.data
            let archived = try AttendanceWire.id(data.id)
            guard archived == id else { throw APIProblem(.unreachable) }
            return archived
        }
    }

    func createHiringInterview(
        _ scope: SessionScope, key: UUID, _ draft: HiringInterviewDraft
    ) async -> Result<HiringInterview, APIProblem> {
        await hiringWrite(scope, key: key) { client in
            guard let kind = Components.Schemas.CreateHiringInterviewRequest.kindPayload(
                rawValue: draft.kind.wireValue
            ) else { throw APIProblem(.invalid) }
            let data = try await client.createHiringInterview(body: .json(.init(
                applicationId: draft.applicationID?.uuidString.lowercased(), title: draft.title, kind: kind,
                startsAt: draft.startsAt, endsAt: draft.endsAt, locationOrLink: draft.locationOrLink,
                roleTitle: draft.roleTitle, candidateName: draft.candidateName,
                candidateEmail: draft.candidateEmail
            ))).created.body.json.data
            return try HiringInterview(data)
        }
    }

    func updateHiringInterview(
        _ scope: SessionScope, key: UUID, id: UUID, _ change: HiringInterviewChange
    ) async -> Result<HiringInterview, APIProblem> {
        await hiringWrite(scope, key: key) { client in
            let body: Components.Schemas.UpdateHiringInterviewRequest = switch change {
            case let .reschedule(start, end, place): .init(startsAt: start, endsAt: end, locationOrLink: place)
            case .cancel: .init(status: .cancelled)
            case .completed: .init(status: .completed)
            case .noShow: .init(status: .no_show)
            }
            let data = try await client.updateHiringInterview(
                path: .init(id: id.uuidString.lowercased()), body: .json(body)
            ).ok.body.json.data
            let interview = try HiringInterview(data)
            guard interview.id == id else { throw APIProblem(.unreachable) }
            return interview
        }
    }

    func createHiringLink(
        _ scope: SessionScope, key: UUID, _ draft: HiringLinkDraft
    ) async -> Result<HiringLink, APIProblem> {
        await hiringWrite(scope, key: key) { client in
            let data = try await client.createHiringLink(body: .json(.init(
                roleId: draft.roleID.uuidString.lowercased(), label: draft.label, labelAr: draft.labelArabic,
                channel: draft.channel, isDefault: draft.isDefault
            ))).created.body.json.data
            return try HiringLink(data)
        }
    }
}

extension LiveAPI {
    private func patchRole(
        _ scope: SessionScope, key: UUID, id: UUID, _ body: Components.Schemas.UpdateHiringRoleRequest
    ) async -> Result<HiringRole, APIProblem> {
        await hiringWrite(scope, key: key) { client in
            let data = try await client.updateHiringRole(
                path: .init(id: id.uuidString.lowercased()), body: .json(body)
            ).ok.body.json.data
            let role = try HiringRole(data)
            guard role.id == id else { throw APIProblem(.unreachable) }
            return role
        }
    }

    /// The hiring contract declares no key parameter yet. It is sent anyway, so that a server that
    /// honors it saves a repeated request once.
    private func hiringWrite<Value: Sendable>(
        _ scope: SessionScope, key: UUID, _ operation: (Client) async throws -> Value
    ) async -> Result<Value, APIProblem> {
        await write(scope, key: key) { _, header in
            try await operation(network.generatedScopedClient(
                serverURL: serverURL, scope: scope, authorization: authorization, transport: transport,
                middlewares: [IdempotencyKeyMiddleware(key: header), ProblemMiddleware()]
            ))
        }
    }
}

private struct IdempotencyKeyMiddleware: ClientMiddleware {
    let key: String

    func intercept(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        var request = request
        if let name = HTTPField.Name("Idempotency-Key") {
            request.headerFields[name] = key
        }
        return try await next(request, body, baseURL)
    }
}

private extension Decimal {
    var wireNumber: Double {
        NSDecimalNumber(decimal: self).doubleValue
    }
}
