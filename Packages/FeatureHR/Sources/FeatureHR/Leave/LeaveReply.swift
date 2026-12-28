import CoreNetwork
import DesignSystem
import Foundation
import SwiftUI

extension LeaveModel {
    func replyWrite(for id: UUID) -> SafeWrite<String, UUID> {
        let question = request(id)?.messages.last(where: { $0.kind == .question })
        if let write = replies[id], write.isSending || write.unconfirmedDraft != nil || replyQuestions[id] == question {
            return write
        }
        replyQuestions[id] = question
        let context = context
        let api = context.ownAPI(.leave, requiring: [.leave]) { [weak self] in
            guard let self, isAdmitted, let question, let row = request(id) else { return false }
            return row.messages.last(where: { $0.kind == .question }) == question
        }
        let write = SafeWrite<String, UUID>.readingFirst(
            landed: { [weak self] text in
                guard let self, isAdmitted, let question else { return .failure(APIProblem(.conflict)) }
                switch await readOwnRequests() {
                case let .success(rows):
                    guard let row = rows.first(where: { $0.id == id }),
                          let index = row.messages.lastIndex(of: question),
                          row.messages.filter({ $0 == question }).count == 1
                    else { return .failure(APIProblem(.conflict)) }
                    let later = row.messages.dropFirst(index + 1)
                    if let first = later.first, first.kind == .reply, first.text == text { return .success(id) }
                    return later.isEmpty && row.status == .moreInfo ? .success(nil) : .failure(APIProblem(.conflict))
                case let .failure(problem): return .failure(problem)
                }
            },
            send: { text, key in
                await api.replyAboutLeave(context.scope, key: key, id: id, message: text)
            }
        )
        replies[id] = write
        return write
    }

    /// Does nothing unless HR is waiting for an answer and the text is one the server takes.
    func reply(to id: UUID, _ message: String) async {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isAdmitted, requests.problem == nil, !requests.isLoading, request(id)?.status == .moreInfo,
              request(id)?.messages.last?.kind == .question, !text.isEmpty,
              text.utf16.count <= LeaveMessage.limit else { return }
        let write = replyWrite(for: id)
        guard write.unconfirmedDraft == nil else { return }
        await write.send(text)
        guard isAdmitted else { return }
        if write.isSaved {
            await replyConfirmed(id)
        } else if let problem = write.problem {
            context.noteEmployeeProblem(problem)
            if [.conflict, .notFound].contains(problem.kind) {
                await refresh()
            }
        }
    }

    /// The form comes back only when a fresh list shows another question.
    func replyConfirmed(_ id: UUID) async {
        await refresh()
        if requests.problem == nil {
            replyWrite(for: id).clear()
        }
    }
}

/// The exchange on the person's own request, and the field that answers an open question.
struct LeaveReplyCard: View {
    let model: LeaveModel
    let request: LeaveRequest
    @State private var text = ""

    private var copy: LeaveCopy {
        LeaveCopy(language: model.context.language)
    }

    private var trimmed: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        if !request.messages.isEmpty || request.status == .moreInfo {
            EmployeeCard(title: copy.text("thread.title")) {
                MessageThread(leave: request.messages, language: model.context.language)
                answer
            }
        }
    }

    @ViewBuilder
    private var answer: some View {
        let write = model.replyWrite(for: request.id)
        if request.status == .moreInfo, !write.isSaved {
            EmployeeNote(text: copy.text("detail.moreInfo"))
            TextField(copy.text("reply.label"), text: $text, axis: .vertical)
                .lineLimit(2 ... 6)
                .textFieldStyle(.roundedBorder)
                .disabled(write.isSending || write.unconfirmedDraft != nil)
                .accessibilityIdentifier("leave-reply-field")
            if trimmed.utf16.count > LeaveMessage.limit {
                EmployeeNote(text: copy.text("reply.tooLong"))
            }
            if write.unconfirmedDraft == nil {
                FiveButton(
                    copy.text(write.isSending ? "reply.busy" : "reply.action"),
                    isDisabled: write.isSending || trimmed.isEmpty || trimmed.utf16.count > LeaveMessage.limit
                ) {
                    Task { await model.reply(to: request.id, text) }
                }
                .accessibilityIdentifier("leave-reply-send")
            }
        }
        LiveWriteNotice(write, language: model.context.language) { _ in
            Task { await model.replyConfirmed(request.id) }
        }
        if write.isSaved {
            EmployeeNote(text: copy.text("reply.sent"))
                .accessibilityIdentifier("leave-reply-sent")
        }
    }
}
