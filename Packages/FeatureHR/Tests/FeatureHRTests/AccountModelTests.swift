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
        #expect(await model.contactWrite.retry()?.changed == true)
        let keys = await me.server.writeKeys
        #expect(keys.count == 2 && Set(keys).count == 1)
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
        #expect(await model.others.retry() != nil)
        await model.othersConfirmed()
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

    @Test func aLostAnswerIsCheckedWithTheSameKey() async throws {
        let (me, model) = try await ready(.employee)
        model.typed = "DELETE"
        await me.server.failNext("/v1/account/deletion", .answerLost)
        await model.submit()
        #expect(model.isUnconfirmed && model.isLocked && model.receipt == nil)
        #expect(!model.canSubmit)
        await model.check()
        #expect(model.receipt != nil)
        let keys = await me.server.writeKeys
        #expect(keys.count == 2 && Set(keys).count == 1)
    }

    @Test func aCheckThatFindsNoSessionSaysOnlyProbably() async throws {
        let (me, model) = try await ready(.employee)
        model.typed = "DELETE"
        await me.server.failNext("/v1/account/deletion", .answerLost)
        await model.submit()
        await me.server.failNext("/v1/account/deletion", .refused(status: 401, code: "unauthenticated"))
        await model.check()
        #expect(model.isProbablyDeleted)
        #expect(model.receipt == nil)
    }
}
