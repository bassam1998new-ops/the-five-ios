import CoreNetwork

extension HRFeatureContext {
    /// The shell's current nonresurrecting route lease includes feature and space admission.
    /// Never reuse this copy to expose a destination that the shell did not grant.
    var currentWorkAPI: LiveAPI {
        api.workToolsAdmitted { self.isCurrent() }
    }

    func noteWorkProblem(_ problem: APIProblem?) {
        guard isCurrent() else { return }
        noteEmployeeProblem(problem)
    }
}
