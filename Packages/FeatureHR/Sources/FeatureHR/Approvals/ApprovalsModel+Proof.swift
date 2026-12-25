import CoreNetwork
import Foundation

extension ApprovalsModel {
    /// The request for proof whose files this person may open. A correction is only listed to
    /// someone who may decide it.
    func proofToOpen(_ item: ApprovalItem) -> EvidenceRequest? {
        guard opensProof, case let .correction(request) = item else { return nil }
        return request.evidence
    }

    func proofReview(_ correction: UUID) -> ProofReviewModel {
        ProofReviewModel(correction: correction, api: api, scope: scope, report: report)
    }
}
