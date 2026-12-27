import CoreAuth
import Foundation

/// Each new action gets a key; after a lost stage answer, read the application rather than sending a new action.
public extension LiveAPI {
    func moveCandidate(
        _ scope: SessionScope, _ move: HiringStageMove
    ) async -> Result<HiringStageReceipt, APIProblem> {
        await writeOnce(scope) { client, key in
            guard let stage = Components.Schemas.TransitionCandidateStageRequest.toStagePayload(
                rawValue: move.to.wireValue
            ) else { throw APIProblem(.invalid) }
            let data = try await client.transitionHiringCandidateStage(
                path: .init(id: move.candidateID.uuidString.lowercased()),
                headers: .init(Idempotency_hyphen_Key: key), body: .json(.init(
                    applicationId: move.applicationID.uuidString.lowercased(), toStage: stage, reason: move.reason,
                    notifyCandidate: move.notifyCandidate
                ))
            ).ok.body.json.data
            let application = try AttendanceWire.id(data.applicationId)
            let candidate = try AttendanceWire.id(data.candidateId)
            guard candidate == move.candidateID, application == move.applicationID,
                  data.toStage.rawValue == move.to.wireValue, data.fromStage == move.from.wireValue
            else {
                throw APIProblem(.unreachable)
            }
            return HiringStageReceipt(applicationID: application, from: HiringStage(data.fromStage), to: move.to)
        }
    }

    func createHiringRole(
        _ scope: SessionScope, key: UUID = UUID(), _ fields: HiringRoleFields
    ) async -> Result<HiringRole, APIProblem> {
        await write(scope, key: key) { client, key in
            guard let title = fields.title else { throw APIProblem(.invalid) }
            let data = try await client.createHiringRole(headers: .init(Idempotency_hyphen_Key: key), body: .json(.init(
                title: title, dept: fields.department, city: fields.city, seniority: fields.seniority,
                experience: fields.experience,
                priority: fields.priority.flatMap { .init(rawValue: $0.rawValue) }, vacancies: fields.vacancies,
                salaryMin: fields.salaryMin.map(HiringWire.number), salaryMax: fields.salaryMax.map(HiringWire.number),
                skills: fields.skills, deadline: fields.deadline
            ))).created.body.json.data
            return try HiringRole(data)
        }
    }

    func updateHiringRole(
        _ scope: SessionScope, key: UUID = UUID(), id: UUID, _ fields: HiringRoleFields
    ) async -> Result<HiringRole, APIProblem> {
        let texts = [
            "dept": fields.department, "city": fields.city, "seniority": fields.seniority,
            "experience": fields.experience,
        ]
        let emptied = texts.filter { $0.value?.isEmpty == true }.keys
        return await patchRole(scope, key: key, id: id, .init(
            title: fields.title, dept: fields.department, city: fields.city, seniority: fields.seniority,
            experience: fields.experience, priority: fields.priority.flatMap { .init(rawValue: $0.rawValue) },
            vacancies: fields.vacancies, salaryMin: fields.salaryMin.map(HiringWire.number),
            salaryMax: fields.salaryMax.map(HiringWire.number), skills: fields.skills, deadline: fields.deadline
        ), nulls: Set(emptied).union(fields.removed.map(\.rawValue)))
    }

    /// Marks a role filled (`placed`) or opens it again. Archiving has its own call.
    func setHiringRoleStatus(
        _ scope: SessionScope, key: UUID = UUID(), id: UUID, _ status: HiringRole.Status
    ) async -> Result<HiringRole, APIProblem> {
        guard let value = Components.Schemas.UpdateHiringRoleRequest.statusPayload(rawValue: status.rawValue) else {
            return .failure(APIProblem(.invalid))
        }
        return await patchRole(scope, key: key, id: id, .init(status: value))
    }

    func archiveHiringRole(_ scope: SessionScope, key: UUID = UUID(), id: UUID) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, key in
            let data = try await client.archiveHiringRole(
                path: .init(id: id.uuidString.lowercased()),
                headers: .init(Idempotency_hyphen_Key: key)
            )
            .ok.body.json.data
            let archived = try AttendanceWire.id(data.id)
            guard archived == id else { throw APIProblem(.unreachable) }
            return archived
        }
    }

    func createHiringInterview(
        _ scope: SessionScope, key: UUID = UUID(), _ draft: HiringInterviewDraft
    ) async -> Result<HiringInterview, APIProblem> {
        await write(scope, key: key) { client, key in
            guard let kind = Components.Schemas.CreateHiringInterviewRequest.kindPayload(
                rawValue: draft.kind.wireValue
            ) else { throw APIProblem(.invalid) }
            let data = try await client.createHiringInterview(
                headers: .init(Idempotency_hyphen_Key: key),
                body: .json(.init(
                    applicationId: draft.applicationID?.uuidString.lowercased(), title: draft.title, kind: kind,
                    startsAt: draft.startsAt, endsAt: draft.endsAt, locationOrLink: draft.locationOrLink,
                    roleTitle: draft.roleTitle, candidateName: draft.candidateName,
                    candidateEmail: draft.candidateEmail
                ))
            ).created.body.json.data
            return try HiringInterview(data)
        }
    }

    func updateHiringInterview(
        _ scope: SessionScope, id: UUID, _ change: HiringInterviewChange
    ) async -> Result<HiringInterview, APIProblem> {
        await updateHiringInterview(scope, key: UUID(), id: id, application: nil, change)
    }

    /// Same key and body for one reviewed interview change, scoped to the exact application when supplied.
    func updateHiringInterview(
        _ scope: SessionScope, key: UUID, id: UUID, application: UUID?, _ change: HiringInterviewChange
    ) async -> Result<HiringInterview, APIProblem> {
        let result = await write(scope, key: key) { client, header in
            let body: Components.Schemas.UpdateHiringInterviewRequest = switch change {
            case let .reschedule(start, end, place): .init(startsAt: start, endsAt: end, locationOrLink: place)
            case .cancel: .init(status: .cancelled)
            case .completed: .init(status: .completed)
            case .noShow: .init(status: .no_show)
            }
            var nulls: Set<String> = []
            if case let .reschedule(_, _, place) = change, place.isEmpty {
                nulls = ["locationOrLink"]
            }
            let data = try await ExplicitNull.sending(nulls) {
                try await client.updateHiringInterview(
                    path: .init(id: id.uuidString.lowercased()), headers: .init(Idempotency_hyphen_Key: header),
                    body: .json(body)
                ).ok.body.json.data
            }
            let interview = try HiringInterview(data)
            guard interview.id == id, application == nil || interview.applicationID == application else {
                throw APIProblem(.unreachable)
            }
            return interview
        }
        // Do not publish a receipt after a local account/workspace retirement.
        guard await authorization.owns(scope) else { return .failure(.init(.signedOut)) }
        return result
    }

    func createHiringLink(
        _ scope: SessionScope, key: UUID = UUID(), _ draft: HiringLinkDraft
    ) async -> Result<HiringLink, APIProblem> {
        await write(scope, key: key) { client, key in
            let data = try await client.createHiringLink(headers: .init(Idempotency_hyphen_Key: key), body: .json(.init(
                roleId: draft.roleID.uuidString.lowercased(), label: draft.label, labelAr: draft.labelArabic,
                channel: draft.channel, isDefault: draft.isDefault
            ))).created.body.json.data
            return try HiringLink(data)
        }
    }
}

extension LiveAPI {
    private func patchRole(
        _ scope: SessionScope, key: UUID, id: UUID, _ body: Components.Schemas.UpdateHiringRoleRequest,
        nulls: Set<String> = []
    ) async -> Result<HiringRole, APIProblem> {
        await write(scope, key: key) { client, key in
            let data = try await ExplicitNull.sending(nulls) {
                try await client.updateHiringRole(
                    path: .init(id: id.uuidString.lowercased()), headers: .init(Idempotency_hyphen_Key: key),
                    body: .json(body)
                ).ok.body.json.data
            }
            let role = try HiringRole(data)
            guard role.id == id else { throw APIProblem(.unreachable) }
            return role
        }
    }
}
