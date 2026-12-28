import CoreContracts
import CoreNetwork

extension HRFeatureContext {
    func admitsOwn(_ destination: EmployeeSpaceDestination, requiring required: Set<HRServerFeature> = []) -> Bool {
        isCurrent() && space == .employee && employeeID != nil && can(.employee(destination))
            && required.allSatisfy { has($0) }
    }

    func ownAPI(
        _ destination: EmployeeSpaceDestination, requiring required: Set<HRServerFeature> = [],
        whileAdmitted additional: @escaping @MainActor @Sendable () -> Bool = { true }
    ) -> LiveAPI {
        api.employeeFeature { self.admitsOwn(destination, requiring: required) && additional() }
    }
}
