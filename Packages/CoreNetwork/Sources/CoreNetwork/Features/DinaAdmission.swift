import Foundation
import OpenAPIURLSession

public extension LiveAPI {
    /// The same authenticated API with a last-mile local route fence. Neither the current session's
    /// authority nor the server's feature rules are changed. Streaming retains its long timeout.
    func dinaAdmitted(
        streaming: Bool = false, whileAdmitted permits: @escaping @MainActor @Sendable () -> Bool
    ) -> LiveAPI {
        let source = streaming && transport is URLSessionTransport
            ? LiveAPI(serverURL: serverURL, network: network, authorization: authorization,
                      transport: LiveTransport.answers)
            : self
        return source.locallyAdmitted(permits)
    }
}
