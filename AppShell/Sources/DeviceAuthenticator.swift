import FeatureHR
import Foundation
#if canImport(LocalAuthentication)
import LocalAuthentication
#endif

/// Face ID or Touch ID, with the phone's passcode as fallback. The app never sees either.
struct DeviceAuthenticator: DeviceAuthenticating {
    func isAvailable() -> Bool {
        #if canImport(LocalAuthentication)
        var error: NSError?
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
        #else
        return false
        #endif
    }

    func authenticate(reason: String) async -> Bool {
        #if canImport(LocalAuthentication)
        // A new context each time, so an earlier pass is never reused.
        let context = LAContext()
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            return false
        }
        #else
        return false
        #endif
    }
}
