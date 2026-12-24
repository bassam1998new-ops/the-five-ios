import CoreContracts
import Foundation

/// Exact server capability names must come from a verified contract adapter.
public struct RouteCapability: Equatable, Sendable {
    public let route: AppRoute
    public let capability: String

    public init(route: AppRoute, capability: String) {
        self.route = route
        self.capability = capability
    }
}

public struct AppRoutingPolicy: Equatable, Sendable {
    private let releasedProducts: [ProductID]
    private let routes: [RouteCapability]

    public init(releasedProducts: [ProductID], routes: [RouteCapability]) {
        self.releasedProducts = releasedProducts
        self.routes = routes
    }

    /// The generated authority object has no typed grants yet. Do not enable guessed routes.
    public static let unverified = Self(releasedProducts: [], routes: [])

    public func permittedRoutes(for product: ProductID, session: EntitlementSession, at now: Date) -> [AppRoute] {
        guard product != .finance,
              releasedProducts.contains(product),
              session.visibility(of: product, at: now) == .enabled
        else {
            return []
        }
        // A duplicate mapping is ambiguous and must not authorize a destination.
        var seen: Set<AppRoute> = []
        let matching = routes.filter { grant in
            if case let .destination(owner, _) = grant.route {
                return owner == product
            }
            return false
        }
        let duplicates = Set(matching.compactMap { seen.insert($0.route).inserted ? nil : $0.route })
        return matching.compactMap { grant in
            guard !duplicates.contains(grant.route), session.can(grant.capability, at: now) else {
                return nil
            }
            return grant.route
        }
    }

    public func permittedProducts(session: EntitlementSession, at now: Date) -> [ProductID] {
        var seen: Set<ProductID> = []
        return releasedProducts.filter {
            seen.insert($0).inserted && !permittedRoutes(for: $0, session: session, at: now).isEmpty
        }
    }
}

public enum AuthenticatedShellState: Equatable, Sendable {
    case signedOut
    case loading
    case unavailable
    case noProduct
    case ready
}

/// A single product/tab coordinator. No feature imports and no fallback to a role, guessed grant, or fixture.
public struct AppRouter: Equatable, Sendable {
    public private(set) var store = EntitlementStore()
    public private(set) var currentProduct: ProductID?
    private var currentRoute: AppRoute?
    public private(set) var navigationEpoch = UUID()
    public private(set) var refusedRoute = false
    private let policy: AppRoutingPolicy

    public init(policy: AppRoutingPolicy = .unverified) {
        self.policy = policy
    }

    public var refreshDeadline: Date? {
        guard case let .ready(session) = store.state else {
            return nil
        }
        return session.validUntil
    }

    public mutating func setScope(_ scope: EntitlementScope?) {
        guard store.scope != scope else {
            return
        }
        store.setScope(scope)
        clearNavigation()
    }

    public mutating func invalidate() {
        store.invalidate()
        clearNavigation()
    }

    public mutating func beginRefresh() -> EntitlementRefresh? {
        clearNavigation()
        return store.beginRefresh()
    }

    @discardableResult
    public mutating func accept(
        _ snapshot: EntitlementSession,
        for ticket: EntitlementRefresh,
        at now: Date = .now
    ) -> Bool {
        guard store.accept(snapshot, for: ticket, at: now) else {
            return false
        }
        clearNavigation()
        if let product = availableProducts(at: now).first {
            selectProduct(product, at: now)
        }
        return true
    }

    @discardableResult
    public mutating func fail(for ticket: EntitlementRefresh) -> Bool {
        guard store.fail(for: ticket) else {
            return false
        }
        clearNavigation()
        return true
    }

    @discardableResult
    public mutating func expire(at now: Date = .now) -> Bool {
        guard store.expire(at: now) else {
            return false
        }
        clearNavigation()
        return true
    }

    public func availableProducts(at now: Date = .now) -> [ProductID] {
        guard let session = store.session(at: now) else {
            return []
        }
        return policy.permittedProducts(session: session, at: now)
    }

    public func availableRoutes(at now: Date = .now) -> [AppRoute] {
        guard let currentProduct,
              let session = store.session(at: now),
              availableProducts(at: now).contains(currentProduct)
        else {
            return []
        }
        return policy.permittedRoutes(for: currentProduct, session: session, at: now) + [.account]
    }

    public func visibleRoute(at now: Date = .now) -> AppRoute? {
        guard let currentRoute, availableRoutes(at: now).contains(currentRoute) else {
            return nil
        }
        return currentRoute
    }

    public func shellState(at now: Date = .now) -> AuthenticatedShellState {
        switch store.state {
        case .signedOut: .signedOut
        case .loading: .loading
        case .unavailable: .unavailable
        case .ready:
            if store.session(at: now) == nil {
                .unavailable
            } else if availableProducts(at: now).isEmpty {
                .noProduct
            } else {
                .ready
            }
        }
    }

    /// Product selection is explicit. A cross-product destination additionally needs an explicit link.
    @discardableResult
    public mutating func open(_ route: AppRoute, at now: Date = .now) -> Bool {
        guard let session = store.session(at: now) else {
            return refuse()
        }
        switch route {
        case let .product(product):
            guard availableProducts(at: now).contains(product) else {
                return refuse()
            }
            if currentProduct != product {
                selectProduct(product, at: now)
            }
        case let .destination(product, _):
            guard policy.permittedRoutes(for: product, session: session, at: now).contains(route) else {
                return refuse()
            }
            if currentProduct != product {
                guard let currentProduct, session.isLinked(currentProduct, with: product, at: now) else {
                    return refuse()
                }
                selectProduct(product, at: now)
            }
            currentRoute = route
        case .account:
            guard availableRoutes(at: now).contains(.account) else {
                return refuse()
            }
            currentRoute = .account
        }
        refusedRoute = false
        return true
    }

    /// No URL scheme, universal link or externally supplied route is registered in this slice.
    public mutating func refuseUnverifiedLink() {
        refusedRoute = true
    }

    public mutating func dismissRefusal() {
        refusedRoute = false
    }

    private mutating func selectProduct(_ product: ProductID, at now: Date) {
        guard let session = store.session(at: now) else {
            return
        }
        currentProduct = product
        currentRoute = policy.permittedRoutes(for: product, session: session, at: now).first
        navigationEpoch = UUID()
    }

    private mutating func clearNavigation() {
        currentProduct = nil
        currentRoute = nil
        refusedRoute = false
        navigationEpoch = UUID()
    }

    private mutating func refuse() -> Bool {
        refusedRoute = true
        return false
    }
}
