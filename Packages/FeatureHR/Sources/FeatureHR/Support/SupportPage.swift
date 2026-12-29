import CoreNetwork
import DesignSystem
import SwiftUI

struct SupportPage: View {
    @State private var model: SupportModel
    @State private var form: SupportFormModel?
    @State private var selected: UUID?

    init(context: HRFeatureContext) {
        _model = State(initialValue: SupportModel(context: context))
    }

    private var copy: WorkCopy {
        WorkCopy(language: model.context.language, table: "Support")
    }

    private var addTitle: String {
        if model.isSendingTicket { return copy.shared("saving") }
        return model.hasUnconfirmedTicket ? copy.shared("write.retrySame") : copy("add")
    }

    var body: some View {
        List {
            Section {
                FiveButton(
                    addTitle, isDisabled: model.isSendingTicket || !model.context.has(.support),
                    systemName: model.hasUnconfirmedTicket ? "arrow.clockwise" : "plus"
                ) {
                    form = model.formForNewTicket()
                }
                .accessibilityIdentifier("support-add")
            }
            Section(copy(model.tickets.value?.canViewAll == true ? "tickets.all" : "tickets")) {
                RecordRows(load: model.tickets, language: copy.language, retry: model.load) { page in
                    if page.tickets.isEmpty {
                        FiveEmptyRow(systemName: "questionmark.circle", text: copy("empty"))
                            .accessibilityIdentifier("support-empty")
                    }
                    ForEach(page.tickets) { row($0) }
                    if let problem = model.moreProblem {
                        Text(problem.message ?? LiveCopy.title(problem, language: copy.language))
                            .foregroundStyle(Color.five.destructive)
                    }
                    if page.hasMore {
                        Button(copy("more")) { Task { await model.loadMore() } }
                            .frame(minHeight: CGFloat.five.minTapTarget)
                            .disabled(model.isLoadingMore)
                            .accessibilityIdentifier("support-more")
                    }
                }
            }
        }
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .task { await model.load() }
        .refreshable { await model.load() }
        .navigationDestination(item: $selected) { id in
            SupportTicketView(model: model.threadModel(id: id), copy: copy)
        }
        .sheet(item: $form) { shown in
            SupportFormSheet(model: shown, copy: copy) {
                guard form === shown else { return }
                model.dismissForm(shown)
                form = nil
            }
        }
    }

    private func row(_ ticket: SupportTicket) -> some View {
        Button {
            selected = ticket.id
        } label: {
            FiveRecordRow(
                ticket.subject, subtitle: copy("sent", copy.day(of: ticket.createdAt)),
                leading: .symbol("bubble.left"), showsChevron: true
            ) {
                BoardRecordBadge(
                    title: SupportText.status(ticket.status, copy),
                    tone: BoardRecordPresentation.supportTone(ticket.status)
                )
            }
        }
        .accessibilityIdentifier("support-row")
    }
}

enum SupportText {
    static func status(_ status: String, _ copy: WorkCopy) -> String {
        let known = ["open", "waiting", "in_progress", "resolved", "closed"]
        return copy(known.contains(status) ? "status.\(status)" : "status.other")
    }

    static func kind(_ kind: String, _ copy: WorkCopy) -> String {
        copy("kind.\(SupportKind(rawValue: kind)?.rawValue ?? "other")")
    }

    static func severity(_ severity: String, _ copy: WorkCopy) -> String {
        copy("severity.\(SupportSeverity(rawValue: severity)?.rawValue ?? "other")")
    }
}
