import XCTest

/// HR looking after a colleague's record from the phone.
final class PeopleJourneyUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor func testAddAPersonEN() {
        add("en")
    }

    @MainActor func testAddAPersonAR() {
        add("ar")
    }

    @MainActor func testEditAColleagueEN() {
        edit("en")
    }

    @MainActor func testEditAColleagueAR() {
        edit("ar")
    }

    @MainActor func testInviteAColleagueEN() {
        invite("en")
    }

    @MainActor func testInviteAColleagueAR() {
        invite("ar")
    }

    @MainActor
    private func add(_ language: String) {
        let journey = directory(language)
        journey.tap("person-add")
        journey.type("Hana Sample", into: "person-field-name")
        journey.tap("person-form-save")
        journey.expect(journey.element("person-form-receipt"))
        journey.capture("person-add-receipt")
    }

    @MainActor
    private func edit(_ language: String) {
        let journey = openKarim(language)
        journey.tap("person-edit")
        journey.type(" II", into: "person-field-job")
        journey.capture("person-edit-form")
        journey.tap("person-form-save")
        journey.expect(journey.element("person-form-receipt"))
    }

    @MainActor
    private func invite(_ language: String) {
        let journey = openKarim(language)
        // Karim has never been invited.
        journey.tap("person-invite-email")
        journey.expect(journey.element("person-invite-result"))
        journey.capture("person-invite")
        journey.tap("person-cancel-invitation")
        journey.confirm(language == "ar" ? "إلغاء الدعوة" : "Cancel the invitation")
        journey.expect(journey.element("person-access-done"))
        journey.capture("person-invite-cancelled")
    }

    @MainActor
    private func directory(_ language: String) -> AppJourney {
        let journey = AppJourney(self, language, person: "owner", features: AppJourney.everyFeature)
        let bar = journey.app.tabBars.firstMatch
        journey.expect(bar)
        bar.buttons.element(boundBy: 1).tap()
        journey.tap("hr-space-page-space.route.people")
        journey.settle("people")
        return journey
    }

    @MainActor
    private func openKarim(_ language: String) -> AppJourney {
        let journey = directory(language)
        let search = journey.app.searchFields.firstMatch
        journey.expect(search)
        search.tap()
        search.typeText("Karim")
        journey.tap("people-row")
        return journey
    }
}
