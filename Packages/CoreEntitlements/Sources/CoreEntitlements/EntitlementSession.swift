import CoreContracts
import Foundation

/// A credential-free identity fence, copied from the authoritative session owner.
public struct EntitlementScope: Equatable, Hashable, Sendable {
    public let userID: String
    public let sessionID: String
    public let organizationID: String
    public let personID: String
    public let generation: UUID

    public init(userID: String, sessionID: String, organizationID: String, personID: String, generation: UUID) {
        self.userID = userID
        self.sessionID = sessionID
        self.organizationID = organizationID
        self.personID = personID
        self.generation = generation
    }

    var isValid: Bool {
        [userID, sessionID, organizationID, personID].allSatisfy {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}

public enum ProductVisibility: Equatable, Sendable {
    case hidden
    case enabled
    /// Not navigable. This release has no approved locked-product presentation.
    case nonActionable
}

public struct EntitlementProductGrant: Equatable, Sendable {
    public let product: ProductID
    public let visibility: ProductVisibility
    public let linkedTo: Set<ProductID>

    public init(product: ProductID, visibility: ProductVisibility, linkedTo: Set<ProductID> = []) {
        self.product = product
        self.visibility = visibility
        self.linkedTo = linkedTo
    }
}

/// A typed snapshot from a verified authority adapter, never derived from role text.
/// The open-ended authority in today's generated SessionResponse cannot construct this snapshot.
public struct EntitlementSession: Equatable, Sendable {
    public let scope: EntitlementScope?
    public let validUntil: Date?
    private let products: [ProductID: EntitlementProductGrant]
    private let capabilities: Set<String>
    private let hrSpaceGrants: [HRSpace: HRSpaceGrant]
    private let valid: Bool

    /// The default snapshot denies everything.
    public init() {
        scope = nil
        validUntil = nil
        products = [:]
        capabilities = []
        hrSpaceGrants = [:]
        valid = false
    }

    public init(
        scope: EntitlementScope,
        validUntil: Date,
        products: [EntitlementProductGrant],
        capabilities: Set<String>,
        hrSpaceGrants: [HRSpaceGrant] = []
    ) {
        self.scope = scope
        self.validUntil = validUntil
        var byProduct: [ProductID: EntitlementProductGrant] = [:]
        var duplicate = false
        for grant in products {
            let previous = byProduct.updateValue(grant, forKey: grant.product)
            duplicate = duplicate || previous != nil
        }
        self.products = byProduct
        self.capabilities = capabilities
        var bySpace: [HRSpace: HRSpaceGrant] = [:]
        var validSpaces = true
        for grant in hrSpaceGrants {
            let previous = bySpace.updateValue(grant, forKey: grant.space)
            validSpaces = validSpaces && previous == nil && grant.isValid
        }
        self.hrSpaceGrants = bySpace
        valid = scope.isValid && !duplicate && validSpaces && !capabilities.contains {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    /// The same computed authority content, ignoring only a renewed expiration deadline.
    public func hasSameGrants(as other: Self) -> Bool {
        scope == other.scope && products == other.products && capabilities == other.capabilities
            && hrSpaceGrants == other.hrSpaceGrants && valid == other.valid
    }

    public func isValid(at now: Date = .now) -> Bool {
        valid && (validUntil.map { now < $0 } ?? false)
    }

    public func can(_ capability: String, at now: Date = .now) -> Bool {
        isValid(at: now) && !capability.isEmpty && capabilities.contains(capability)
    }

    public func visibility(of product: ProductID, at now: Date = .now) -> ProductVisibility {
        guard isValid(at: now) else {
            return .hidden
        }
        return products[product]?.visibility ?? .hidden
    }

    /// Separate, explicit HR space authority. Missing or hidden authority denies all spaces.
    public func hrSpaceGrant(for space: HRSpace, at now: Date = .now) -> HRSpaceGrant? {
        guard visibility(of: .hr, at: now) == .enabled else { return nil }
        return hrSpaceGrants[space]
    }

    public func isLinked(_ product: ProductID, with other: ProductID, at now: Date = .now) -> Bool {
        guard product != other,
              visibility(of: product, at: now) == .enabled,
              visibility(of: other, at: now) == .enabled
        else {
            return false
        }
        // Until the link direction contract is typed, require both explicit relationships.
        return products[product]?.linkedTo.contains(other) == true
            && products[other]?.linkedTo.contains(product) == true
    }
}
