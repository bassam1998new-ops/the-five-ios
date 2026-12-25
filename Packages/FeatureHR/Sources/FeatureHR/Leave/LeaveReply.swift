import CoreNetwork
import DesignSystem
import Foundation
import SwiftUI

extension LeaveModel {
    func replyWrite(for id: UUID) -> SafeWrite<String, UUID> {
        if let write = replies[id] {
            return write
        }
        let context = context
        let write = SafeWrite<String, UUID>.readingFirst(
            landed: { text in
                await context.api.leaveRequests(context.scope, of: .me).map { rows in
                    let row = rows.first { $0.id == id }
                    let last = row?.messages.last
                    return last?.kind == .reply && last?.text == text ? id : nil
                }
            },
            send: { text, key in
                await context.api.replyAboutLeave(context.scope, key: key, id: id, message: text)
            }
        )
        replies[id] = write
        return write
    }

    /// Does nothing unless HR is waiting for an answer and the text is one the server takes.
    func reply(to id: UUID, _ message: String) async {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard request(id)?.status == .moreInfo, !text.isEmpty, text.utf16.count <= LeaveMessage.limit else { return }
        let write = replyWrite(for: id)
        guard write.unconfirmedDraft == nil else { return }
        await write.send(text)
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
                LeaveThread(messages: request.messages, language: model.context.language)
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
