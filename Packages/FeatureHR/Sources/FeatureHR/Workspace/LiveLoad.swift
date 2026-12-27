import CoreNetwork
import Foundation
import Observation

/// One value read from the server. A refresh keeps the last value on screen, and says so when it fails.
@MainActor
@Observable
public final class LiveLoad<Value: Sendable> {
    public private(set) var value: Value?
    /// Why the latest read failed. With a `value`, that value may be out of date.
    public private(set) var problem: APIProblem?
    public private(set) var isLoading = false
    @ObservationIgnored private var ticket: UUID?

    public init() {}

    /// Only the newest read may change what is shown.
    /// - Parameter fresh: drops the old value first, for a different question such as another month.
    @discardableResult
    public func load(
        fresh: Bool = false, _ read: @MainActor () async -> Result<Value, APIProblem>
    ) async -> APIProblem? {
        let current = UUID()
        ticket = current
        isLoading = true
        if fresh {
            value = nil
            problem = nil
        }
        let result = await read()
        guard ticket == current else { return nil }
        isLoading = false
        // The page went away or a pull-to-refresh was let go. That is not a failure.
        if Task.isCancelled, value != nil {
            return nil
        }
        switch result {
        case let .success(next):
            value = next
            problem = nil
        case let .failure(failure):
            problem = failure
            // These answers mean the person may no longer see what is on screen.
            if [.denied, .signedOut, .notFound, .notAvailable].contains(failure.kind) {
                value = nil
            }
        }
        return problem
    }

    /// Invalidate the in-flight ticket and synchronously remove the previously admitted value.
    /// Late answers to that ticket cannot repopulate this load.
    public func retire(_ problem: APIProblem? = nil) {
        ticket = nil
        isLoading = false
        value = nil
        self.problem = problem
    }

    /// Shows a value the server just returned from a confirmed change.
    public func replace(_ next: Value) {
        ticket = nil
        isLoading = false
        value = next
        problem = nil
    }
}
