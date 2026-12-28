import CoreContracts
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Shared shift editor")
struct ShiftTemplateFeatureTests {
    private func context(_ person: SignedIn) async throws -> HRFeatureContext {
        let base = try await person.context(features: [.attendanceTeam], destinations: [.management(.attendance)])
        return HRFeatureContext(scope: base.scope, api: base.api, space: .management,
                                organizationName: base.organizationName, employeeID: base.employeeID,
                                destinations: base.destinations, features: base.features, language: base.language,
                                open: base.open, report: base.report, account: base.account)
    }

    @Test func loadedPeopleShowsTheLocalizedCountsInOrder() {
        let english = AttendanceCopy(language: .english)
        let arabic = AttendanceCopy(language: .arabic)
        #expect(english.loadedPeople(shown: 25, total: 26) == "People shown: 25 of 26")
        #expect(arabic.loadedPeople(shown: 25, total: 26) == "الأشخاص المعروضون: 25 من 26")
    }

    @Test func validationKeepsOvernightAndCustomDaysAndUnderstandsArabicDigits() {
        var draft = ShiftTemplateDraft()
        draft.name = "  Night  "
        draft.start = "21:00"
        draft.end = "05:00"
        draft.setDay(0, working: true)
        draft.setCustom(0, enabled: true)
        draft.paid = "٧٫٥"
        #expect(draft.edit?.paidHours == 7.5)
        #expect(draft.edit?.overtimeAfterHours == nil)
        #expect(draft.edit?.weekdayHours.first?.start == "21:00")
        draft.setDay(0, working: false)
        #expect(draft.edit == nil && draft.overrides.isEmpty)
        draft.setDay(1, working: true)
        draft.end = "21:10"
        #expect(draft.edit == nil)
    }

    @Test func lostReceiptLivesAcrossReopeningAndCannotCreateASecondWrite() async throws {
        let person = try await SignedIn(.owner, server: PreviewServer(enabling: ["attendance_team"]))
        let context = try await context(person)
        let store = ShiftTemplateStore(scope: context.scope, authorityRevision: 1, space: .management)
        let shifts = ShiftsModel(context: context, templates: store)
        await shifts.load()
        let id = try #require(shifts.shifts.value?.first?.id)
        let model = store.model(id: id, context: context)
        await model.open()
        model.draft.name = "Reviewed morning"
        await model.review()
        #expect(model.confirmation == nil)
        await model.more()
        #expect(model.preview?.people.count == 26)
        model.reviewed = true
        #expect(model.confirmation != nil)
        await person.server.failNext("/template", .answerLost)
        await model.confirm()
        #expect(model.waitsForAnswer && model.receipt == nil)
        let reopened = store.model(id: id, context: context)
        #expect(reopened === model)
        #expect(store.waitingShift == id)
        await reopened.open()
        reopened.draft.name = "Do not send this instead"
        await reopened.review()
        await reopened.confirm()
        #expect(await person.server.writeKeys.count == 1)
        await reopened.retry()
        #expect(reopened.receipt != nil && store.waitingShift == nil)
        let keys = await person.server.writeKeys
        #expect(keys.count == 2 && keys[0] == keys[1])
        await reopened.open()
        #expect(reopened.draft.name == "Reviewed morning")
    }

    @Test func scopeRevisionAndSpaceRetirementDropsUnconfirmedDraftWithoutSending() async throws {
        let person = try await SignedIn(.owner, server: PreviewServer(enabling: ["attendance_team"]))
        let context = try await context(person)
        let owner = ShiftTemplateStoreOwner()
        let store = owner.store(scope: context.scope, authorityRevision: 1, space: .management, isCurrent: true)
        let shifts = ShiftsModel(context: context, templates: store)
        await shifts.load()
        let id = try #require(shifts.shifts.value?.first?.id)
        let model = store.model(id: id, context: context)
        await model.open()
        model.draft.name = "Pending"
        await model.review()
        model.reviewed = true
        await person.server.failNext("/template", .answerLost)
        await model.confirm()
        #expect(model.waitsForAnswer)
        let replacement = owner.store(scope: context.scope, authorityRevision: 2, space: .management, isCurrent: true)
        #expect(store.isRetired && model.isRetired && model.details == nil && model.preview == nil)
        #expect(replacement.waitingShift == nil)
        await model.retry()
        #expect(await person.server.writeKeys.count == 1)
        _ = owner.store(scope: context.scope, authorityRevision: 2, space: .employee, isCurrent: true)
        #expect(replacement.isRetired)
    }
}
