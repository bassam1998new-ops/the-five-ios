import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@Suite("Scoped payslip question transport")
struct PayslipQuestionsAPITests {
    private func ask(_ employee: SignedIn) async throws -> (item: UUID, question: UUID) {
        let list = try await employee.api.myPayslips(employee.scope).get()
        let item = try #require(list.first?.id)
        let request = try await employee.api.sendPayslipProblem(
            employee.scope, key: UUID(), id: item,
            draft: PayslipProblemDraft(category: .bonus, message: "Sample bonus question")
        ).get()
        return (item, request)
    }

    @Test func employeeQuestionAndManagementAnswerShareOneThread() async throws {
        let server = PreviewServer(enabling: ["payroll"])
        let employee = try await SignedIn(.employee, server: server)
        let owner = try await SignedIn(.owner, server: server)
        let lead = try await SignedIn(.lead, server: server)
        let request = try await ask(employee)
        #expect(request.item != request.question)

        let listed = try await owner.api.payslipQuestions(owner.scope).get()
        #expect(listed.map(\.id) == [request.question])
        #expect(listed.first?.canReply == true)
        let inbox = try await owner.api.approvalInbox(owner.scope, includePayslipQuestions: true).get()
        #expect(inbox.filter { $0.id.kind == .payslipQuestion }.map(\.id.id) == [request.question])
        #expect(try await lead.api.payslipQuestions(lead.scope).get().isEmpty)
        #expect(await lead.api.payslipQuestion(lead.scope, id: request.question) == .failure(APIProblem(
            .notFound, message: "This sample question was not found."
        )))
        #expect(await owner.api.payslipQuestion(owner.scope, id: request.item).problemKind == .notFound)
        #expect(await owner.api.ownPayslipQuestion(owner.scope, itemID: request.item).problemKind == .notFound)

        let read = try await owner.api.payslipQuestion(owner.scope, id: request.question).get()
        #expect(read.thread.requestID == request.question && read.canReply)
        #expect(read.thread.messages.map(\.action) == [.ask])
        let notices = try await owner.api.notifications(owner.scope, filter: .all).get()
        #expect(notices.items
            .contains { $0.targetSection == "/requests/payroll/\(request.question.uuidString.lowercased())" })

        let response = try #require(PayslipQuestionAnswer(action: .reply, message: "Sample answer"))
        let key = UUID()
        await server.failNext("/answer", .answerLost)
        #expect(await owner.api.answerPayslipQuestion(owner.scope, key: key, id: request.question, answer: response)
            .problemKind == .unreachable)
        #expect(try await owner.api.answerPayslipQuestion(
            owner.scope, key: key, id: request.question, answer: response
        ).get() == request.question)
        let employeeThread = try await employee.api.ownPayslipQuestion(employee.scope, itemID: request.item).get()
        #expect(employeeThread.requestID == request.question)
        #expect(employeeThread.status == .pending)
        #expect(employeeThread.messages.map(\.id).last == key)
        #expect(employeeThread.messages.map(\.text) == ["Sample bonus question", "Sample answer"])
        let answered = try await employee.api.notifications(employee.scope, filter: .all).get()
        #expect(answered.items.filter {
            $0.targetSection == "/payslips-mine/help/\(request.item.uuidString.lowercased())"
        }.count == 1)

        let close = try #require(PayslipQuestionAnswer(action: .resolve, message: "Sample resolution"))
        _ = try await owner.api.answerPayslipQuestion(
            owner.scope, key: UUID(), id: request.question, answer: close
        ).get()
        #expect(try await owner.api.payslipQuestions(owner.scope).get().isEmpty)
        let done = try await employee.api.ownPayslipQuestion(employee.scope, itemID: request.item).get()
        #expect(done.status == .done && done.messages.map(\.action) == [.ask, .reply, .resolve])
        #expect(await owner.api.answerPayslipQuestion(
            owner.scope, key: UUID(), id: request.question, answer: close
        ).problemKind == .conflict)
    }

    @Test func twoEmployeesCannotSeeOrAnswerEachOthersQuestions() async throws {
        let server = PreviewServer()
        let employee = try await SignedIn(.employee, server: server)
        let owner = try await SignedIn(.owner, server: server)
        let person = try await SignedIn(.lead, server: server)
        let first = try await ask(employee)
        let second = try await ask(owner)
        #expect(first.question != second.question && first.item != second.item)
        #expect(try await owner.api.payslipQuestions(owner.scope).get().map(\.id) == [first.question])
        #expect(await employee.api.ownPayslipQuestion(employee.scope, itemID: second.item).problemKind == .notFound)
        #expect(await owner.api.payslipQuestion(owner.scope, id: second.question).problemKind == .notFound)
        let response = try #require(PayslipQuestionAnswer(action: .reply, message: "Not allowed"))
        #expect(await person.api.answerPayslipQuestion(
            person.scope, key: UUID(), id: first.question, answer: response
        ).problemKind == .notFound)
        #expect(await owner.api.answerPayslipQuestion(
            owner.scope, key: UUID(), id: second.question, answer: response
        ).problemKind == .notFound)
    }

    @Test func wrongSubjectReceiptDoesNotConfirmAnAnswer() async throws {
        let owner = try await SignedIn(.owner)
        let api = LiveAPI(
            serverURL: owner.api.serverURL, network: owner.api.network, authorization: owner.api.authorization,
            transport: QuestionReceiptTransport(otherID: UUID())
        )
        let answer = try #require(PayslipQuestionAnswer(action: .reply, message: "Sample answer"))
        #expect(await api.answerPayslipQuestion(
            owner.scope, key: UUID(), id: UUID(), answer: answer
        ).problemKind == .outcomeUnknown)
    }
}

private struct QuestionReceiptTransport: ClientTransport {
    let otherID: UUID

    func send(
        _: HTTPRequest, body _: HTTPBody?, baseURL _: URL, operationID _: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let json = """
        {"ok":true,"data":{"requestId":"\(otherID
            .uuidString)"},"meta":{"requestId":"preview","serverTime":"2026-01-01"}}
        """
        return (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(json))
    }
}

private extension Result where Failure == APIProblem {
    var problemKind: APIProblem.Kind? {
        if case let .failure(problem) = self {
            return problem.kind
        }
        return nil
    }
}
