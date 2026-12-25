import CoreNetwork
import DesignSystem
import SwiftUI

struct SupportTicketView: View {
    @Bindable var model: SupportThreadModel
    let copy: WorkCopy

    private var ticket: SupportTicket {
        model.thread.value?.ticket ?? model.ticket
    }

    var body: some View {
        List {
            summary
            Section(copy("body")) {
                Text(ticket.body)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Not found means the case is somebody else's: there is no thread to show or answer.
            if model.thread.problem?.kind != .notFound {
                replies
            }
        }
        .navigationTitle(copy("title"))
        .task(id: ticket.id) { await model.load() }
        .refreshable { await model.load() }
    }

    private var summary: some View {
        Section {
            Text(ticket.subject)
                .font(Font.five.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("support-ticket-subject")
            LabeledContent(copy("status"), value: SupportText.status(ticket.status, copy))
            LabeledContent(copy("kind"), value: SupportText.kind(ticket.kind, copy))
            LabeledContent(copy("severity"), value: SupportText.severity(ticket.severity, copy))
            Text(copy("sent", copy.day(of: ticket.createdAt)))
                .foregroundStyle(Color.five.inkSecondary)
        }
    }

    private var replies: some View {
        Section(copy("thread")) {
            LiveStateView(
                model.thread, language: copy.language, retry: { await model.load() },
                content: { thread in
                    MessageThread(entries: thread.messages.map(entry), language: copy.language)
                    answer
                }
            )
        }
    }

    @ViewBuilder
    private var answer: some View {
        TextField(copy("reply"), text: $model.text, axis: .vertical)
            .lineLimit(2 ... 8)
            .disabled(model.write.isSending || model.write.unconfirmedDraft != nil)
            .accessibilityIdentifier("support-reply-field")
        LiveWriteNotice(model.write, language: copy.language) { _ in
            Task { await model.sent() }
        }
        if model.write.unconfirmedDraft == nil {
            Button(copy(model.write.isSending ? "reply.sending" : "reply.send")) {
                Task { await model.send() }
            }
            .frame(minHeight: CGFloat.five.minTapTarget)
            .disabled(model.write.isSending || model.reply.isEmpty)
            .accessibilityIdentifier("support-reply-send")
        }
    }

    private func entry(_ message: SupportMessage) -> MessageThread.Entry {
        MessageThread.Entry(
            title: copy(message.isMine ? "thread.you" : "thread.support"), text: message.text,
            sentAt: message.sentAt, identifier: message.isMine ? "support-message-mine" : "support-message-answer"
        )
    }
}
