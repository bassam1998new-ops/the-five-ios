import CoreNetwork
import Foundation
import Observation

/// One scorecard for a specific candidate application and one selected workspace template.
@MainActor
@Observable
final class ScorecardFormModel: Identifiable {
    nonisolated let id: UUID
    let candidateID: UUID
    let templates = LiveLoad<[ScorecardTemplate]>()
    let permission = LiveLoad<Bool>()
    private(set) var selectedTemplateID: UUID?
    private(set) var changedTemplate = false
    private(set) var checking = false
    private(set) var receiptID: UUID?
    private(set) var admissionProblem: APIProblem?
    /// Competency key to 1 through 5. A key left out is not scored.
    var scores: [String: Int] = [:]
    var notes: [String: String] = [:]
    var recommendation: Scorecard.Recommendation?
    let write: SafeWrite<ScorecardDraft, UUID>
    @ObservationIgnored private let parent: CandidatesModel

    init(candidates: CandidatesModel, candidate: UUID, application: UUID) {
        parent = candidates
        candidateID = candidate
        id = application
        let api = candidates.api
        let scope = candidates.scope
        write = SafeWrite { draft, key in await api.addScorecard(scope, key: key, draft) }
    }

    var template: ScorecardTemplate? {
        templates.value?.first { $0.id == selectedTemplateID }
    }

    var mayScore: Bool {
        admissionProblem == nil && permission.problem == nil && permission.value == true
    }

    var isLocked: Bool {
        checking || write.isSending || write.unconfirmedDraft != nil || write.isSaved
    }

    var canClose: Bool {
        !checking && !write.isSending
    }

    var hasWork: Bool {
        !scores.isEmpty || notes.values.contains { !HiringInput.clean($0).isEmpty } || recommendation != nil
    }

    var scored: Int {
        template?.competencies.filter { scores[$0.key] != nil }.count ?? 0
    }

    func isTooLong(_ competency: String) -> Bool {
        (notes[competency] ?? "").utf16.count > ScorecardDraft.noteLimit
    }

    func hasUnscoredNote(_ competency: String) -> Bool {
        scores[competency] == nil && !HiringInput.clean(notes[competency] ?? "").isEmpty
    }

    /// Nothing from the previous template carries into another, even when keys have the same name.
    func select(_ id: UUID?) {
        guard !isLocked, mayScore, templates.problem == nil,
              id == nil || templates.value?.contains(where: { $0.id == id }) == true,
              selectedTemplateID != id
        else { return }
        resetMarks()
        selectedTemplateID = id
        changedTemplate = false
        write.clear()
    }

    private func resetMarks() {
        scores = [:]
        notes = [:]
        recommendation = nil
    }

    /// Nil until the selected template, actual application permission and every mark are valid.
    var draft: ScorecardDraft? {
        guard mayScore, templates.problem == nil, let template else { return nil }
        let keys = Set(template.competencies.map(\.key))
        guard Set(scores.keys).isSubset(of: keys), Set(notes.keys).isSubset(of: keys),
              !keys.contains(where: { isTooLong($0) || hasUnscoredNote($0) })
        else { return nil }
        let marks = template.competencies.compactMap { competency -> ScorecardDraft.Mark? in
            guard let score = scores[competency.key] else { return nil }
            let note = HiringInput.clean(notes[competency.key] ?? "")
            return .init(competency: competency.key, score: score, note: note.nilIfEmpty)
        }
        let draft = ScorecardDraft(
            applicationID: id, templateID: template.id, marks: marks, recommendation: recommendation
        )
        return draft.isValid ? draft : nil
    }

    private func verifyPermission() async -> Bool {
        admissionProblem = await permission.load(fresh: true) { [parent, candidateID, id] in
            await parent.scorecardPermission(candidate: candidateID, application: id)
        }
        if let problem = admissionProblem {
            await parent.tell(problem)
            if problem.removesAccess || problem.kind == .notFound { await retire(problem) }
            return false
        }
        guard mayScore else {
            await retire(APIProblem(.denied))
            return false
        }
        return true
    }

    func load() async {
        guard !checking, !write.isSending, !write.isSaved else { return }
        checking = true
        defer { checking = false }
        guard await verifyPermission() else { return }
        // An uncertain send retains its immutable request, including the selected template.
        if write.unconfirmedDraft == nil { await refreshTemplates() }
    }

    private func refreshTemplates() async {
        let previous = template
        let previouslyChosen = selectedTemplateID != nil
        if let problem = await templates.load(fresh: false, { [api = parent.api, scope = parent.scope] in
            await api.scorecardTemplates(scope)
        }) {
            await parent.tell(problem)
            if problem.removesAccess { await retire(problem) }
            return
        }
        if previouslyChosen, template != previous {
            resetMarks()
            selectedTemplateID = nil
            changedTemplate = true
        } else if !previouslyChosen, !changedTemplate, let all = templates.value, all.count == 1 {
            selectedTemplateID = all.first?.id
        }
    }

    func send() async {
        guard !checking, !write.isSending, !write.isSaved,
              let sent = write.unconfirmedDraft ?? draft
        else { return }
        let pending = write.unconfirmedDraft != nil
        let reviewed = template
        checking = true
        defer { checking = false }
        guard await verifyPermission(), !Task.isCancelled else { return }
        if !pending {
            // Do not silently submit against a revised or deleted template.
            await refreshTemplates()
            guard let reviewed, template == reviewed, draft == sent else { return }
        }
        guard !Task.isCancelled else { return }
        receiptID = await write.send(sent)
        if let problem = write.problem {
            await parent.tell(problem)
            if problem.removesAccess {
                await retire(problem)
            } else if problem.kind == .conflict, write.unconfirmedDraft == nil {
                await refreshTemplates()
            }
        }
    }

    func edited() {
        write.clear()
    }

    func retire(_ problem: APIProblem) async {
        write.retire()
        admissionProblem = problem
        await permission.refuse(problem)
        await templates.refuse(problem)
        receiptID = nil
        selectedTemplateID = nil
        resetMarks()
    }
}

extension CandidatesModel {
    /// The current row canScore grant is independent of read access to the page or other applications.
    func scorecardPermission(candidate: UUID, application: UUID) async -> Result<Bool, APIProblem> {
        await api.hiringCandidate(scope, id: candidate).map { detail in
            let matching = detail.applications.filter { $0.id == application }
            guard matching.count == 1, let app = matching.first else { return false }
            return !detail.candidate.isArchived && !app.isArchived && app.canScore
        }
    }
}
