import CoreAuth
import CoreContracts
import CoreNetwork
import CoreObservability
import FeatureHR
import Foundation
#if canImport(FaceCheckAWS)
import FaceCheckAWS
#endif

/// The language sent with every request, readable from the network's own threads.
final class AppLanguageHeader: @unchecked Sendable {
    static let current = AppLanguageHeader()
    private let lock = NSLock()
    private var value = "en"

    func set(_ next: String) {
        lock.withLock { value = next }
    }

    func get() -> String {
        lock.withLock { value }
    }
}

/// Reads the build's own settings. The server address comes from the build, never from the source.
enum AppEnvironment {
    @MainActor
    static func live(bundle: Bundle = .main) -> AppModel? {
        let preferences = AppPreferences()
        AppLanguageHeader.current.set(preferences.language.rawValue)
        guard let connection = ServerConnection(
            address: bundle.object(forInfoDictionaryKey: "FIVE_API_BASE_URL") as? String,
            build: (bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String).flatMap { Int($0) },
            observability: .shared,
            language: { AppLanguageHeader.current.get() }
        ) else { return nil }
        return AppModel(
            connection: connection,
            store: KeychainRefreshCredentialStore(
                service: "space.thefive.app.session.\(connection.serverURL.absoluteString)"
            ),
            preferences: preferences,
            checkinDevice: phone
        )
    }

    /// The phone's own parts. Without the face-check kit there is no check-in.
    private static var phone: CheckinDevice? {
        #if os(iOS) && canImport(FaceCheckAWS)
        CheckinDevice(location: PhoneLocation(), face: AmazonFaceCheck(), scanner: PhoneCodeScanner())
        #else
        nil
        #endif
    }
}
