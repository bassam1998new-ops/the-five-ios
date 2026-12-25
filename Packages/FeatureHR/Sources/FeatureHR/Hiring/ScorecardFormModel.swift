import CoreNetwork
import Foundation
import Observation

/// One scorecard being filled in from the workspace's template.
@MainActor
@Observable
final class ScorecardFormModel: Identifiable {
    nonisolated let id: UUID
    let templates = LiveLoad<[ScorecardTemplate]>()
    /// Competency key to 1 through 5. A key left out is not scored.
    var scores: [String: Int] = [:]
    var notes: [String: String] = [:]
    var recommendation: Scorecard.Recommendation?
    let write: SafeWrite<ScorecardDraft, UUID>
    @ObservationIgnored private let parent: CandidatesModel

    init(candidates: CandidatesModel, application: UUID) {
        parent = candidates
        id = application
        let api = candidates.api
        let scope = candidates.scope
        write = SafeWrite { draft, key in await api.addScorecard(scope, key: key, draft) }
    }

    /// The website scores with the first one.
    var template: ScorecardTemplate? {
        templates.value?.first
    }

    var isLocked: Bool {
        write.isSending || write.unconfirmedDraft != nil
    }

    var scored: Int {
        template?.competencies.filter { scores[$0.key] != nil }.count ?? 0
    }

    func isTooLong(_ competency: String) -> Bool {
        (notes[competency] ?? "").utf16.count > ScorecardDraft.noteLimit
    }

    /// Nil until the card can be sent.
    var draft: ScorecardDraft? {
        guard let template else { return nil }
        let marks = template.competencies.compactMap { competency -> ScorecardDraft.Mark? in
            guard let score = scores[competency.key] else { return nil }
            let note = HiringInput.clean(notes[competency.key] ?? "")
            return .init(competency: competency.key, score: score, note: note.isEmpty ? nil : note)
        }
        guard !marks.isEmpty, !template.competencies.contains(where: { isTooLong($0.key) }) else { return nil }
        return ScorecardDraft(
            applicationID: id, templateID: template.id, marks: marks, recommendation: recommendation
        )
    }

    func load() async {
        if let problem = await templates.load({ [api = parent.api, scope = parent.scope] in
            await api.scorecardTemplates(scope)
        }) {
            await parent.tell(problem)
        }
    }

    func send() async {
        guard let next = write.unconfirmedDraft ?? draft else { return }
        await write.send(next)
        guard let problem = write.problem else { return }
        await parent.tell(problem)
        // The template changed or went away: show what there is to score now.
        if problem.kind == .conflict {
            await load()
        }
    }

    func edited() {
        write.clear()
    }
}
