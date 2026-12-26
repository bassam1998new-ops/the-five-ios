import CoreNetwork
import Foundation

/// Scoped intake access and one pending CV registration per candidate.
extension CandidatesModel {
    var mayAddCandidate: Bool {
        intakeAbility.problem == nil && intakeAbility.value == true
    }

    @discardableResult
    func checkIntake() async -> APIProblem? {
        let problem = await intakeAbility.load(fresh: true) { [api, scope] in
            await api.canAddHiringCandidate(scope)
        }
        if let problem, problem.concernsSession { await tell(problem) }
        return problem
    }

    func cvModel(for candidate: UUID) -> CandidateCVModel {
        if let pending = cvModels[candidate] { return pending }
        let model = CandidateCVModel(parent: self, candidate: candidate)
        cvModels[candidate] = model
        return model
    }

    func pauseCV(_ candidate: UUID) {
        guard let cv = cvModels[candidate] else { return }
        cv.pause()
        if !cv.isBusy, cv.write.unconfirmedDraft == nil {
            cvModels[candidate] = nil
        }
    }
}
