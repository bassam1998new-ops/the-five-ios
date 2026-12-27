import Foundation

public extension LiveAPI {
    /// A locally admitted copy for the employee page; the original actor, server scope and
    /// credential owner remain unchanged. Every credential step and wire attempt is fenced.
    func employeeFeature(whileAdmitted: @escaping @MainActor @Sendable () -> Bool) -> LiveAPI {
        locallyAdmitted(whileAdmitted)
    }
}
