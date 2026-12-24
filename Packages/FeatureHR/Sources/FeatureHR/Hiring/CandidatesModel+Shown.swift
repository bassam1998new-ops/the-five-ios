import CoreNetwork
import Foundation

/// What the list and the board show of what was read.
extension CandidatesModel {
    var rows: [HiringCandidate] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return (list.value?.candidates ?? []).filter { candidate in
            candidate.isArchived == showsArchived && matches(candidate, text) && matchesFilters(candidate)
        }
    }

    private func matches(_ candidate: HiringCandidate, _ text: String) -> Bool {
        let values = [candidate.name, candidate.title, candidate.company, candidate.city, candidate.email]
        return text.isEmpty || (values + candidate.skills).contains { $0?.localizedStandardContains(text) == true }
    }

    private func matchesFilters(_ candidate: HiringCandidate) -> Bool {
        guard stageFilter != nil || roleFilter != nil else { return true }
        return (applications[candidate.id] ?? []).contains { application in
            !application.isArchived && (stageFilter == nil || application.stage == stageFilter)
                && (roleFilter == nil || application.roleID == roleFilter)
        }
    }

    private var board: [Entry] {
        indexed.filter { !$0.isArchived }.flatMap { candidate in
            (applications[candidate.id] ?? [])
                .filter { !$0.isArchived && (roleFilter == nil || $0.roleID == roleFilter) }
                .map { Entry(candidate: candidate, application: $0) }
        }
    }

    /// The known stages, then any the server added that someone is in.
    var stages: [HiringStage] {
        let extra = Set(board.map(\.application.stage)).subtracting(HiringStage.known)
        return HiringStage.known + extra.sorted { $0.wireValue < $1.wireValue }
    }

    func entries(_ stage: HiringStage) -> [Entry] {
        board.filter { $0.application.stage == stage }
            .sorted { $0.application.enteredStageAt > $1.application.enteredStageAt }
    }

    func roleTitle(_ id: UUID) -> String? {
        roles.value?.roles.first { $0.id == id }?.title
    }

    func candidate(_ id: UUID) -> HiringCandidate? {
        if let value = detail.value, value.candidate.id == id {
            return value.candidate
        }
        return list.value?.candidates.first { $0.id == id }
    }
}
