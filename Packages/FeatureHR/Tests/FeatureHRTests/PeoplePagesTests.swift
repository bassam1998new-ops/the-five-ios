import CoreContracts
import CoreNetwork
@testable import DesignSystem
@testable import FeatureHR
import Foundation
import Testing

private func staffID(_ person: PreviewPerson) throws -> UUID {
    let number = (PreviewPerson.allCases.firstIndex(of: person) ?? 0) + 201
    return try #require(UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", number)))
}

@MainActor
@Suite("People directory and record")
struct PeopleDirectoryTests {
    @Test func theDirectorySearchesFiltersAndReadsInPages() async throws {
        let page = try await StaffPage()
        let model = try PeopleModel(context: page.context, pageSize: 4)
        await model.load()
        let total = try #require(model.directory.value?.total)
        #expect(model.directory.value?.items.count == 4)
        while model.hasMore {
            await model.loadMore()
        }
        let ids = model.directory.value?.items.map(\.id) ?? []
        #expect(ids.count == total)
        #expect(Set(ids).count == total)
        await model.load()
        #expect(model.directory.value?.items.count == total, "a refresh keeps the rows already read")

        model.query.status = .offboarded
        await model.queryChanged(debounce: .zero)
        #expect(model.directory.value?.items.map(\.status) == [.offboarded])
        model.query = PeopleQuery(search: "nobody-by-this-name")
        await model.queryChanged(debounce: .zero)
        #expect(model.directory.value?.total == 0)
        #expect(model.isFiltered)
    }

    @Test func theListNarrowsToOneDepartment() async throws {
        let page = try await StaffPage()
        let model = try PeopleModel(context: page.context)
        await model.load()
        await model.loadDepartments()
        #expect(model.departments == ["Design", "Engineering", "Finance", "Management", "Operations"])

        model.query.department = "Design"
        await model.queryChanged(debounce: .zero)
        #expect(model.directory.value?.items.map(\.department) == ["Design", "Design"])
        #expect(model.isFiltered)
    }

    @Test func aRefusedReadOffersNoDepartments() async throws {
        let page = try await StaffPage(.employee)
        let model = try PeopleModel(context: page.context)
        await model.loadDepartments()
        #expect(model.departments.isEmpty && model.departmentChoices.isEmpty)
        model.query.department = "Design"
        #expect(model.departmentChoices == ["Design"], "the chosen one can still be changed")
    }

    @Test func editingFollowsTheServersAnswerForEachRecord() async throws {
        let owner = try await StaffPage()
        let mine = try PeopleModel(context: owner.context).person(staffID(.employee))
        await mine.load()
        #expect(mine.canEdit)
        #expect(mine.statusChoices == [.onLeave, .offboarded])

        let lead = try await StaffPage(.lead, server: owner.server)
        let team = try PeopleModel(context: lead.context)
        await team.load()
        #expect(team.directory.value?.items.map(\.name) == ["Mona Sample"])
        let theirs = try team.person(staffID(.employee))
        await theirs.load()
        #expect(!theirs.canEdit)
        #expect(theirs.statusChoices.isEmpty)
        await theirs.setStatus(.offboarded)
        theirs.beginEdit()
        #expect(theirs.form == nil)
        #expect(await owner.server.writeKeys.isEmpty)
    }

    @Test func aLostAnswerKeepsTheFormAndChecksWithTheSameKey() async throws {
        let page = try await StaffPage()
        let people = try PeopleModel(context: page.context)
        let id = try staffID(.employee)
        let model = people.person(id)
        await model.load()
        model.beginEdit()
        let form = try #require(model.form)
        #expect(!form.canSave, "nothing has changed")
        form.draft.jobTitle = "Senior designer"
        form.draft.phone = ""
        await page.server.failNext("/details", .answerLost)
        await form.save()
        #expect(form.isLocked)
        #expect(model.savedKey == nil)
        #expect(people.person(id) === model)
        model.beginEdit()
        #expect(model.form === form, "an unknown outcome keeps what was typed")

        await form.write.retry()
        #expect(form.write.isSaved)
        await form.confirmed()
        #expect(model.savedKey == "saved.details")
        #expect(model.record.value?.title == "Senior designer")
        #expect(model.record.value?.phone == nil)
        #expect(model.record.value?.status == .active)
        let keys = await page.server.writeKeys
        #expect(keys.count == 2)
        #expect(Set(keys).count == 1)
    }

    @Test func savingTheWholeRecordKeepsWhatWasNotTouched() async throws {
        let page = try await StaffPage()
        let model = try PeopleModel(context: page.context).person(staffID(.employee))
        await model.load()
        let before = try #require(model.record.value)
        model.beginEdit()
        let form = try #require(model.form)
        await form.loadManagers()
        #expect(form.managers[before.id] == nil, "nobody reports to themself")
        form.draft.birthDate = "1990-05-17"
        await form.save()
        let after = try #require(model.record.value)
        #expect(after.birthDate == "1990-05-17")
        #expect(after.managerID == before.managerID && after.startDate == before.startDate)
        #expect(after.email == before.email && after.code == before.code)
        model.beginEdit()
        let next = try #require(model.form)
        next.draft.startDate = nil
        await next.save()
        #expect(model.record.value?.startDate == nil)
        #expect(model.record.value?.birthDate == "1990-05-17")
    }

    @Test func addingIsOfferedOnlyWhenTheServerSaysSo() async throws {
        let owner = try await StaffPage()
        let lead = try await StaffPage(.lead, server: owner.server)
        let team = try PeopleModel(context: lead.context)
        await team.loadOptions()
        team.beginAdding()
        #expect(!team.canAdd && team.adding == nil)

        let people = try PeopleModel(context: owner.context)
        await people.load()
        await people.loadOptions()
        let total = try #require(people.directory.value?.total)
        people.beginAdding()
        let form = try #require(people.adding)
        form.draft.name = "  "
        #expect(!form.canSave)
        form.draft.name = "Hana Sample"
        form.draft.phone = "٠١١١٢٣٤٥٦٧٨"
        form.draft.email = "not an address"
        await form.save()
        #expect(form.write.problem?.kind == .invalid)
        #expect(people.directory.value?.total == total)
        form.draft.email = ""
        form.edited()
        await form.save()
        #expect(form.write.isSaved)
        #expect(people.directory.value?.total == total + 1)
    }

    @Test func aRefusedStatusChangeIsShownAndNothingChanges() async throws {
        let page = try await StaffPage()
        let model = try PeopleModel(context: page.context).person(staffID(.owner))
        await model.load()
        await model.setStatus(.offboarded)
        #expect(model.write.problem?.kind == .denied)
        #expect(model.write.problem?.message == "The owner account is protected.")
        #expect(model.savedKey == nil)
        #expect(model.record.value?.status == .active)
        #expect(page.reported.map(\.kind) == [.denied])
        await model.setStatus(.onLeave)
        #expect(model.savedKey == "saved.on_leave")
        #expect(model.record.value?.status == .onLeave)
    }

    @Test func addressesThatDoNotLookRightAreNotOpened() {
        #expect(PersonContactLink.call("+20 (100) 000-0000")?.absoluteString == "tel:+201000000000")
        #expect(PersonContactLink.call("ext.") == nil)
        #expect(PersonContactLink.email(["mona.sample", "example.invalid"].joined(separator: "@")) != nil)
        #expect(PersonContactLink.email(["a", "example.invalid?subject=x"].joined(separator: "@")) == nil)
    }
}

@MainActor
@Suite("Access requests and search")
struct PeopleAccessAndSearchTests {
    @Test func askingAgainAfterALostAnswerDoesNotAskTwice() async throws {
        let page = try await StaffPage(.lead)
        let model = try AccessRequestsModel(context: page.context)
        await model.load()
        model.section = "reports"
        #expect(model.draft != nil)
        await page.server.failNext("/v1/access-requests", .answerLost)
        await model.send()
        #expect(model.isLocked)
        let retry = await model.write.retry()
        #expect(retry == nil)
        #expect(model.write.isSaved && model.receipt == nil, "the stored answer confirms without invented details")
        await model.load()
        #expect(model.pending.value?.map(\.section) == ["reports"])
        #expect(!model.choices.contains("reports"))
        #expect(await page.server.requests.count { $0 == "POST /v1/access-requests" } == 2)
        let keys = await page.server.writeKeys
        #expect(keys.count == 2 && Set(keys).count == 1)
    }

    @Test func anotherPendingRequestIsNotTheLostOriginal() async throws {
        let page = try await StaffPage(.lead)
        let model = try AccessRequestsModel(context: page.context)
        await model.load()
        model.section = "reports"
        model.note = "Original request"
        await page.server.failNext("/v1/access-requests", .offline)
        await model.send()
        #expect(model.isLocked)

        // A different, successful action on the same account/section is not a receipt for the first.
        let other = await model.context.api.createAccessRequest(
            model.context.scope, key: UUID(), AccessAskDraft(section: "reports", note: "Other request")
        )
        _ = try other.get()
        await model.send()
        #expect(model.receipt == nil && !model.write.isSaved)
        #expect(model.pending.value?.first?.note == "Other request")
        let keys = await page.server.writeKeys
        #expect(keys.count == 3 && keys.first == keys.last && Set(keys).count == 2)
    }

    @Test func aDualAdmittedPaidPayrollRouteDoesNotOfferDuplicateAccessRequests() async throws {
        let owner = try await SignedIn(.owner)
        let context = try await owner.context(destinations: [.management(.finance), .management(.payrollOverview)])
        let model = AccessRequestsModel(context: context)
        #expect(!model.choices.contains("finance") && !model.choices.contains("payroll"))
    }

    @Test func theCardHidesWhenTheServerRefuses() async throws {
        let page = try await StaffPage()
        await page.server.failNext("/v1/access-requests/pending", .refused(status: 403, code: "forbidden"))
        let model = try AccessRequestsModel(context: page.context)
        await model.load()
        #expect(model.isHidden)
        #expect(page.reported.isEmpty)
    }

    @Test func searchShowsOnlyWhatMayBeOpened() async throws {
        let owner = try await StaffPage()
        let model = try SearchModel(context: owner.context)
        model.text = "s"
        await model.search(debounce: .zero)
        #expect(model.groups.isEmpty)
        #expect(await !owner.server.requests.contains("GET /v1/search"))
        model.text = "sample"
        await model.search(debounce: .zero)
        #expect(Set(model.groups.map(\.kind)) == [.people, .tasks, .projects, .documents])
        model.text = "sample c"
        #expect(model.groups.isEmpty, "an answer never outlives its question")

        let employee = try await StaffPage(.employee, server: owner.server)
        let own = try SearchModel(context: employee.context)
        try #expect(SearchModel.kinds(employee.context) == [.documents])
        own.text = "sample"
        await own.search(debounce: .zero)
        #expect(own.groups.map(\.kind) == [.documents])
    }

    @Test(arguments: ["People", "AccessRequests", "Search"])
    func everyKeyHasEnglishAndArabic(table: String) {
        let english = FiveFeatureLocalization.keys(language: .english, table: table)
        let arabic = FiveFeatureLocalization.keys(language: .arabic, table: table)
        #expect(!english.isEmpty)
        #expect(english == arabic)
    }
}
