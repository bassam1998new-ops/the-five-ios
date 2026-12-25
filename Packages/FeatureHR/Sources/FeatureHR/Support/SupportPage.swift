import CoreNetwork
import DesignSystem
import SwiftUI

struct SupportPage: View {
    @State private var model: SupportModel
    @State private var form: SupportFormModel?
    @State private var selected: SupportTicket?

    init(context: HRFeatureContext) {
        _model = State(initialValue: SupportModel(context: context))
    }

    private var copy: WorkCopy {
        WorkCopy(language: model.context.language, table: "Support")
    }

    var body: some View {
        List {
            Section {
                Button {
                    form = SupportFormModel(context: model.context, reload: model.load)
                } label: {
                    Label(copy("add"), systemImage: "plus")
                        .frame(minHeight: CGFloat.five.minTapTarget)
                }
                .accessibilityIdentifier("support-add")
            }
            Section(copy(model.tickets.value?.canViewAll == true ? "tickets.all" : "tickets")) {
                RecordRows(load: model.tickets, language: copy.language, retry: model.load) { page in
                    if page.tickets.isEmpty {
                        Text(copy("empty"))
                            .foregroundStyle(Color.five.inkSecondary)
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
        .task { await model.load() }
        .refreshable { await model.load() }
        .navigationDestination(item: $selected) { ticket in
            SupportTicketView(model: model.threadModel(for: ticket), copy: copy)
        }
        .sheet(item: $form) { form in
            SupportFormSheet(model: form, copy: copy) { self.form = nil }
        }
    }

    private func row(_ ticket: SupportTicket) -> some View {
        Button {
            selected = ticket
        } label: {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(ticket.subject)
                    .font(Font.five.headline)
                    .foregroundStyle(Color.five.ink)
                Text(SupportText.status(ticket.status, copy))
                Text(copy("sent", copy.day(of: ticket.createdAt)))
            }
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.inkSecondary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
            .accessibilityElement(children: .combine)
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
