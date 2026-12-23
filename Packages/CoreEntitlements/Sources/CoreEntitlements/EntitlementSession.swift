import CoreContracts

public struct EntitlementSession: Sendable {
    public init() {}

    public func can(_ capability: String) -> Bool {
        guard !capability.isEmpty else {
            return false
        }
        return false
    }

    public func isLinked(_ product: ProductID, with other: ProductID) -> Bool {
        guard product != other else {
            return false
        }
        return false
    }
}
