import CoreContracts
import CoreNetwork
@testable import DesignSystem
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Payslip question review and exact notification links")
struct PayslipQuestionModelTests {
    private struct Session {
        let employee: SignedIn
        let owner: SignedIn
        let item: UUID
        let question: UUID
        let inbox: ApprovalsModel
        let model: PayslipQuestionModel
    }

    private func session() async throws -> Session {
        let server = PreviewServer(enabling: ["payroll"])
        let employee = try await SignedIn(.employee, server: server)
        let owner = try await SignedIn(.owner, server: server)
        let payslips = try await employee.api.myPayslips(employee.scope).get()
        let item = try #require(payslips.first?.id)
        let question = try await employee.api.sendPayslipProblem(
            employee.scope, key: UUID(), id: item, draft: .init(category: .salary, message: "Sample question")
        ).get()
        let context = try await owner.context(
            features: [.payroll, .leave], destinations: [.management(.requests), .management(.payrollOverview)]
        )
        let inbox = ApprovalsModel(source: .inbox, context: context)
        await inbox.reload()
        let model = inbox.questionModel(question)
        await model.load()
        return Session(employee: employee, owner: owner, item: item, question: question, inbox: inbox, model: model)
    }

    @Test func aQuestionIsNotAGenericApproveRejectAndRealAnswerIsReceiptGated() async throws {
        let session = try await session()
        let row = try #require(session.inbox.rows.first { $0.id.kind == .payslipQuestion })
        #expect(row.id.id == session.question && !row.canDecide && session.model.canCompose)
        let before = await session.owner.server.writeKeys.count
        await session.inbox.decide(row.id, .approve)
        #expect(await session.owner.server.writeKeys.count == before)
        #expect(PayslipQuestionAnswer(action: .reply, message: " ") == nil)
        #expect(PayslipQuestionAnswer(action: .resolve, message: String(repeating: "x", count: 301)) == nil)

        let reviewed = try #require(session.model.detail.value)
        let answer = try #require(PayslipQuestionAnswer(action: .resolve, message: "Sample resolution"))
        await session.owner.server.failNext("/answer", .answerLost)
        await session.model.submit(answer, reviewed: reviewed)
        #expect(session.model.confirmedAction == nil)
        #expect(session.model.write.unconfirmedDraft == answer && !session.model.canCompose)
        await session.inbox.reload()
        #expect(session.inbox.unconfirmed.map(\.id.id) == [session.question])
        #expect(session.inbox.questionModel(session.question) === session.model)
        await session.model.retry()
        #expect(session.model.confirmedAction == .resolve)
        #expect(session.model.detail.value?.thread.status == .done)
        #expect(session.inbox.unconfirmed.isEmpty && session.inbox.count(.payslipQuestion) == 0)
        let keys = await Array(session.owner.server.writeKeys.suffix(2))
        #expect(keys.count == 2 && Set(keys).count == 1)
    }

    @Test func changedThreadRequiresReviewButPermissionRevokedRetiresIt() async throws {
        let session = try await session()
        let model = session.model
        let reviewed = try #require(model.detail.value)
        let other = try await SignedIn(.office, server: session.owner.server)
        let answer = try #require(PayslipQuestionAnswer(action: .reply, message: "Other answer"))
        _ = try await other.api.answerPayslipQuestion(other.scope, key: UUID(), id: session.question, answer: answer)
            .get()
        let before = await session.owner.server.writeKeys.count
        await model.submit(answer, reviewed: reviewed)
        #expect(model.isStale && model.confirmedAction == nil)
        #expect(await session.owner.server.writeKeys.count == before)
        let updated = try #require(model.detail.value)
        await session.owner.server.setReach("payroll", "none", for: .owner)
        await model.submit(answer, reviewed: updated)
        #expect(model.isRetired && !model.canCompose && model.confirmedAction == nil)
        #expect(await session.owner.server.writeKeys.count == before)
    }

    @Test func notificationLinksKeepTheTwoSubjectsSeparate() async throws {
        let session = try await session()
        let model = session.model
        let office = NotificationsModel(api: session.owner.api, scope: session.owner.scope) { _ in }
        await office.load()
        let asked = try #require(office.list.value?.items
            .first { $0.targetSection?.hasPrefix("/requests/payroll/") == true })
        let all: Set<HRSpaceDestination> = [.management(.requests), .management(.payrollOverview)]
        #expect(office
            .openQuestion(asked, features: [.payroll], allowed: all.contains) == .management(session.question))
        #expect(office.openQuestion(asked, features: [.payroll], allowed: { $0 == .management(.requests) }) == nil)
        #expect(office.isPageRefused)

        let reviewed = try #require(model.detail.value)
        try await model.submit(
            #require(PayslipQuestionAnswer(action: .reply, message: "Sample answer")),
            reviewed: reviewed
        )
        let employee = NotificationsModel(api: session.employee.api, scope: session.employee.scope) { _ in }
        await employee.load()
        let answered = try #require(employee.list.value?.items.first {
            $0.targetSection?.hasPrefix("/payslips-mine/help/") == true
        })
        let target = employee.openQuestion(answered, features: [.payslips]) { $0 == .employee(.payslips) }
        #expect(target == .employee(session.item))
        let thread = try await session.employee.api.ownPayslipQuestion(session.employee.scope, itemID: session.item)
            .get()
        #expect(thread.requestID == session.question)
        #expect(thread.messages.map(\.text) == ["Sample question", "Sample answer"])
        #expect(employee.openQuestion(answered, features: [.payslips], allowed: { _ in false }) == nil)
        #expect(employee.isPageRefused)
    }

    @Test(arguments: [
        "/requests/payroll", "/requests/payroll/1", "/requests/payroll/../../me",
        "/payslips-mine/help", "/payslips-mine/help/1", "/payslips-mine/help?item=x",
        "/requests/payroll/00000000-0000-4000-8000-000000000001?item=other",
    ])
    func linkSubjectsAreStrict(link: String) {
        #expect(NotificationQuestionLink.match(link) == .invalid)
    }

    @Test func questionCopyIsPresentInEnglishAndArabic() {
        let english = FiveFeatureLocalization.keys(language: .english, table: "Approvals")
        let arabic = FiveFeatureLocalization.keys(language: .arabic, table: "Approvals")
        #expect(english == arabic)
        #expect(english.contains("question.review.resolve"))
    }
}

extension PayslipQuestionModelTests {
    @Test func bothEntryPointsShareAnUnconfirmedAnswerAndRetirementClearsIt() async throws {
        let session = try await session()
        let owner = session.owner
        let store = PayslipQuestionStore(scope: owner.scope, authorityRevision: 1, space: .management)
        let inbox = ApprovalsModel(
            source: .inbox, api: owner.api, scope: owner.scope, opensPayslipQuestions: true, questionStore: store
        ) { _ in }
        let bell = NotificationsModel(api: owner.api, scope: owner.scope, questionStore: store) { _ in }

        // Start in the notification before opening Requests.
        let fromBell = bell.payslipQuestionModel(session.question)
        await fromBell.load()
        let reviewed = try #require(fromBell.detail.value)
        let answer = try #require(PayslipQuestionAnswer(action: .reply, message: "Reply once"))
        await owner.server.failNext("/answer", .answerLost)
        await fromBell.submit(answer, reviewed: reviewed)
        #expect(fromBell.write.unconfirmedDraft == answer)
        await inbox.reload()

        let fromInbox = inbox.questionModel(session.question)
        #expect(fromInbox === fromBell)
        #expect(inbox.unconfirmed.map(\.id.id) == [session.question])
        let conflicting = try #require(PayslipQuestionAnswer(action: .resolve, message: "No second intent"))
        let before = await owner.server.writeKeys.count
        await fromInbox.submit(conflicting, reviewed: reviewed)
        #expect(await owner.server.writeKeys.count == before && !fromInbox.canCompose)
        await fromInbox.retry()
        #expect(fromBell.confirmedAction == .reply)
        let keys = await owner.server.writeKeys
        #expect(keys.suffix(2).count == 2 && Set(keys.suffix(2)).count == 1)

        let other = try await SignedIn(.lead, server: owner.server)
        #expect(!store.matches(scope: other.scope, authorityRevision: 1, space: .management))
        #expect(!store.matches(scope: owner.scope, authorityRevision: 2, space: .management))
        #expect(!store.matches(scope: owner.scope, authorityRevision: 1, space: .employee))
        let wrongScope = store.model(id: session.question, api: other.api, scope: other.scope) { _ in }
        #expect(wrongScope.isRetired && wrongScope.detail.value == nil)
        let current = try #require(fromBell.detail.value)
        await owner.server.failNext("/answer", .answerLost)
        await fromBell.submit(conflicting, reviewed: current)
        #expect(fromBell.write.unconfirmedDraft == conflicting)

        store.retire()
        #expect(fromBell.isRetired && fromInbox.detail.value == nil && fromBell.write.unconfirmedDraft == nil)
        #expect(bell.payslipQuestionModel(session.question).isRetired)
        let last = await owner.server.writeKeys.count
        await fromInbox.retry()
        #expect(await owner.server.writeKeys.count == last)
    }
}
