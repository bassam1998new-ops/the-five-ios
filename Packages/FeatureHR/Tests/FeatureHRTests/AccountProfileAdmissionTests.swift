import CoreContracts
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Own profile page retirement")
struct AccountProfileAdmissionTests {
    private struct Fixture {
        let retirement: HRFeatureRetirement
        let model: AccountModel
        let reports: ProfileAdmissionReports
    }

    private func fixture(
        _ me: SignedIn, space: HRSpace = .employee, personalGrant: Bool = true
    ) async throws -> Fixture {
        let route: HRSpaceDestination = space == .employee ? .employee(.me) : .management(.profile)
        let base = try await me.context(destinations: [route], space: space)
        let retirement = HRFeatureRetirement()
        let reports = ProfileAdmissionReports()
        var all: Set<HRSpaceDestination> = [route]
        if personalGrant { all.insert(.employee(.me)) }
        let context = HRFeatureContext(
            scope: base.scope, api: base.api, space: space, organizationName: base.organizationName,
            employeeID: base.employeeID, destinations: [route], everywhere: all,
            features: base.features, language: .english, open: base.open,
            report: { reports.problems.append($0) }, account: base.account, retirement: retirement
        )
        return Fixture(retirement: retirement, model: AccountModel(context: context), reports: reports)
    }

    @Test func linkedManagementMeAndLimitedWorkKeepTheExistingProfileBoundary() async throws {
        let owner = try await SignedIn(.owner)
        let admitted = try await fixture(owner, space: .management)
        await admitted.model.load()
        #expect(admitted.model.linked != nil)
        let denied = try await fixture(owner, space: .management, personalGrant: false)
        let before = await owner.server.requests
        await denied.model.load()
        #expect(denied.model.profile.value == .unlinked)
        #expect(await owner.server.requests == before)
        let office = try await SignedIn(.office)
        let limited = try await fixture(office)
        let ownBefore = await office.server.requests
        await limited.model.load()
        #expect(limited.model.profile.value == .unlinked && !limited.model.canEdit(.phone))
        #expect(await office.server.requests == ownBefore)
    }

    @Test func retirementClearsTheProfileAndDraftAndCannotResurrectOnTheSameScope() async throws {
        let me = try await SignedIn(.employee)
        let old = try await fixture(me)
        await old.model.load()
        old.model.edit(.phone)
        old.model.phoneDraft = "01110000000"
        old.retirement.retire()
        expectRetired(old)
        let replacement = try await fixture(me)
        await replacement.model.load()
        let before = await me.server.requests
        await old.model.load()
        old.model.edit(.phone)
        await old.model.savePhone()
        await old.model.retry(.phone)
        expectRetired(old)
        #expect(replacement.model.linked != nil)
        #expect(await me.server.requests == before)
    }

    @Test func retirementDuringFreshReviewStopsThePATCH() async throws {
        let me = try await SignedIn(.employee)
        let setup = try await fixture(me)
        await setup.model.load()
        setup.model.edit(.phone)
        setup.model.phoneDraft = "01110000000"
        let hold = PreviewResponseHold()
        await me.server.failNext("/v1/profile", .held(hold))
        let saving = Task { await setup.model.savePhone() }
        defer { saving.cancel() }
        let reached = await hold.waitForArrival()
        #expect(reached)
        setup.retirement.retire()
        await hold.release()
        await saving.value
        expectRetired(setup)
        #expect(await me.server.writeKeys.isEmpty)
    }

    @Test func admittedOriginalWriteMayLandButItsRetiredPageCannotPublishOrRetry() async throws {
        let me = try await SignedIn(.employee)
        let setup = try await fixture(me)
        await setup.model.load()
        setup.model.edit(.phone)
        setup.model.phoneDraft = "01110000000"
        let hold = PreviewResponseHold()
        await me.server.failNext("/v1/profile", .held(hold), skipping: 1)
        let saving = Task { await setup.model.savePhone() }
        defer { saving.cancel() }
        let reached = await hold.waitForArrival()
        #expect(reached)
        setup.retirement.retire()
        await hold.release()
        await saving.value
        expectRetired(setup)
        let keys = await me.server.writeKeys
        #expect(keys.count == 1)
        await setup.model.retry(.phone)
        #expect(await me.server.writeKeys == keys)
        let replacement = try await fixture(me)
        await replacement.model.load()
        #expect(replacement.model.linked?.phone == "01110000000")
    }

    private func expectRetired(_ setup: Fixture) {
        #expect(setup.model.linked == nil && setup.model.profile.value == nil && setup.model.editor == nil)
        #expect(setup.model.phoneDraft.isEmpty && setup.model.emergencyDraft == EmergencyDraft())
        #expect(setup.model.detailsDraft == DetailsDraft() && setup.model.conflictValues.isEmpty)
        #expect(setup.model.notice == nil && setup.model.phoneWrite.unconfirmedDraft == nil && !setup.model.phoneWrite
            .isSaved)
        #expect(!setup.model.canEdit(.phone) && setup.reports.problems.isEmpty)
    }
}

@MainActor
private final class ProfileAdmissionReports {
    var problems: [APIProblem] = []
}
