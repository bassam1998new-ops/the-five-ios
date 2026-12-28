import CoreContracts
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Account page")
struct AccountModelTests {
    private func account(_ signedIn: SignedIn) async throws -> AccountModel {
        let context = try await signedIn.context(destinations: [.employee(.me)])
        return AccountModel(
            api: signedIn.api,
            scope: signedIn.scope,
            linkedEmployeeID: context.personalProfileEmployeeID
        ) { _ in }
    }

    @Test func anAccountWithoutARecordIsUnlinkedNotBroken() async throws {
        let office = try await SignedIn(.office)
        let model = try await account(office)
        let before = await office.server.requests
        await model.load()
        #expect(model.profile.value == .unlinked)
        #expect(model.profile.problem == nil)
        #expect(await office.server.requests == before, "Limited Work Space does not read an employee profile")
        model.edit(.phone)
        await model.savePhone()
        #expect(model.editor == nil)
        #expect(await office.server.requests == before)
    }

    @Test func managementProfileDoesNotInferAnEmployeeGrantFromAStaleIdentity() async throws {
        let owner = try await SignedIn(.owner)
        let management = try await owner.context(destinations: [.management(.profile)])
        #expect(management.employeeID != nil)
        #expect(management.personalProfileEmployeeID == nil)
        let model = AccountModel(
            api: owner.api,
            scope: owner.scope,
            linkedEmployeeID: management.personalProfileEmployeeID
        ) { _ in }
        let before = await owner.server.requests
        await model.load()
        #expect(model.profile.value == .unlinked)
        #expect(await owner.server.requests == before)
        let both = try await owner.context(destinations: [.management(.profile), .employee(.me)])
        #expect(both.personalProfileEmployeeID == both.employeeID)
    }

    @Test func aBadPhoneIsNeverSentAndArabicDigitsAre() async throws {
        let me = try await SignedIn(.employee)
        let model = try await account(me)
        await model.load()
        model.edit(.phone)
        model.phoneDraft = "12ab"
        await model.savePhone()
        #expect(model.phoneError == "phone.invalid")
        #expect(await me.server.writeKeys.isEmpty)
        model.phoneDraft = "٠١١١٢٣٤٥٦٧٨"
        await model.savePhone()
        #expect(model.editor == nil)
        #expect(model.notice == "phone.done")
        #expect(model.linked?.phone == "01112345678")
    }

    @Test func aLostSaveIsOnlyCheckedWithTheSameKey() async throws {
        let me = try await SignedIn(.employee)
        let model = try await account(me)
        await model.load()
        model.edit(.emergency)
        model.emergencyDraft = EmergencyDraft(name: "Sami Sample", phone: "01000000000")
        await me.server.failNext("/v1/profile", .answerLost, skipping: 1)
        await model.saveEmergencyContact()
        #expect(model.contactWrite.unconfirmedDraft != nil)
        #expect(model.notice == nil)
        model.edit(.emergency)
        #expect(model.emergencyDraft.name == "Sami Sample", "the form keeps what is being checked")
        await model.retry(.emergency)
        #expect(model.contactWrite.isSaved)
        #expect(model.notice == "emergency.done")
        #expect(model.linked?.emergencyContact?.name == "Sami Sample")
        let keys = await me.server.writeKeys
        #expect(keys.count == 2 && Set(keys).count == 1)
    }

    @Test func ownDetailsSendOnlyWhatChangedAndCanBeCleared() async throws {
        let me = try await SignedIn(.employee)
        let model = try await account(me)
        await model.load()
        model.edit(.details)
        await model.saveDetails()
        #expect(model.editor == nil)
        #expect(await me.server.writeKeys.isEmpty, "nothing changed, nothing sent")
        model.edit(.details)
        model.detailsDraft.preferredName = "Sam"
        model.detailsDraft.homeAddress = "١٢ Sample Street"
        await model.saveDetails()
        #expect(model.notice == "details.done")
        #expect(model.linked?.preferredName == "Sam")
        #expect(model.linked?.homeAddress == "12 Sample Street")
        model.edit(.details)
        model.detailsDraft.preferredName = ""
        await model.saveDetails()
        #expect(model.linked?.preferredName == nil)
        #expect(model.linked?.homeAddress == "12 Sample Street", "what was not sent is kept")
        model.edit(.details)
        model.detailsDraft.relationship = String(repeating: "x", count: 61)
        await model.saveDetails()
        #expect(model.editor == .details, "the form stays open on a refusal")
        #expect(model.detailsWrite.problem != nil)
    }

    @Test func disjointProfileChangesArePreservedAfterFreshReview() async throws {
        let me = try await SignedIn(.employee)
        let model = try await account(me)
        await model.load()
        model.edit(.details)
        model.detailsDraft.preferredName = "Mona Sample"
        _ = try await me.api.updateProfile(me.scope, key: UUID(), change: .details(
            ProfileDetails(homeAddress: "Remote sample address")
        )).get()
        await model.saveDetails()
        #expect(model.notice == "details.done")
        #expect(model.linked?.preferredName == "Mona Sample")
        #expect(model.linked?.homeAddress == "Remote sample address")
        #expect(await me.server.writeKeys.count == 2)
    }

    @Test func overlappingProfileChangesRequireExplicitReviewAndFreshConfirmation() async throws {
        let me = try await SignedIn(.employee)
        let model = try await account(me)
        await model.load()
        model.edit(.details)
        model.detailsDraft.preferredName = "My edit"
        _ = try await me.api.updateProfile(me.scope, key: UUID(), change: .details(
            ProfileDetails(preferredName: "Remote edit")
        )).get()
        await model.saveDetails()
        #expect(model.conflictValues == [.preferredName: "Remote edit"])
        #expect(model.detailsDraft.preferredName == "My edit")
        #expect(await me.server.writeKeys.count == 1, "a conflict does not write")
        model.resolve(.preferredName, keepMine: true)
        #expect(model.conflictValues.isEmpty && model.editor == .details)
        #expect(await me.server.writeKeys.count == 1, "review alone does not write")
        _ = try await me.api.updateProfile(me.scope, key: UUID(), change: .details(
            ProfileDetails(preferredName: "Newer remote edit")
        )).get()
        await model.saveDetails()
        #expect(model.conflictValues == [.preferredName: "Newer remote edit"])
        #expect(await me.server.writeKeys.count == 2)
        model.resolve(.preferredName, keepMine: false)
        await model.saveDetails()
        #expect(model.editor == nil)
        #expect(model.linked?.preferredName == "Newer remote edit")
        #expect(await me.server.writeKeys.count == 2)
    }

    @Test func aContactPairPreservesAnUneditedRemoteNumber() async throws {
        let me = try await SignedIn(.employee)
        _ = try await me.api.updateProfile(me.scope, key: UUID(), change: .emergencyContact(
            name: "Sample contact", phone: "01000000000"
        )).get()
        let model = try await account(me)
        await model.load()
        model.edit(.emergency)
        model.emergencyDraft.name = "Updated contact"
        _ = try await me.api.updateProfile(me.scope, key: UUID(), change: .emergencyContact(
            name: "Sample contact", phone: "01110000000"
        )).get()
        await model.saveEmergencyContact()
        #expect(model.conflictValues.isEmpty)
        #expect(model.linked?.emergencyContact?.name == "Updated contact")
        #expect(model.linked?.emergencyContact?.phone == "01110000000")
    }

    @Test func aFailedFreshProfileReadDoesNotAuthorizeASave() async throws {
        let me = try await SignedIn(.employee)
        let model = try await account(me)
        await model.load()
        model.edit(.phone)
        model.phoneDraft = "01110000000"
        await me.server.failNext("/v1/profile", .offline)
        await model.savePhone()
        #expect(model.profile.problem != nil && model.editor == .phone)
        #expect(await me.server.writeKeys.isEmpty)
        await model.savePhone()
        #expect(model.notice == "phone.done")
        #expect(model.linked?.phone == "01110000000")
        #expect(await me.server.writeKeys.count == 1)
    }

    @Test func revokedProfileAccessRetiresAnUnconfirmedWriteWithoutReplay() async throws {
        let me = try await SignedIn(.employee)
        let model = try await account(me)
        await model.load()
        model.edit(.phone)
        model.phoneDraft = "01110000000"
        await me.server.failNext("/v1/profile", .answerLost, skipping: 1)
        await model.savePhone()
        #expect(model.phoneWrite.unconfirmedDraft != nil)
        let keys = await me.server.writeKeys
        await me.server.failNext("/v1/profile", .refused(status: 403, code: "forbidden"))
        await model.retry(.phone)
        #expect(model.phoneWrite.unconfirmedDraft == nil && model.editor == nil && model.linked == nil)
        #expect(await me.server.writeKeys == keys)
    }

    @Test func aMissingPreviouslyVerifiedEmployeeLinkIsNotLimitedWork() async throws {
        let me = try await SignedIn(.employee)
        let model = try await account(me)
        await me.server.failNext("/v1/profile", .refused(status: 404, code: "not_found"))
        await model.load()
        #expect(model.profile.value == nil && model.profile.problem?.kind == .denied)
        #expect(model.linked == nil)
    }
}

@MainActor
@Suite("Account sessions")
struct AccountSessionsModelTests {
    @Test func devicesAreSignedOutButNeverThisOne() async throws {
        let me = try await SignedIn(.employee)
        let model = SessionsModel(api: me.api, scope: me.scope) { _ in }
        await model.load()
        let all = try #require(model.sessions.value)
        let current = try #require(all.first { $0.isCurrent })
        let other = try #require(all.first { !$0.isCurrent })
        await model.signOut(current, name: "this")
        #expect(await !(me.server.requests.contains { $0.hasPrefix("DELETE") }))
        await model.signOut(other, name: "that")
        #expect(model.notice == .signedOut(name: "that"))
        #expect(model.sessions.value?.contains { $0.id == other.id } == false)
        await me.server.failNext("/v1/account/sessions/sign-out-all", .answerLost)
        await model.signOutOthers()
        #expect(model.notice == nil)
        await model.retryOthers()
        let keys = await me.server.writeKeys
        #expect(keys.count == 2 && Set(keys).count == 1)
        #expect(model.notice == .othersSignedOut)
        #expect(model.sessions.value?.map(\.id) == [current.id])
    }

    @Test func confirmedSignOutReplayDoesNotClaimADeviceThatJoinedLaterWasSignedOut() async throws {
        let me = try await SignedIn(.employee)
        let model = SessionsModel(api: me.api, scope: me.scope) { _ in }
        await model.load()
        await me.server.failNext("/v1/account/sessions/sign-out-all", .answerLost)
        await model.signOutOthers()
        #expect(model.others.unconfirmedDraft != nil)
        await me.server.signInAnotherSampleDevice(for: .employee)
        await model.retryOthers()
        #expect(model.notice == .othersStillListed)
        #expect(model.sessions.value?.filter { !$0.isCurrent }.count == 1)
        #expect(model.others.unconfirmedDraft == nil)
        let keys = await me.server.writeKeys
        #expect(keys.count == 2 && Set(keys).count == 1)
    }

    @Test func confirmedSignOutWithoutReadbackIsNotAFailedWriteOrVerifiedAbsence() async throws {
        let me = try await SignedIn(.employee)
        let model = SessionsModel(api: me.api, scope: me.scope) { _ in }
        await model.load()
        // The current-list check and confirmed write succeed; only the refreshed list fails.
        await me.server.failNext("/v1/account/sessions", .offline, skipping: 2)
        await model.signOutOthers()
        #expect(model.notice == .othersUnverified)
        #expect(model.sessions.problem != nil && !model.canAct)
        #expect(model.others.unconfirmedDraft == nil)
        #expect(await me.server.writeKeys.count == 1)
    }

    @Test func aDeviceThatDisappearedDuringConfirmationIsNotRevokedAgain() async throws {
        let me = try await SignedIn(.employee)
        let model = SessionsModel(api: me.api, scope: me.scope) { _ in }
        await model.load()
        let target = try #require(model.sessions.value?.first { !$0.isCurrent })
        _ = try await me.api.signOutSession(me.scope, id: target.id).get()
        let before = await me.server.requests.filter { $0.hasPrefix("DELETE") }.count
        await model.signOut(target, name: "Sample device")
        #expect(model.notice == .notListed(name: "Sample device"))
        #expect(await me.server.requests.filter { $0.hasPrefix("DELETE") }.count == before)
    }

    @Test func aLostDeviceReceiptNeverClaimsThatOurRequestCausedTheSignOut() async throws {
        let me = try await SignedIn(.employee)
        let model = SessionsModel(api: me.api, scope: me.scope) { _ in }
        await model.load()
        let target = try #require(model.sessions.value?.first { !$0.isCurrent })
        await me.server.failNext("/v1/account/sessions/\(target.id)", .answerLost)
        await model.signOut(target, name: "Sample device")
        #expect(model.sessions.value?.contains { $0.id == target.id } == false)
        #expect(model.notice == .notListed(name: "Sample device"))
    }
}

@MainActor
@Suite("Account deletion")
struct DeletionModelTests {
    private func ready(_ person: PreviewPerson) async throws -> (SignedIn, DeletionModel) {
        let me = try await SignedIn(person)
        let model = DeletionModel(api: me.api, scope: me.scope) { _ in }
        await model.load()
        return (me, model)
    }

    @Test func onlyTheExactWordSendsAndABlockedAccountCannot() async throws {
        let (me, model) = try await ready(.employee)
        model.typed = "delete"
        await model.submit()
        #expect(await me.server.writeKeys.isEmpty)
        model.typed = "DELETE"
        await model.submit()
        #expect(model.receipt?.keeps.contains("payroll") == true)

        let (_, blocked) = try await ready(.office)
        blocked.typed = "DELETE"
        #expect(blocked.state.value?.block == .lastAdmin)
        #expect(!blocked.canSubmit)
    }

    @Test func aFailedDeletionCanBeCheckedWithoutDeletingAnything() async throws {
        let (me, model) = try await ready(.employee)
        model.typed = "DELETE"
        await me.server.failNext("/v1/account/deletion", .refused(status: 503, code: "service_unavailable"))
        await model.submit()
        #expect(model.isUnconfirmed && model.isLocked && !model.canSubmit)
        let sent = await me.server.writeKeys.count
        await model.check()
        #expect(await me.server.writeKeys.count == sent, "a check never asks to delete")
        #expect(model.isStillHere && !model.isLocked && model.typed.isEmpty)
        #expect(model.receipt == nil)
    }

    @Test func aCheckThatFindsNoSessionSaysOnlyProbably() async throws {
        let (me, model) = try await ready(.employee)
        model.typed = "DELETE"
        await me.server.failNext("/v1/account/deletion", .answerLost)
        await model.submit()
        await model.check()
        #expect(model.isProbablyDeleted)
        #expect(model.receipt == nil)
    }
}
