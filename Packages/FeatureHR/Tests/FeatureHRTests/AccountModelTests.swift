import CoreContracts
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Account page")
struct AccountModelTests {
    @Test func anAccountWithoutARecordIsUnlinkedNotBroken() async throws {
        let office = try await SignedIn(.office)
        let model = AccountModel(api: office.api, scope: office.scope) { _ in }
        await model.load()
        #expect(model.profile.value == .unlinked)
        #expect(model.profile.problem == nil)
    }

    @Test func aBadPhoneIsNeverSentAndArabicDigitsAre() async throws {
        let me = try await SignedIn(.employee)
        let model = AccountModel(api: me.api, scope: me.scope) { _ in }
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
        let model = AccountModel(api: me.api, scope: me.scope) { _ in }
        await model.load()
        model.edit(.emergency)
        model.emergencyDraft = EmergencyDraft(name: "Sami Sample", phone: "01000000000")
        await me.server.failNext("/v1/profile", .answerLost)
        await model.saveEmergencyContact()
        #expect(model.contactWrite.unconfirmedDraft != nil)
        #expect(model.notice == nil)
        model.edit(.emergency)
        #expect(model.emergencyDraft.name == "Sami Sample", "the form keeps what is being checked")
        await model.contactWrite.retry()
        #expect(model.contactWrite.isSaved)
        await model.saved("emergency.done")
        #expect(model.notice == "emergency.done")
        #expect(model.linked?.emergencyContact?.name == "Sami Sample")
        let keys = await me.server.writeKeys
        #expect(keys.count == 2 && Set(keys).count == 1)
    }

    @Test func ownDetailsSendOnlyWhatChangedAndCanBeCleared() async throws {
        let me = try await SignedIn(.employee)
        let model = AccountModel(api: me.api, scope: me.scope) { _ in }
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
        await model.others.retry()
        #expect(model.others.isSaved)
        await model.othersConfirmed()
        #expect(model.notice == .othersSignedOut)
        #expect(model.sessions.value?.map(\.id) == [current.id])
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
