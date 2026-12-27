import CoreNetwork
import Foundation

extension ApprovalsModel {
    /// Existing correction proof only, bound to the exact fresh waiting row and feature.
    func proofToOpen(_ item: ApprovalItem) -> EvidenceRequest? {
        guard opensProof, currentItem(item.id) == item, case let .correction(request) = item else { return nil }
        return request.evidence
    }

    func proofReview(_ correction: UUID) -> ProofReviewModel {
        if let existing = proofModels[correction] { return existing }
        let id = ApprovalItem.ID(kind: .attendance, id: correction)
        let current: @MainActor @Sendable () -> Bool = { [weak self] in
            guard let self, let item = self.currentItem(id) else { return false }
            return self.proofToOpen(item) != nil
        }
        let model = ProofReviewModel(
            correction: correction, api: api.managementAdmitted(whileCurrent: current),
            scope: scope, report: report, isCurrent: current
        )
        proofModels[correction] = model
        return model
    }

    func retireMissingProofs() {
        let missing = proofModels.keys.filter { id in
            guard let item = currentItem(.init(kind: .attendance, id: id)) else { return true }
            return proofToOpen(item) == nil
        }
        for id in missing { proofModels.removeValue(forKey: id)?.retire() }
        // A previously open service proof belongs only to its still-admitted row.
        if let id = requestProof.presentedID,
           currentItem(.init(kind: .service, id: id)) == nil {
            requestProof.invalidateScoped()
        }
    }
}
