import CoreNetwork
import Foundation
import Observation

/// One candidate's notes and the writes on their record.
@MainActor
@Observable
final class CandidateRecordModel {
    let candidate: UUID
    let notes = LiveLoad<[CandidateNote]>()
    let note: SafeWrite<CandidateNoteDraft, UUID>
    let addition: SafeWrite<CandidateRoleAddition, UUID>
    let archive: SafeWrite<CandidateArchiveChange, UUID>
    var text = ""
    var audience = CandidateNote.Audience.team

    @ObservationIgnored private let api: LiveAPI
    @ObservationIgnored private let parent: CandidatesModel

    init(candidates: CandidatesModel, candidate: UUID) {
        self.candidate = candidate
        parent = candidates
        api = candidates.api
        let scope = candidates.scope
        note = SafeWrite { [api] draft, key in await api.addCandidateNote(scope, key: key, draft) }
        addition = SafeWrite { [api] draft, key in await api.addCandidateToRole(scope, key: key, draft) }
        archive = SafeWrite { [api] draft, key in await api.changeCandidateArchive(scope, key: key, draft) }
    }

    /// Nil until the note can be sent.
    var draft: CandidateNoteDraft? {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, body.utf16.count <= CandidateNoteDraft.limit else { return nil }
        return CandidateNoteDraft(candidateID: candidate, text: body, audience: audience)
    }

    /// Open roles the candidate is not on yet.
    var openRoles: [HiringRole] {
        let taken = Set(parent.detail.value?.applications.map(\.roleID) ?? [])
        return parent.roles.value?.roles.filter { $0.status == .open && !taken.contains($0.id) } ?? []
    }

    func load() async {
        if let problem = await notes.load({ [api, scope = parent.scope, candidate] in
            await api.candidateNotes(scope, candidate: candidate)
        }) {
            await parent.tell(problem)
        }
    }

    func sendNote() async {
        guard let next = note.unconfirmedDraft ?? draft else { return }
        await note.send(next)
        if note.isSaved {
            text = ""
            await load()
        } else if let problem = note.problem {
            await parent.tell(problem)
        }
    }

    func add(to role: UUID) async {
        await addition.send(addition.unconfirmedDraft ?? CandidateRoleAddition(candidateID: candidate, roleID: role))
        if addition.isSaved {
            await parent.open(candidate, fresh: false)
        } else if let problem = addition.problem {
            await parent.tell(problem)
        }
    }

    /// After a change that was confirmed later, by checking.
    func reload() async {
        await parent.reloadAfterChange(candidate)
    }

    func setArchived(_ isArchived: Bool) async {
        let change = CandidateArchiveChange(candidateID: candidate, isArchived: isArchived)
        await archive.send(archive.unconfirmedDraft ?? change)
        if archive.isSaved {
            await reload()
        } else if let problem = archive.problem {
            await parent.tell(problem)
        }
    }
}
