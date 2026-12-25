import CoreAuth
import CoreContracts
import CoreEntitlements
@testable import CoreNetwork
import DesignSystem
@testable import FeatureHR
import Foundation
import SwiftUI
import Testing

private final class FixedLocation: LocationReading {
    let answer: Result<DeviceFix, LocationFailure>

    init(_ answer: Result<DeviceFix, LocationFailure> = .success(
        DeviceFix(latitude: 0, longitude: 0, accuracyMeters: 12, takenAt: Date(timeIntervalSince1970: 1_800_000_000))
    )) {
        self.answer = answer
    }

    @MainActor
    func current() async -> Result<DeviceFix, LocationFailure> {
        answer
    }
}

private struct NoCamera: FaceChecking {
    @MainActor
    func cameraAllowed() async -> Bool {
        false
    }

    @MainActor
    func screen(
        _ session: FaceSession, language: String, onEnd: @escaping @MainActor (FaceCheckEnd) -> Void
    ) -> AnyView {
        CheckinDevice.preview.face.screen(session, language: language, onEnd: onEnd)
    }
}

private struct Stored: RefreshCredentialStore {
    func read() throws -> String? {
        PreviewPerson.employee.refreshCredential
    }

    func write(_: String) throws {}
    func clear() throws {}
}

@MainActor
private struct Page {
    let server: PreviewServer
    let model: CheckinModel

    init(
        _ scenario: PreviewCheckinScenario = PreviewCheckinScenario(),
        location: any LocationReading = FixedLocation(),
        face: any FaceChecking = CheckinDevice.preview.face
    ) async throws {
        server = PreviewServer(enabling: ["checkin", "home"])
        await server.setCheckin(scenario)
        let connection = try #require(ServerConnection.preview(server))
        let session = AuthSession(store: Stored(), transport: connection.sessionTransport)
        guard case let .authorized(scope) = await session.restore() else { throw SessionError.signedOut }
        let authority = try #require(await session.authority(for: scope))
        let context = HRFeatureContext(
            scope: scope, api: connection.api(authorization: session), space: .employee,
            organizationName: authority.organizationName, employeeID: authority.employeeID,
            destinations: [.employee(.checkIn), .employee(.attendance)], features: ["checkin"], language: .english,
            open: { _ in }, report: { _ in }, account: HRAccountActions(setLanguage: { _ in }, signOut: {})
        )
        let device = CheckinDevice(
            location: location, face: face, scanner: CheckinDevice.preview.scanner
        )
        model = CheckinModel(context: context, device: device)
    }

    func sent(_ path: String) async -> Int {
        await server.requests.count { $0.hasSuffix(path) }
    }

    func throughFaceCheck() async throws {
        await model.begin(.checkIn)
        guard case .faceCheck = model.stage else {
            Issue.record("Expected a face check, got \(model.stage)")
            return
        }
        await model.faceEnded(.finished)
    }
}

private func changed(_ change: (inout PreviewCheckinScenario) -> Void) -> PreviewCheckinScenario {
    var scenario = PreviewCheckinScenario()
    change(&scenario)
    return scenario
}

private func isDone(_ stage: CheckinModel.Stage) -> Bool {
    if case .done = stage {
        true
    } else {
        false
    }
}

@MainActor
@Suite("Check-in")
struct CheckinFeatureTests {
    @Test func aSavedCheckInNeedsEveryStep() async throws {
        let page = try await Page()
        try await page.throughFaceCheck()
        #expect(isDone(page.model.stage))
        #expect(page.model.suggested == .checkOut)
        #expect(await page.sent("/confirm") == 1)
        #expect(await page.sent("/commit") == 1)
        #expect(await page.server.writeKeys.count == 1)
    }

    @Test func todayOnHomeShowsTheNewRecord() async throws {
        let page = try await Page()
        let context = page.model.context
        let before = try await context.api.todayAttendance(context.scope, employeeID: #require(context.employeeID))
        #expect(try before.get() == nil)
        try await page.throughFaceCheck()
        let after = try await context.api.todayAttendance(context.scope, employeeID: #require(context.employeeID))
        #expect(try after.get()?.checkedInAt != nil)
    }

    @Test(arguments: ["saved", "approved", "accepted"])
    func onlyTheseOutcomesCount(outcome: String) async throws {
        let page = try await Page(changed { $0.outcome = outcome })
        try await page.throughFaceCheck()
        #expect(isDone(page.model.stage))
    }

    @Test func aRecordWaitingForHRIsNotAttendance() async throws {
        let page = try await Page(changed { $0.outcome = "waiting_hr" })
        try await page.throughFaceCheck()
        guard case let .waitingHR(outcome) = page.model.stage else {
            Issue.record("Expected waiting for HR")
            return
        }
        #expect(!outcome.countsAsAttendance)
    }

    @Test(arguments: ["rejected", "failed", "expired", "unverifiable"])
    func aFailedOutcomeSaysSo(outcome: String) async throws {
        let page = try await Page(changed { $0.outcome = outcome })
        try await page.throughFaceCheck()
        guard case .stopped = page.model.stage else {
            Issue.record("Expected a stop")
            return
        }
    }

    @Test(arguments: [("outside", "outside_pin"), ("stale", "gps_stale"), ("unavailable", "gps_inaccurate")])
    func aBadPlaceStartsNothing(place: String, code: String) async throws {
        let page = try await Page(changed { $0.place = place })
        await page.model.begin(.checkIn)
        #expect(page.model.stage == .stopped(.reason(code)))
        #expect(await page.sent("/attempts") == 0)
    }

    @Test func anUncertainPlaceGoesOnToTheFaceCheck() async throws {
        let page = try await Page(changed { $0.place = "uncertain" })
        try await page.throughFaceCheck()
        #expect(isDone(page.model.stage))
    }

    @Test(arguments: [
        (LocationFailure.denied, CheckinNotice.locationDenied),
        (.approximateOnly, .locationApproximate),
        (.unavailable, .locationUnavailable),
    ])
    func aRefusedLocationHasAWayForward(failure: LocationFailure, notice: CheckinNotice) async throws {
        let page = try await Page(location: FixedLocation(.failure(failure)))
        await page.model.begin(.checkIn)
        #expect(page.model.stage == .stopped(notice))
        #expect(await page.sent("/location") == 0)
    }

    @Test func aRefusedCameraSpendsNoAttempt() async throws {
        let page = try await Page(face: NoCamera())
        await page.model.begin(.checkIn)
        #expect(page.model.stage == .stopped(.cameraDenied))
        #expect(await page.sent("/attempts") == 0)
    }

    @Test(arguments: CheckinNotice.knownCodes)
    func everyRefusalReasonIsShownInPlainWords(code: String) async throws {
        let page = try await Page(changed { $0.refuseStart = .init(422, code) })
        await page.model.begin(.checkIn)
        guard case let .stopped(notice) = page.model.stage else {
            Issue.record("Expected a stop, got \(page.model.stage)")
            return
        }
        #expect(notice.key == "reason.\(code)")
        for language in [FiveAppLanguage.english, .arabic] {
            let copy = CheckinCopy(language: language)
            #expect(copy.message(notice) != notice.key)
        }
    }

    @Test func aRefusedFaceCheckRecordsNothing() async throws {
        let page = try await Page(changed { $0.refuseConfirm = .init(422, "not_live") })
        try await page.throughFaceCheck()
        #expect(page.model.stage == .stopped(.reason("not_live")))
        #expect(await page.sent("/commit") == 0)
    }

    @Test func aStoppedFaceCheckSendsNothingMore() async throws {
        let page = try await Page()
        await page.model.begin(.checkIn)
        await page.model.faceEnded(.cancelled)
        #expect(page.model.stage == .stopped(.cancelled))
        #expect(await page.sent("/confirm") == 0)
    }

    @Test func aLostStartIsSentAgainWithTheSameKey() async throws {
        let page = try await Page()
        await page.server.failNext("/v1/checkin/attempts", .answerLost)
        await page.model.begin(.checkIn)
        #expect(page.model.stage == .unsettled(.noAnswer))
        #expect(!page.model.canBegin)
        await page.model.begin(.checkIn)
        #expect(await page.sent("/attempts") == 1)
        await page.model.checkAgain()
        let keys = await page.server.writeKeys
        #expect(keys.count == 2 && Set(keys).count == 1)
        await page.model.faceEnded(.finished)
        #expect(isDone(page.model.stage))
    }

    @Test func aRefusedRepeatOfALostStartStaysUnsettled() async throws {
        let page = try await Page()
        await page.server.failNext("/v1/checkin/attempts", .answerLost)
        await page.model.begin(.checkIn)
        await page.server.failNext("/v1/checkin/attempts", .refused(status: 429, code: "rate_limited"))
        await page.model.checkAgain()
        #expect(page.model.stage == .unsettled(.noAnswer))
    }

    @Test func aLostSaveIsReadNotSentAgain() async throws {
        let page = try await Page()
        await page.server.failNext("/commit", .answerLost)
        try await page.throughFaceCheck()
        #expect(isDone(page.model.stage))
        #expect(await page.sent("/commit") == 1)
    }

    @Test func aSaveThatNeverArrivedWaitsForThePerson() async throws {
        let page = try await Page()
        await page.server.failNext("/commit", .offline)
        try await page.throughFaceCheck()
        #expect(page.model.stage == .unsettled(.noAnswer))
        #expect(await page.sent("/commit") == 1)
        await page.model.checkAgain()
        #expect(isDone(page.model.stage))
        #expect(await page.sent("/commit") == 2)
    }

    @Test func whenNothingAnswersItStaysUnsettled() async throws {
        let page = try await Page()
        await page.server.failNext("/commit", .offline)
        await page.server.failNext("/v1/checkin/attempts/", .offline, skipping: 2)
        try await page.throughFaceCheck()
        #expect(page.model.stage == .unsettled(.noAnswer))
    }

    @Test func aBusyFaceServiceIsNotASave() async throws {
        let page = try await Page(changed { $0.startsProcessing = true })
        await page.model.begin(.checkIn)
        #expect(page.model.stage == .unsettled(.processing))
        #expect(await page.sent("/commit") == 0)
    }

    @Test func anOfficeCodeStandsInForTheLocation() async throws {
        let page = try await Page()
        page.model.scanCode(for: .checkIn)
        await page.model.scanEnded(.read("https://example.com/q?c=" + String(repeating: "b", count: 43)))
        await page.model.faceEnded(.finished)
        #expect(isDone(page.model.stage))
        #expect(await page.sent("/location") == 0)
    }

    @Test(arguments: [
        (CodeScanEnd.cameraDenied, CheckinModel.Stage.stopped(.cameraDenied)),
        (.read("hello"), .stopped(.notACode)),
        (.cancelled, .ready),
    ])
    func theScannerHasAWayForward(end: CodeScanEnd, stage: CheckinModel.Stage) async throws {
        let page = try await Page()
        page.model.scanCode(for: .checkIn)
        await page.model.scanEnded(end)
        #expect(page.model.stage == stage)
    }

    @Test func aFacePassNeverPrintsItsKeys() {
        let session = FaceSession(
            sessionID: "s", region: "r", accessKeyID: "KEY", secretAccessKey: "SECRET", sessionToken: "TOKEN",
            expiration: Date()
        )
        var text = "\(session) \(String(reflecting: session))"
        dump(session, to: &text)
        #expect(!text.contains("SECRET") && !text.contains("TOKEN") && !text.contains("KEY"))
    }
}
