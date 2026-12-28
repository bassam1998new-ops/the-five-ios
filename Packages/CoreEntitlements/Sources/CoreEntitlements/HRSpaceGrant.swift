import CoreContracts
import Foundation

/// The pages one HR space may open, already decided from the server's permission record.
public struct HRSpaceGrant: Equatable, Sendable {
    public let space: HRSpace
    public let destinations: Set<HRSpaceDestination>

    public init(space: HRSpace, destinations: Set<HRSpaceDestination>) {
        self.space = space
        self.destinations = destinations
    }

    var isValid: Bool {
        destinations.allSatisfy { $0.space == space }
    }
}

public extension EntitlementSession {
    /// Management comes first. Empty once the session is out of date.
    func hrSpaces(at now: Date = .now) -> [HRSpace] {
        HRSpace.allCases.filter { !hrPages(in: $0, at: now).isEmpty }
    }

    func hrPages(in space: HRSpace, at now: Date = .now) -> [HRSpaceDestination] {
        let granted = hrSpaceGrant(for: space, at: now)?.destinations ?? []
        return HRSpaceDestination.ordered(for: space).filter(granted.contains)
    }
}
