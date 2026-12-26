import CoreContracts
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Pay items from the payroll run person screen")
struct PayrollPayItemsTests {
    private func fromRun(_ number: Int = 703) async throws -> (SignedIn, PayrollPayItemsModel) {
        let owner = try await SignedIn(.owner, server: PreviewServer(enabling: ["payroll"]))
        let context = HRFeatureContext(
            scope: owner.scope,
            api: owner.api,
            space: .management,
            organizationName: "Sample",
            employeeID: nil,
            destinations: [.management(.payrollRuns)],
            features: [.payroll],
            language: .english,
            open: { _ in },
            report: { _ in },
            account: HRAccountActions(setLanguage: { _ in }, signOut: {})
        )
        let id = try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000\(number)"))
        let run = PayrollRunModel(context: context, id: id)
        await run.load()
        let line = try #require(run.lines.first)
        #expect(run.line(line.id)?.employeeID == line.employeeID && line.id != line.employeeID)
        let model = PayrollPayItemsModel(context: context, subject: .init(run: id, employee: line.employeeID))
        await model.load()
        return (owner, model)
    }

    private let bonus = PayItemChange.add(kind: .bonus, label: "Quality", minor: 125_050, installments: nil)

    @Test func createReviewCancelThenConfirmEditAndRemoveOneBonus() async throws {
        let (owner, model) = try await fromRun()
        model.ask(bonus)
        #expect(model.review?.change == bonus)
        model.cancel()
        await model.confirm()
        #expect(await owner.server.writeKeys.isEmpty)
        model.ask(bonus)
        await model.confirm()
        let item = try #require(model.list.value?.items.first)
        #expect(model.write.isSaved && item.minor == 125_050 && item.canChange && item.canRemove)
        #expect(model.list.value?.needsCalculation == true)
        model.ask(.edit(id: item.id, label: "Updated", minor: 125_075))
        await model.confirm()
        #expect(model.list.value?.items.first?.label == "Updated")
        #expect(model.list.value?.items.first?.minor == 125_075)
        model.ask(.remove(id: item.id))
        await model.confirm()
        #expect(model.list.value?.items.isEmpty == true)
        #expect(await owner.server.writeKeys.count == 3)
    }

    @Test func lostAnswerSurvivesNavigationAndUsesSameKey() async throws {
        let (owner, first) = try await fromRun()
        await owner.server.failNext("/pay-items", .answerLost, skipping: 1) // Fresh GET then POST.
        first.ask(bonus)
        await first.confirm()
        #expect(first.write.unconfirmedDraft?.change == bonus)
        #expect(first.list.value?.items.count == 1 && !first.write.isSaved)
        let again = PayrollPayItemsModel(context: first.context, subject: first.subject)
        await again.load()
        #expect(!again.canOffer)
        await again.retry()
        #expect(again.write.isSaved && again.list.value?.items.count == 1)
        let keys = await owner.server.writeKeys
        #expect(keys.count == 2 && Set(keys).count == 1)
    }

    @Test func changedInputAndRevokedRightsNeverSubmitReviewedAmount() async throws {
        let (owner, model) = try await fromRun()
        model.ask(bonus)
        let other = try #require(try PayItemIntent(snapshot: #require(model.list.value),
                                                   change: .add(
                                                       kind: .deduction,
                                                       label: "Other",
                                                       minor: 20,
                                                       installments: nil
                                                   )))
        _ = try await owner.api.changePayItem(owner.scope, key: UUID(), other).get()
        await model.confirm()
        #expect(model.changed && model.review == nil && !model.write.isSaved)
        #expect(await owner.server.writeKeys.count == 1)
        model.ask(bonus)
        await owner.server.setReach("payroll", "none", for: .owner)
        await model.confirm()
        #expect(model.list.value == nil && model.review == nil && !model.canOffer)
        #expect(await owner.server.writeKeys.count == 1)
    }

    @Test func loanAdvanceAndDeductionFollowEntrySpecificRights() async throws {
        let (_, model) = try await fromRun()
        model.ask(.add(kind: .loan, label: "Travel", minor: 100_000, installments: nil))
        #expect(model.review == nil)
        model.ask(.add(kind: .loan, label: "Travel", minor: 100_000, installments: 4))
        await model.confirm()
        let loan = try #require(model.list.value?.items.first)
        #expect(loan.total == 100_000 && loan.remaining == 100_000 && loan.minor == 0 && !loan.canRemove)
        model.ask(.remove(id: loan.id))
        #expect(model.review == nil)
        model.ask(.edit(id: loan.id, label: nil, minor: 100_001))
        #expect(model.review == nil)
        for take in [25000, 0] {
            model.ask(.edit(id: loan.id, label: nil, minor: take))
            await model.confirm()
            #expect(model.list.value?.items.first?.minor == take)
        }
        model.ask(.add(kind: .advance, label: "", minor: 2050, installments: nil))
        await model.confirm()
        let advance = try #require(model.list.value?.items.last)
        #expect(advance.canRemove && !advance.canChange)
        model.ask(.edit(id: advance.id, label: "No", minor: 20))
        #expect(model.review == nil)
        model.ask(.remove(id: advance.id))
        await model.confirm()
        model.ask(.add(kind: .deduction, label: "Uniform", minor: 520, installments: nil))
        await model.confirm()
        #expect(model.list.value?.items.map(\.kind) == [.loan, .deduction])
    }

    @Test func issuedAndEmployeeSpacesCannotOfferChanges() async throws {
        let (owner, model) = try await fromRun(701)
        #expect(model.list.value?.blocked == .notDraft)
        model.ask(bonus)
        #expect(model.review == nil && !model.canOffer)
        let employeeContext = try await owner.context(features: [.payroll], destinations: [.management(.payrollRuns)])
        let wrongSpace = PayrollPayItemsModel(context: employeeContext, subject: model.subject)
        let before = await owner.server.requests.count
        await wrongSpace.load()
        #expect(wrongSpace.list.value == nil && wrongSpace.list.problem?.kind == .denied)
        #expect(await owner.server.requests.count == before)
    }

    @Test func exactWholeHundredthsInBothLanguages() {
        #expect(PayAmountInput.minor("١٢٥٠٫٥٠") == 125_050)
        #expect(PayAmountInput.minor("0,09") == 9)
        #expect(PayAmountInput.minor("10000000.00") == 1_000_000_000)
        for bad in ["1.001", "1,234.56", "-5", "12x", "10000000.01", ""] {
            #expect(PayAmountInput.minor(bad) == nil)
        }
    }
}
