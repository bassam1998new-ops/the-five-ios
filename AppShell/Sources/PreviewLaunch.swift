#if DEBUG
import CoreAuth
import CoreContracts
import CoreNetwork
import DesignSystem
import FeatureHR
import Foundation

/// Runs the whole app against the in-process preview server, for UI tests and review.
///
/// `--preview-server` starts it. `--preview-person lead` signs that sample person in.
/// `--preview-features people,tasks` turns on server features the real service does not answer yet.
/// `--preview-unlock` makes every screen lock check pass. `--appearance dark` starts in dark.
@MainActor
enum PreviewLaunch {
    static var isRequested: Bool {
        ProcessInfo.processInfo.arguments.contains("--preview-server")
    }

    static func model(language: FiveAppLanguage) -> AppModel? {
        let features = value("--preview-features")?.split(separator: ",").map(String.init) ?? []
        let server = PreviewServer(
            enabling: Set(features), maintenance: ProcessInfo.processInfo.arguments.contains("--preview-maintenance")
        )
        AppLanguageHeader.current.set(language.rawValue)
        guard let defaults = UserDefaults(suiteName: "preview"),
              let connection = ServerConnection.preview(server, language: { AppLanguageHeader.current.get() })
        else { return nil }
        let preferences = AppPreferences(defaults: defaults)
        preferences.language = language
        // Each preview run starts clean, so one test cannot leave the next one dark or locked.
        preferences.appearance = value("--appearance").flatMap(AppAppearance.init(rawValue:)) ?? .system
        preferences.screenLock = ScreenLockSettings()
        let person = value("--preview-person").flatMap(PreviewPerson.init(rawValue:))
        let passes = ProcessInfo.processInfo.arguments.contains("--preview-unlock")
        return AppModel(
            connection: connection, store: PreviewCredentialStore(person?.refreshCredential), preferences: preferences,
            authenticator: passes ? PassingAuthenticator() : DeviceAuthenticator(), locksAskOnTheirOwn: !passes,
            checkinDevice: .preview
        )
    }

    private static func value(_ flag: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }
}

private struct PassingAuthenticator: DeviceAuthenticating {
    func isAvailable() -> Bool {
        true
    }

    func authenticate(reason _: String) async -> Bool {
        true
    }
}

final class PreviewCredentialStore: RefreshCredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?

    init(_ value: String? = nil) {
        self.value = value
    }

    func read() throws -> String? {
        lock.withLock { value }
    }

    func write(_ refreshToken: String) throws {
        lock.withLock { value = refreshToken }
    }

    func clear() throws {
        lock.withLock { value = nil }
    }
}
#endif
