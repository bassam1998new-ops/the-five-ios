import CoreNetwork

extension HRFeatureContext {
    /// The shell's current page lease fences generated calls (including retries and private downloads).
    /// Tests and preview contexts still use their existing synthetic admission.
    var managementAPI: LiveAPI {
        api.managementAdmitted { isCurrent() }
    }

    func reportManagementProblem(_ problem: APIProblem?) {
        guard isCurrent(), let problem, [.signedOut, .denied, .updateRequired].contains(problem.kind) else { return }
        report(problem)
    }
}
