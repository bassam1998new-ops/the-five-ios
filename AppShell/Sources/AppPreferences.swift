import DesignSystem
import FeatureHR
import Foundation

/// Small choices that are not personal data.
@MainActor
struct AppPreferences {
    private static let languageKey = "app-language"
    private static let appearanceKey = "app-appearance"
    private static let screenLockKey = "screen-lock-on"
    private static let screenLockDelayKey = "screen-lock-delay"
    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var language: FiveAppLanguage {
        get {
            if let saved = defaults.string(forKey: Self.languageKey).flatMap(FiveAppLanguage.init(rawValue:)) {
                return saved
            }
            return Locale.preferredLanguages.first?.hasPrefix("ar") == true ? .arabic : .english
        }
        nonmutating set {
            defaults.set(newValue.rawValue, forKey: Self.languageKey)
            AppLanguageHeader.current.set(newValue.rawValue)
        }
    }

    var appearance: AppAppearance {
        get { defaults.string(forKey: Self.appearanceKey).flatMap(AppAppearance.init(rawValue:)) ?? .system }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Self.appearanceKey) }
    }

    var screenLock: ScreenLockSettings {
        get {
            let delay = (defaults.object(forKey: Self.screenLockDelayKey) as? Int).flatMap(ScreenLockDelay.init)
            return ScreenLockSettings(isOn: defaults.bool(forKey: Self.screenLockKey), delay: delay ?? .oneMinute)
        }
        nonmutating set {
            defaults.set(newValue.isOn, forKey: Self.screenLockKey)
            defaults.set(newValue.delay.rawValue, forKey: Self.screenLockDelayKey)
        }
    }
}
