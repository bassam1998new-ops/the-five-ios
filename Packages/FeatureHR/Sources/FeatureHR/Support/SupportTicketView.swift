import CoreNetwork
import DesignSystem
import SwiftUI

struct SupportTicketView: View {
    @Bindable var model: SupportThreadModel
    let copy: WorkCopy

    var body: some View {
        List {
            if let thread = model.thread.value {
                summary(thread.ticket)
                Section(copy("body")) {
                    Text(thread.ticket.body)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Section(copy("thread")) {
                    MessageThread(entries: thread.messages.map(entry), language: copy.language)
                    if model.canReply { answer }
                }
            } else {
                LiveStateView(model.thread, language: copy.language, retry: model.load) { _ in
                    EmptyView()
                }
            }
        }
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .navigationTitle(copy("title"))
        .task(id: model.ticketID) { await model.load() }
        .refreshable { await model.load() }
    }

    private func summary(_ ticket: SupportTicket) -> some View {
        Section {
            FiveRecordRow(ticket.subject, leading: .symbol("bubble.left")) {
                BoardRecordBadge(
                    title: SupportText.status(ticket.status, copy),
                    tone: BoardRecordPresentation.supportTone(ticket.status)
                )
            }
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("support-ticket-subject")
            LabeledContent(copy("kind"), value: SupportText.kind(ticket.kind, copy))
            LabeledContent(copy("severity"), value: SupportText.severity(ticket.severity, copy))
            Text(copy("sent", copy.day(of: ticket.createdAt)))
                .foregroundStyle(Color.five.inkSecondary)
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
            FiveButton(
                copy(model.write.isSending ? "reply.sending" : "reply.send"),
                isDisabled: model.write.isSending || model.reply.isEmpty
            ) {
                Task { await model.send() }
            }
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
