import CoreContracts
import Foundation

public enum HRSpaceAccess: Equatable, Sendable {
    case unknown
    case denied
    case granted
}

/// Distinguishes explicit unlinked shared-space eligibility from verified personal employment.
/// Neither a person ID nor a role can construct the linked value.
public enum HREmployeeIdentity: Equatable, Sendable {
    case unknown
    case unlinked
    case linked(employeeID: UUID)
}

/// A separate all-company Home pulse decision, not a consequence of space or team access.
public enum EmployeeOrganizationPulseAccess: Equatable, Sendable {
    case unknown
    case denied
    case verifiedOrganization
}

/// Credential-free, projected authority. These types are not a wire contract and are never
/// inferred from role names, a logged-in identity, or legacy product capabilities.
public struct HRSpaceGrant: Equatable, Sendable {
    public let space: HRSpace
    public let access: HRSpaceAccess
    public let destinations: Set<HRSpaceDestination>
    public let employeeIdentity: HREmployeeIdentity
    public let organizationPulseAccess: EmployeeOrganizationPulseAccess

    public init(
        space: HRSpace,
        access: HRSpaceAccess,
        destinations: Set<HRSpaceDestination> = [],
        employeeIdentity: HREmployeeIdentity = .unknown,
        organizationPulseAccess: EmployeeOrganizationPulseAccess = .unknown
    ) {
        self.space = space
        self.access = access
        self.destinations = destinations
        self.employeeIdentity = employeeIdentity
        self.organizationPulseAccess = organizationPulseAccess
    }

    var isValid: Bool {
        guard destinations.allSatisfy({ $0.space == space }) else { return false }
        if access != .granted {
            return destinations.isEmpty && employeeIdentity == .unknown
                && organizationPulseAccess != .verifiedOrganization
        }
        if space == .management {
            return employeeIdentity == .unknown && organizationPulseAccess == .unknown
        }
        if organizationPulseAccess == .verifiedOrganization {
            return employeeIdentity != .unknown && destinations.contains(.employee(.home))
        }
        return true
    }
}

/// Local implementation readiness intersects authoritative space and destination grants.
/// Explicitly eligible unlinked staff keep the reviewed shared Home/Me experience.
public struct HRSpaceRoutingPolicy: Equatable, Sendable {
    private let implementedRoutes: Set<HRSpaceDestination>

    public init(implementedRoutes: Set<HRSpaceDestination> = []) {
        self.implementedRoutes = implementedRoutes
    }

    public static let unverified = Self()

    public func permittedRoutes(
        for space: HRSpace,
        in session: EntitlementSession,
        at now: Date = .now
    ) -> [HRSpaceDestination] {
        guard let grant = session.hrSpaceGrant(for: space, at: now), grant.access == .granted else {
            return []
        }
        let routes = HRSpaceDestination.ordered(for: space).filter {
            implementedRoutes.contains($0) && grant.destinations.contains($0)
        }
        switch space {
        case .management:
            // The owner's landing rule is actual Management dashboard access, not a role
            // or permission to enter a different management section.
            return routes.contains(.management(.home)) ? routes : []
        case .employee:
            switch grant.employeeIdentity {
            case .linked: return routes
            case .unlinked:
                return routes.filter { !$0.requiresVerifiedEmployee }
            case .unknown: return []
            }
        }
    }

    public func permittedSpaces(in session: EntitlementSession, at now: Date = .now) -> [HRSpace] {
        // Explicit Management-first order. Employee-only goes directly into Employee Space.
        [HRSpace.management, .employee].filter { !permittedRoutes(for: $0, in: session, at: now).isEmpty }
    }
}
