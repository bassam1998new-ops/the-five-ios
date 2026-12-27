import CoreNetwork

extension HRFeatureContext {
    /// This page already has a shell route lease. Keep that lease and its original feature at
    /// each credential/transport boundary, without deriving any authority from a role or title.
    func businessAccess(_ feature: HRServerFeature) -> BusinessPageAccess {
        api.businessPageAccess(scope) { self.has(feature) }
    }

    /// Local retirement is not an account failure. Do not report an old page's result to a new root.
    func noteBusinessProblem(_ problem: APIProblem?) {
        guard isCurrent() else { return }
        noteEmployeeProblem(problem)
    }
}

extension APIProblem {
    var endsBusinessRead: Bool {
        [.denied, .signedOut, .notFound, .notAvailable, .updateRequired].contains(kind)
    }
}
