public enum ProductDestination: Hashable, Sendable, CaseIterable {
    case home
    case ownLeave
}

/// A typed in-app destination. External URLs must be validated separately.
public enum AppRoute: Hashable, Sendable {
    case product(ProductID)
    case destination(ProductID, ProductDestination)
    case account
}
