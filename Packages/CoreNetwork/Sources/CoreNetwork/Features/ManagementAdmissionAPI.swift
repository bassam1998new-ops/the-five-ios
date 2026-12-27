/// A feature-local restriction on existing generated Management operations. This does not
/// grant any permission; the original session owner, credential and server remain authoritative.
public extension LiveAPI {
    @MainActor
    func managementAdmitted(whileCurrent permits: @escaping @MainActor @Sendable () -> Bool) -> LiveAPI {
        locallyAdmitted(permits)
    }
}
