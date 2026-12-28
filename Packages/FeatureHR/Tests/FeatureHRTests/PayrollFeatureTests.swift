import CoreContracts
import CoreNetwork
@testable import DesignSystem
@testable import FeatureHR
import Foundation
import Testing

/// The sample runs: paid, waiting for approval (someone else's) and a draft by the owner.
private enum Sample {
    static let paid = UUID(uuidString: "00000000-0000-4000-8000-000000000701")
    static let reviewed = UUID(uuidString: "00000000-0000-4000-8000-000000000702")
    static let draft = UUID(uuidString: "00000000-0000-4000-8000-000000000703")
}

@MainActor
@Suite("Payroll pages")
struct PayrollFeatureTests {
    private func owner(
        destinations: Set<HRSpaceDestination> = []
    ) async throws -> (SignedIn, HRFeatureContext) {
        let signedIn = try await SignedIn(.owner, server: PreviewServer(enabling: ["payroll", "people"]))
        let context = try await signedIn.context(
            features: [.payroll, .payrollCalculate, .people], destinations: destinations
        )
        return (signedIn, context)
    }

    private func run(_ context: HRFeatureContext, _ id: UUID?) async throws -> PayrollRunModel {
        let model = try PayrollRunModel(context: context, id: #require(id))
        await model.load()
        return model
    }

    private func actionSends(_ server: PreviewServer) async -> Int {
        await server.requests.count { $0.hasPrefix("POST") && $0.hasSuffix("/actions") }
    }

    @Test func eachStatusOffersOnlyItsOwnSteps() async throws {
        #expect(PayrollAction.allowed(for: .draft) == [.submitReview, .cancel])
        #expect(PayrollAction.allowed(for: .reviewed) == [.approve, .cancel])
        #expect(PayrollAction.allowed(for: .approved) == [.markPaid])
        #expect(PayrollAction.allowed(for: .paid).isEmpty && PayrollAction.allowed(for: .cancelled).isEmpty)
        let (signedIn, context) = try await owner()
        let paid = try await run(context, Sample.paid)
        #expect(paid.actions.isEmpty)
        paid.ask(.approve)
        #expect(paid.asking == nil)
        #expect(await actionSends(signedIn.server) == 0)
    }

    @Test func approvingYourOwnRunShowsTheServersRefusal() async throws {
        let (_, context) = try await owner()
        let model = try await run(context, Sample.draft)
        model.ask(.submitReview)
        await model.confirm()
        #expect(model.detail.value?.status == .reviewed)
        model.ask(.approve)
        await model.confirm()
        #expect(model.write.problem?.message == "You cannot approve a payroll run that you created or reviewed.")
        #expect(model.detail.value?.status == .reviewed, "the refusal is about the step, not the page")
    }

    @Test func aRefusedMarkAsPaidKeepsTheRunAndSaysWhy() async throws {
        let (signedIn, context) = try await owner()
        let model = try await run(context, Sample.draft)
        model.ask(.submitReview)
        await model.confirm()
        let office = try await SignedIn(.office, server: signedIn.server)
        let id = try #require(Sample.draft)
        _ = try await office.api.performPayrollAction(office.scope, key: UUID(), id: id, .approve).get()
        await model.load()
        await signedIn.server.failNext("/actions", .refused(status: 409, code: "conflict"))
        model.ask(.markPaid)
        await model.confirm()
        #expect(model.write.problem?.kind == .conflict)
        #expect(model.detail.value?.status == .approved)
        #expect(model.actions == [.markPaid], "the note about the files stays beside it")
    }

    @Test func aLostApprovalIsCheckedWithTheSameKeyAndHappensOnce() async throws {
        let (signedIn, context) = try await owner()
        let model = try await run(context, Sample.reviewed)
        await signedIn.server.failNext("/actions", .answerLost)
        model.ask(.approve)
        await model.confirm()
        #expect(model.write.unconfirmedDraft?.action == .approve)
        #expect(model.actions.isEmpty, "nothing new while the answer is missing")

        let reopened = try await run(context, Sample.reviewed)
        #expect(reopened.write.unconfirmedDraft != nil)
        #expect(reopened.actions.isEmpty)
        await reopened.check()
        guard case let .confirmed(receipt) = reopened.write.phase else {
            Issue.record("expected the server's receipt")
            return
        }
        #expect(receipt.status == .approved)
        #expect(reopened.detail.value?.status == .approved)
        let keys = await signedIn.server.writeKeys
        #expect(keys.count == 2 && Set(keys).count == 1)
    }

    @Test func aRunThatMovedOnStopsBeforeSending() async throws {
        let (signedIn, context) = try await owner()
        let model = try await run(context, Sample.reviewed)
        model.ask(.approve)
        let office = try await SignedIn(.office, server: signedIn.server)
        let id = try #require(Sample.reviewed)
        _ = try await office.api.performPayrollAction(office.scope, key: UUID(), id: id, .cancel).get()
        await model.confirm()
        #expect(model.stop == .changed)
        #expect(model.detail.value?.status == .cancelled, "the new values are shown")
        #expect(await actionSends(signedIn.server) == 1, "only the other person's step was sent")
    }

    @Test func aRunThatCannotBeReadAgainSendsNothing() async throws {
        let (signedIn, context) = try await owner()
        let model = try await run(context, Sample.reviewed)
        model.ask(.approve)
        await signedIn.server.failNext("/runs/", .offline)
        await model.confirm()
        #expect(model.stop == .notSent)
        #expect(await actionSends(signedIn.server) == 0)
    }

    @Test func aMonthWithARunIsRefusedAndANewOneIsCreatedOnce() async throws {
        let (signedIn, context) = try await owner()
        let model = PayrollRunsModel(context: context)
        await model.load()
        await model.loadCurrency()
        model.period = model.months[1]
        await model.create()
        #expect(model.monthAlreadyExists)
        #expect(model.write.problem?.message == "A payroll run already exists for this period.")

        model.period = model.months[0]
        let before = model.runs.value?.items.count ?? 0
        await signedIn.server.failNext("/v1/payroll/runs", .answerLost)
        await model.create()
        #expect(model.write.unconfirmedDraft?.period == model.months[0])
        await model.write.retry()
        guard case .savedEarlier = model.write.phase else {
            Issue.record("expected a confirmation without details")
            return
        }
        await model.load()
        #expect(model.runs.value?.items.count == before + 1)
        #expect(await Set(signedIn.server.writeKeys).count == 2)
    }

    @Test func morePagesAreAddedOnceAndAFilterStartsAgain() async throws {
        let (_, context) = try await owner()
        let model = PayrollRunsModel(context: context, pageSize: 2)
        await model.load()
        #expect(model.runs.value?.items.count == 2)
        await model.loadMore()
        #expect(model.runs.value?.items.count == 3 && model.runs.value?.hasMore == false)
        model.filter = .paid
        await model.load(fresh: true)
        #expect(model.runs.value?.items.map(\.status) == [.paid])
    }

    @Test func theExportIsGoneWhenSharingEnds() async throws {
        let (_, context) = try await owner()
        let model = try await run(context, Sample.paid)
        await model.export()
        let url = try #require(model.exportURL)
        #expect(try String(contentsOf: url, encoding: .utf8).hasPrefix("employee_code,"))
        model.removeExport()
        #expect(model.exportURL == nil)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func losingAccessClearsPayFromMemory() async throws {
        let (signedIn, context) = try await owner(destinations: [.management(.people)])
        let detail = try await run(context, Sample.paid)
        let employees = PayrollEmployeesModel(context: context)
        await employees.load()
        let settings = PayrollSettingsModel(context: context)
        await settings.load()
        #expect(!employees.names.isEmpty)
        #expect(detail.delivery.value != nil)

        await signedIn.server.setReach("payroll", "none", for: .owner)
        await detail.load()
        await employees.load()
        await settings.load()
        #expect(detail.detail.value == nil && detail.delivery.value == nil)
        #expect(employees.employees.value == nil && employees.names.isEmpty)
        #expect(settings.settings.value == nil && settings.form == PayrollSettingsForm())
    }

    @Test func namesNeedAccessToPeople() async throws {
        let (signedIn, context) = try await owner()
        let model = PayrollEmployeesModel(context: context)
        await model.load()
        #expect(model.employees.value?.items.count == 4)
        #expect(model.names.isEmpty)
        #expect(await !signedIn.server.requests.contains { $0.contains("/v1/people") })
    }

    @Test func onlyChangedSettingsAreSentAndALostAnswerIsChecked() async throws {
        let (signedIn, context) = try await owner()
        let model = PayrollSettingsModel(context: context)
        await model.load()
        #expect(model.change.isEmpty && !model.canSave)
        model.form.payDay = 25
        model.form.dailyHours = "٧٫٥"
        var expected = PayrollSettingsChange()
        expected.payDay = 25
        expected.dailyHours = Decimal(string: "7.5")
        #expect(model.change == expected)

        await signedIn.server.failNext("/settings", .answerLost)
        await model.save()
        #expect(model.isLocked)
        #expect(await model.write.retry() == true)
        await model.saved()
        #expect(model.settings.value?.payDay == 25 && model.change.isEmpty)
        #expect(await Set(signedIn.server.writeKeys).count == 1)
        model.form.dailyHours = "25"
        #expect(!model.canSave)
    }

    @Test func emptiedSettingsAreUnsetOnTheServer() async throws {
        let (_, context) = try await owner()
        let model = PayrollSettingsModel(context: context)
        await model.load()
        model.form.payDay = nil
        model.form.language = nil
        #expect(model.change.removed == [.payDay, .payslipLanguage] && model.canSave)
        await model.save()
        #expect(model.settings.value?.payDay == nil && model.settings.value?.payslipLanguage == nil)
        #expect(model.change.isEmpty)
    }

    @Test func theCatalogHasTheSameKeysInBothLanguages() {
        let english = FiveFeatureLocalization.keys(language: .english, table: "Payroll")
        #expect(english.count > 100)
        #expect(english == FiveFeatureLocalization.keys(language: .arabic, table: "Payroll"))
        for language in FiveAppLanguage.allCases {
            let copy = PayrollCopy(language: language)
            for status in PayrollStatus.allCases {
                #expect(copy.status(status) != "status.\(status.rawValue)")
            }
            for action in PayrollAction.allCases {
                for prefix in ["action.", "confirm.title.", "confirm.body.", "notice.done."] {
                    #expect(copy(prefix + action.rawValue) != prefix + action.rawValue)
                }
            }
            #expect(copy.people(11).contains("11"))
        }
    }
}
