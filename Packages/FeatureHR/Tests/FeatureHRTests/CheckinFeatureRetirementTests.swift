import CoreContracts
import CoreNetwork
import DesignSystem
@testable import FeatureHR
import Foundation
import SwiftUI
import Testing

@MainActor
private final class CheckinSensorProbe: LocationReading, FaceChecking, CodeScanning {
    private(set) var locations = 0
    private(set) var cameras = 0
    var duringFix: (() -> Void)?

    func current() async -> Result<DeviceFix, LocationFailure> {
        locations += 1
        duringFix?()
        return .success(DeviceFix(latitude: 0, longitude: 0, accuracyMeters: 12, takenAt: Date()))
    }

    func cameraAllowed() async -> Bool {
        cameras += 1
        return true
    }

    func screen(_: FaceSession, language _: String, onEnd _: @escaping @MainActor (FaceCheckEnd) -> Void) -> AnyView {
        AnyView(EmptyView())
    }

    func screen(language _: String, onEnd _: @escaping @MainActor (CodeScanEnd) -> Void) -> AnyView {
        AnyView(EmptyView())
    }
}

@MainActor
private final class CheckinRefreshProbe {
    private(set) var requests = 0
    func refresh() {
        requests += 1
    }
}

@MainActor
@Suite("Check-in feature retirement")
struct CheckinFeatureRetirementTests {
    private struct Fixture {
        let me: SignedIn
        let flow: CheckinFlowStore
        let model: CheckinModel
        let sensors: CheckinSensorProbe
        let refresh: CheckinRefreshProbe
    }

    private func fixture(enabled: Bool = true) async throws -> Fixture {
        let me = try await SignedIn(.employee, server: PreviewServer(enabling: ["checkin", "home"]))
        let features: Set<HRServerFeature> = enabled ? [.checkin] : []
        let context = try await me.context(
            features: features,
            destinations: [.employee(.checkIn), .employee(.attendance)]
        )
        let sensors = CheckinSensorProbe()
        let refresh = CheckinRefreshProbe()
        let flow = CheckinFlowStore(
            scope: me.scope, authorityRevision: 1, employeeID: context.employeeID, enabled: enabled,
            current: { true }, featureRefused: { refresh.refresh() }
        )
        let model = CheckinModel(
            context: context, device: CheckinDevice(location: sensors, face: sensors, scanner: sensors), flow: flow
        )
        return Fixture(me: me, flow: flow, model: model, sensors: sensors, refresh: refresh)
    }

    private func checkNoNewCalls(_ fixture: Fixture) async {
        let calls = await fixture.me.server.requests
        let locations = fixture.sensors.locations
        let cameras = fixture.sensors.cameras
        await fixture.model.load()
        await fixture.model.checkLocation()
        await fixture.model.begin(.checkOut)
        fixture.model.scanCode(for: .checkIn)
        await fixture.model.scanEnded(.read(String(repeating: "a", count: 43)), presentation: UUID())
        await fixture.model.faceEnded(.finished, presentation: UUID())
        await fixture.model.checkAgain()
        #expect(await fixture.me.server.requests == calls)
        #expect(fixture.sensors.locations == locations && fixture.sensors.cameras == cameras)
    }

    @Test func initiallyOffHasNoDeviceOrNetworkActivityAndBilingualReason() async throws {
        let page = try await fixture(enabled: false)
        #expect(!page.model.canBegin && !page.model.isAvailable)
        await checkNoNewCalls(page)
        #expect(page.sensors.locations == 0 && page.sensors.cameras == 0)
        #expect(!page.flow.hasUnresolvedAttempt && page.refresh.requests == 0)
        for language in [FiveAppLanguage.english, .arabic] {
            let copy = CheckinCopy(language: language)
            #expect(copy.message(.reason("not_available")) != "reason.not_available")
            #expect(copy("unsettled.unidentified") != "unsettled.unidentified")
        }
    }

    @Test func aRetiredPageCannotActOrInterruptTheReplacementInTheNewSharedEpoch() async throws {
        let me = try await SignedIn(.employee, server: PreviewServer(enabling: ["checkin", "home"]))
        let authority = try #require(await me.session.authority(for: me.scope))
        func context(_ retirement: HRFeatureRetirement) -> HRFeatureContext {
            HRFeatureContext(
                scope: me.scope, api: me.api, space: .employee, organizationName: authority.organizationName,
                employeeID: authority.employeeID, destinations: [.employee(.checkIn)], features: [.checkin],
                language: .english, open: { _ in }, report: { _ in },
                account: HRAccountActions(setLanguage: { _ in }, signOut: {}),
                authorityRevision: authority.revision, retirement: retirement
            )
        }
        let oldLease = HRFeatureRetirement()
        let sensors = CheckinSensorProbe()
        let device = CheckinDevice(location: sensors, face: sensors, scanner: sensors)
        let flow = CheckinFlowStore(
            scope: me.scope, authorityRevision: authority.revision, employeeID: authority.employeeID,
            enabled: true, current: { true }
        )
        let old = CheckinModel(context: context(oldLease), device: device, flow: flow)
        let oldEpoch = flow.epoch
        // The shell leaves Check-in, retires the page, then admits a new page in the same scope.
        flow.interrupt()
        oldLease.retire()
        flow.resumePresentation()
        let replacement = CheckinModel(context: context(HRFeatureRetirement()), device: device, flow: flow)
        let currentEpoch = flow.epoch
        #expect(currentEpoch != oldEpoch && replacement.canBegin && !old.isAvailable)
        let before = await me.server.requests

        // These stand in for the old view's unstructured callbacks starting only after retirement.
        await old.begin(.checkIn)
        await old.checkLocation()
        old.scanCode(for: .checkOut)
        await old.load()
        #expect(flow.stage == .ready && flow.epoch == currentEpoch && !flow.hasUnresolvedAttempt)
        #expect(sensors.locations == 0 && sensors.cameras == 0)
        #expect(await me.server.requests == before)

        replacement.scanCode(for: .checkIn)
        let presentation = try #require(replacement.cameraPresentation)
        await old.load()
        #expect(flow.stage == .scanning(.checkIn) && flow.epoch == currentEpoch)
        #expect(replacement.cameraPresentation == presentation)
        #expect(await me.server.requests == before)
        await replacement.scanEnded(.cancelled, presentation: presentation)
        #expect(replacement.canBegin)
    }

    @Test func realLocalFlagChangeDuringLocationStopsBeforeCameraOrWire() async throws {
        let page = try await fixture()
        let calls = await page.me.server.requests
        page.sensors.duringFix = { page.flow.publish(enabled: false) }
        await page.model.begin(.checkIn)
        page.sensors.duringFix = nil
        #expect(page.sensors.locations == 1 && page.sensors.cameras == 0)
        #expect(!page.model.isAvailable && !page.model.canBegin)
        #expect(await page.me.server.requests == calls)
        await checkNoNewCalls(page)
    }

    @Test func exact501ClosesFeatureEvenIfRefreshedFlagStillClaimsOn() async throws {
        let page = try await fixture()
        await page.me.server.failNext("/v1/checkin/location", .refused(status: 501, code: "not_available"))
        await page.model.begin(.checkIn)
        #expect(!page.model.isAvailable && page.refresh.requests == 1 && !page.flow.hasUnresolvedAttempt)
        #expect(page.sensors.cameras == 0)
        page.flow.publish(enabled: true)
        #expect(!page.model.canBegin)
        await checkNoNewCalls(page)
        #expect(page.refresh.requests == 1)
        page.flow.publish(enabled: false)
        page.flow.publish(enabled: true)
        #expect(page.model.isAvailable && page.model.canBegin)
        #expect(await page.me.server.writeKeys.isEmpty)
    }

    @Test func aLostStartThenCanonical501KeepsExactKeyAndNeverReplaysAfterRecovery() async throws {
        let page = try await fixture()
        await page.me.server.failNext("/v1/checkin/attempts", .answerLost)
        await page.model.begin(.checkIn)
        let original = try #require(page.flow.attempt)
        #expect(original.id == nil && page.model.canCheckAgain && page.model.hasRetriableDraft)
        await page.me.server.failNext("/v1/checkin/attempts", .refused(status: 501, code: "not_available"))
        await page.model.checkAgain()
        #expect(!page.model.isAvailable && page.flow.attempt?.key == original.key)
        #expect(page.flow.attempt?.kind == original.kind && page.model.unidentifiedRecovery)
        #expect(!page.model.hasRetriableDraft)
        #expect(page.refresh.requests == 1)
        await checkNoNewCalls(page)
        page.flow.publish(enabled: false)
        page.flow.publish(enabled: true)
        #expect(page.model.isAvailable && !page.model.canCheckAgain && !page.model.canBegin)
        let keys = await page.me.server.writeKeys
        #expect(keys.count == 2 && Set(keys).count == 1)
        let restoredPage = CheckinModel(context: page.model.context, device: page.model.device, flow: page.flow)
        let calls = await page.me.server.requests
        await restoredPage.checkAgain()
        await restoredPage.begin(.checkIn)
        #expect(restoredPage.unidentifiedRecovery)
        #expect(await page.me.server.requests == calls)
    }

    @Test func knownAttemptRecoveryOnlyReadsSameIDAndAnOldCameraCallbackCannotCommit() async throws {
        let page = try await fixture()
        await page.model.begin(.checkIn)
        let prior = try #require(page.flow.attempt)
        let id = try #require(prior.id)
        let oldEpoch = page.flow.epoch
        let oldPresentation = try #require(page.model.cameraPresentation)
        await page.me.server.failNext("/confirm", .refused(status: 501, code: "not_available"))
        await page.model.faceEnded(.finished, presentation: page.model.cameraPresentation)
        #expect(!page.model.isAvailable && page.flow.attempt?.recoveryOnly == true)
        await checkNoNewCalls(page)
        page.flow.publish(enabled: false)
        page.flow.publish(enabled: true)
        #expect(page.model.canCheckAgain && !page.model.canBegin)
        let before = await page.me.server.requests.count
        await page.model.faceEnded(.finished, presentation: oldPresentation, epoch: oldEpoch)
        await page.model.checkAgain()
        let calls = await Array(page.me.server.requests.dropFirst(before))
        #expect(calls == ["GET /v1/checkin/attempts/\(id)"])
        #expect(page.flow.attempt?.key == prior.key && page.flow.attempt?.id == id)
        #expect(page.model.stage == .unsettled(.processing) && !page.model.canBegin)
    }

    @Test func retiringTheFeatureClearsThePageLocalFacePassAndNoNewPageCanAdoptIt() async throws {
        let page = try await fixture()
        await page.model.begin(.checkIn)
        #expect(page.model.faceSession != nil && page.flow.attempt?.id != nil)
        let original = try #require(page.flow.attempt)
        let reopened = CheckinModel(context: page.model.context, device: page.model.device, flow: page.flow)
        #expect(reopened.faceSession == nil)
        page.flow.publish(enabled: false)
        #expect(page.model.faceSession == nil && reopened.faceSession == nil)
        #expect(page.flow.cameraPresentation == nil && page.model.cameraPresentation == nil)
        #expect(!page.model.hasRetriableDraft && !reopened.hasRetriableDraft)
        #expect(page.flow.attempt?.key == original.key && page.flow.attempt?.recoveryOnly == true)
        page.flow.publish(enabled: true)
        #expect(reopened.faceSession == nil && !reopened.canBegin && reopened.canCheckAgain)
        let calls = await page.me.server.requests.filter { $0.contains("/v1/checkin/") }
        await reopened.load()
        #expect(await page.me.server.requests.filter { $0.contains("/v1/checkin/") } == calls)
    }

    @Test func aReplacedUnidentifiedPageCannotRecoverTheOriginalPrivateProof() async throws {
        let page = try await fixture()
        await page.me.server.failNext("/v1/checkin/attempts", .answerLost)
        await page.model.begin(.checkIn)
        let original = try #require(page.flow.attempt)
        #expect(original.id == nil && page.model.hasRetriableDraft)
        let reopened = CheckinModel(context: page.model.context, device: page.model.device, flow: page.flow)
        await reopened.load()
        #expect(!page.model.hasRetriableDraft && !reopened.hasRetriableDraft)
        #expect(page.flow.attempt?.key == original.key && reopened.unidentifiedRecovery)
        let requests = await page.me.server.requests
        await reopened.checkAgain()
        await reopened.begin(.checkIn)
        #expect(await page.me.server.requests == requests)
    }

    @Test func orphanedFacePageDoesNotRestartTheProviderOrAnyMutation() async throws {
        let page = try await fixture()
        await page.model.begin(.checkIn)
        #expect(page.flow.stage == .faceCheck && page.model.faceSession != nil && page.model.hasRetriableDraft)
        let prior = try #require(page.flow.attempt)
        let calls = await page.me.server.requests.filter { $0.contains("/v1/checkin/") }
        let reopened = CheckinModel(context: page.model.context, device: page.model.device, flow: page.flow)
        #expect(reopened.faceSession == nil && !reopened.hasRetriableDraft)
        await reopened.load()
        #expect(page.model.faceSession == nil && reopened.faceSession == nil && !page.model.hasRetriableDraft)
        #expect(page.flow.attempt?.key == prior.key && page.flow.attempt?.recoveryOnly == true)
        #expect(reopened.canCheckAgain && !reopened.canBegin)
        #expect(await page.me.server.requests.filter { $0.contains("/v1/checkin/") } == calls)
    }

    @Test func lostCommitWithUnavailableStatusIsLaterConfirmedWithoutAnotherCommit() async throws {
        let page = try await fixture()
        await page.model.begin(.checkIn)
        let id = try #require(page.flow.attempt?.id)
        await page.me.server.failNext("/commit", .answerLost)
        // The confirm passes, the commit's own fault saves without an answer, then the status is off.
        await page.me.server.failNext(
            "/v1/checkin/attempts/\(id)",
            .refused(status: 501, code: "not_available"),
            skipping: 1
        )
        await page.model.faceEnded(.finished, presentation: page.model.cameraPresentation)
        #expect(!page.model.isAvailable && page.flow.attempt?.recoveryOnly == true)
        await checkNoNewCalls(page)
        page.flow.publish(enabled: false)
        page.flow.publish(enabled: true)
        let before = await page.me.server.requests.count
        await page.model.checkAgain()
        let calls = await Array(page.me.server.requests.dropFirst(before))
        #expect(calls == ["GET /v1/checkin/attempts/\(id)"])
        guard case let .done(receipt) = page.model.stage else { Issue.record("Missing original receipt"); return }
        #expect(receipt.attemptID == id && receipt.countsAsAttendance && !page.flow.hasUnresolvedAttempt)
        #expect(await page.me.server.requests.filter { $0.hasSuffix("/commit") }.count == 1)
    }
}
