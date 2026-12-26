import Observation

/// How long the app may stay in the background before it asks again. The raw value is in seconds.
public enum ScreenLockDelay: Int, CaseIterable, Sendable {
    case atOnce = 0
    case oneMinute = 60
    case fiveMinutes = 300
}

/// What is kept on this device. No code, biometric or secret is ever part of it.
public struct ScreenLockSettings: Equatable, Sendable {
    public var isOn: Bool
    public var delay: ScreenLockDelay

    public init(isOn: Bool = false, delay: ScreenLockDelay = .oneMinute) {
        self.isOn = isOn
        self.delay = delay
    }
}

/// The phone's own check: Face ID or Touch ID, with the passcode as fallback.
public protocol DeviceAuthenticating: Sendable {
    /// False when the phone has no passcode.
    func isAvailable() -> Bool
    /// True only when the person passed. A cancelled or failed check is false.
    func authenticate(reason: String) async -> Bool
}

/// Decides when the app is locked. It only covers the app; pages and drafts stay as they are.
@MainActor
@Observable
public final class ScreenLockModel {
    public private(set) var settings: ScreenLockSettings
    public private(set) var isLocked: Bool
    public private(set) var isChecking = false
    public private(set) var isAvailable: Bool

    @ObservationIgnored private let authenticator: any DeviceAuthenticating
    @ObservationIgnored private let save: @MainActor (ScreenLockSettings) -> Void
    /// A clock that keeps running while the phone sleeps and ignores changes to the date.
    @ObservationIgnored private let now: @MainActor () -> ContinuousClock.Instant
    @ObservationIgnored private let asksOnItsOwn: Bool
    @ObservationIgnored private var leftAt: ContinuousClock.Instant?
    @ObservationIgnored private var shouldAsk: Bool
    /// Changes on sign-out, so a check that was still open cannot change the next account.
    @ObservationIgnored private var account = 0

    public init(
        settings: ScreenLockSettings, authenticator: any DeviceAuthenticating,
        asksOnItsOwn: Bool = true,
        now: @escaping @MainActor () -> ContinuousClock.Instant = { ContinuousClock.now },
        save: @escaping @MainActor (ScreenLockSettings) -> Void
    ) {
        self.settings = settings
        self.authenticator = authenticator
        self.asksOnItsOwn = asksOnItsOwn
        self.now = now
        self.save = save
        isLocked = settings.isOn
        shouldAsk = settings.isOn
        isAvailable = authenticator.isAvailable()
    }

    public func enteredBackground() {
        if leftAt == nil {
            leftAt = now()
        }
    }

    public func becameActive() {
        isAvailable = authenticator.isAvailable()
        guard let left = leftAt else { return }
        leftAt = nil
        guard settings.isOn else { return }
        if !isLocked, left.duration(to: now()) >= .seconds(settings.delay.rawValue) {
            isLocked = true
        }
        shouldAsk = isLocked
    }

    /// Asks once each time the app comes back locked. After a cancel the person presses Unlock.
    public func unlockOnItsOwn(reason: String) async {
        guard asksOnItsOwn, shouldAsk else { return }
        await unlock(reason: reason)
    }

    public func unlock(reason: String) async {
        guard isLocked else { return }
        shouldAsk = false
        if await check(reason) {
            isLocked = false
        }
    }

    /// Turning the lock on or off takes one passed check.
    public func setOn(_ isOn: Bool, reason: String) async {
        guard isOn != settings.isOn, await check(reason) else { return }
        settings.isOn = isOn
        save(settings)
    }

    public func setDelay(_ delay: ScreenLockDelay) {
        settings.delay = delay
        save(settings)
    }

    /// Sign-out: the next account starts without a lock.
    public func reset() {
        account += 1
        settings = ScreenLockSettings()
        isLocked = false
        shouldAsk = false
        leftAt = nil
        save(settings)
    }

    private func check(_ reason: String) async -> Bool {
        guard !isChecking else { return false }
        isAvailable = authenticator.isAvailable()
        guard isAvailable else { return false }
        isChecking = true
        defer { isChecking = false }
        let asked = account
        let passed = await authenticator.authenticate(reason: reason)
        return passed && asked == account
    }
}
