import CoreAuth
import CoreNetwork
import CoreObservability
import Foundation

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
            preferences: preferences
        )
    }
}
