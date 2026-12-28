@testable import FeatureHR
import Foundation
import Testing

private final class Phone: DeviceAuthenticating, @unchecked Sendable {
    private let lock = NSLock()
    private var passcode = true
    private var answer = true
    private var asked = 0

    var hasPasscode: Bool {
        get { lock.withLock { passcode } }
        set { lock.withLock { passcode = newValue } }
    }

    var passes: Bool {
        get { lock.withLock { answer } }
        set { lock.withLock { answer = newValue } }
    }

    var checks: Int {
        lock.withLock { asked }
    }

    func isAvailable() -> Bool {
        hasPasscode
    }

    func authenticate(reason _: String) async -> Bool {
        lock.withLock {
            asked += 1
            return answer
        }
    }
}

@MainActor
private final class Bench {
    let phone = Phone()
    var time = ContinuousClock.now
    var saved: ScreenLockSettings?

    func model(_ settings: ScreenLockSettings) -> ScreenLockModel {
        ScreenLockModel(
            settings: settings, authenticator: phone, now: { self.time }, save: { self.saved = $0 }
        )
    }

    func away(_ model: ScreenLockModel, seconds: Int) {
        model.enteredBackground()
        time = time.advanced(by: .seconds(seconds))
        model.becameActive()
    }
}

@MainActor
@Suite("Screen lock")
struct ScreenLockModelTests {
    @Test(arguments: ScreenLockDelay.allCases)
    func itLocksAfterTheChosenTimeAndNotBefore(delay: ScreenLockDelay) async {
        let bench = Bench()
        let model = bench.model(ScreenLockSettings(isOn: true, delay: delay))
        #expect(model.isLocked, "locked at launch")
        await model.unlockOnItsOwn(reason: "test")
        #expect(!model.isLocked)
        if delay != .atOnce {
            bench.away(model, seconds: delay.rawValue - 1)
            #expect(!model.isLocked)
        }
        bench.away(model, seconds: delay.rawValue)
        #expect(model.isLocked)
    }

    @Test func aCancelledCheckStaysLockedAndIsNotAskedAgainByItself() async {
        let bench = Bench()
        bench.phone.passes = false
        let model = bench.model(ScreenLockSettings(isOn: true))
        await model.unlockOnItsOwn(reason: "test")
        model.becameActive()
        await model.unlockOnItsOwn(reason: "test")
        #expect(model.isLocked)
        #expect(bench.phone.checks == 1)
        bench.phone.passes = true
        await model.unlock(reason: "test")
        #expect(!model.isLocked)
    }

    @Test func turningItOnOrOffNeedsAPassedCheck() async {
        let bench = Bench()
        bench.phone.passes = false
        let model = bench.model(ScreenLockSettings())
        await model.setOn(true, reason: "test")
        #expect(!model.settings.isOn && bench.saved == nil)
        bench.phone.passes = true
        await model.setOn(true, reason: "test")
        #expect(bench.saved?.isOn == true)
        #expect(!model.isLocked, "turning it on does not lock the person out right away")
        bench.phone.passes = false
        await model.setOn(false, reason: "test")
        #expect(model.settings.isOn)
    }

    @Test func signOutTurnsItOffForTheNextAccount() {
        let bench = Bench()
        let model = bench.model(ScreenLockSettings(isOn: true, delay: .fiveMinutes))
        model.reset()
        #expect(!model.isLocked)
        #expect(bench.saved == ScreenLockSettings())
        bench.away(model, seconds: 3600)
        #expect(!model.isLocked)
    }

    @Test func withoutAPasscodeItCannotBeTurnedOnAndNeverOpensByItself() async {
        let bench = Bench()
        bench.phone.hasPasscode = false
        let off = bench.model(ScreenLockSettings())
        await off.setOn(true, reason: "test")
        #expect(!off.settings.isOn && !off.isAvailable)
        let locked = bench.model(ScreenLockSettings(isOn: true))
        await locked.unlock(reason: "test")
        #expect(locked.isLocked && !locked.isAvailable)
        #expect(bench.phone.checks == 0)
    }
}
