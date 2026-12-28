import CoreNetwork
import Foundation

extension SafeWrite {
    /// A write whose repeat reads before it sends: after a lost answer the change may already be there.
    /// `landed` answers the receipt when the server's records show the change, and nil when they do not.
    static func readingFirst(
        landed: @escaping @MainActor (Draft) async -> Result<Receipt?, APIProblem>,
        send: @escaping @MainActor (Draft, UUID) async -> Result<Receipt, APIProblem>
    ) -> SafeWrite {
        var sent: Set<UUID> = []
        return SafeWrite { draft, key in
            if !sent.insert(key).inserted {
                switch await landed(draft) {
                case let .success(receipt?): return .success(receipt)
                case .success(nil): break
                case let .failure(problem): return .failure(problem)
                }
            }
            return await send(draft, key)
        }
    }
}
