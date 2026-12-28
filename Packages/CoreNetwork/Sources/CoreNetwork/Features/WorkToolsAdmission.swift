import Foundation

public extension LiveAPI {
    /// Keep the server as the sole actor/record authority; this copy only narrows the
    /// lifetime of existing generated HR operations at credential and transport boundaries.
    func workToolsAdmitted(_ permits: @escaping @MainActor @Sendable () -> Bool) -> LiveAPI {
        locallyAdmitted(permits)
    }
}
