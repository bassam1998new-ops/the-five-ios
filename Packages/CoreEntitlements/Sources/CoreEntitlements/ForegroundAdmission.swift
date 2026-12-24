import Foundation

/// A scene's explicit permission to mount protected UI. Returning to active is
/// not admission until the current foreground revalidation has finished.
public struct ForegroundAdmission: Equatable, Sendable {
    public private(set) var active = false
    public private(set) var canAdmit = false
    public private(set) var epoch = UUID()

    public init() {}

    @discardableResult
    public mutating func transition(active next: Bool) -> UUID? {
        guard active != next else { return nil }
        active = next
        canAdmit = false
        epoch = UUID()
        return active ? epoch : nil
    }

    @discardableResult
    public mutating func finish(_ ticket: UUID) -> Bool {
        guard active, epoch == ticket else { return false }
        canAdmit = true
        return true
    }
}
