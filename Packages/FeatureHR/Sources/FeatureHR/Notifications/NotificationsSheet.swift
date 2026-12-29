import CoreNetwork
import DesignSystem
import SwiftUI

struct NotificationsSheet: View {
    let model: NotificationsModel
    let context: HRFeatureContext

    @Environment(\.dismiss) private var dismiss
    @State private var openedQuestion: NotificationQuestionLink?

    private var language: FiveAppLanguage {
        context.language
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { list in
                List {
                    refusedPage
                    filterSection
                    failedMark
                    content
                }
                // The tapped row may be far down, so the answer is brought into view.
                .onChange(of: model.refusals) {
                    list.scrollTo(Self.refusedID, anchor: .top)
                }
            }
            .navigationTitle(copy("title"))
            .accountInlineTitle()
            .toolbar { toolbar }
            .refreshable { await model.load() }
            .navigationDestination(item: $openedQuestion) { link in
                switch link {
                case let .management(id):
                    PayslipQuestionPage(model: model.payslipQuestionModel(id), language: language)
                case let .employee(itemID):
                    OwnPayslipQuestionPage(itemID: itemID, context: context)
                }
            }
        }
        .task { await model.load() }
    }

    private static let refusedID = "notifications-refused"

    @ViewBuilder
    private var refusedPage: some View {
        if model.isPageRefused {
            Section {
                Label(copy("page.refused"), systemImage: "lock")
                    .font(Font.five.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("notifications-page-refused")
            }
            .id(Self.refusedID)
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(copy("close")) { dismiss() }
                .accessibilityIdentifier("notifications-close")
        }
        ToolbarItem(placement: .confirmationAction) {
            if model.unreadCount > 0 {
                Button(copy("markAll")) {
                    Task { await model.markAllRead() }
                }
                .disabled(model.isMarkingAll)
                .accessibilityIdentifier("notifications-mark-all")
            }
        }
    }

    private var filterSection: some View {
        Section {
            Picker(
                copy("filter"),
                selection: Binding(get: { model.filter }, set: { next in Task { await model.choose(next) } })
            ) {
                Text(copy("filter.all")).tag(NotificationFilter.all)
                Text(copy("filter.unread")).tag(NotificationFilter.unread)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("notifications-filter")
            if model.unreadCount > 0 {
                Text(NotificationsCopy.unread(model.unreadCount, language))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
            }
        }
    }

    @ViewBuilder
    private var failedMark: some View {
        if let target = model.failedTarget, let write = model.failedWrite {
            Section {
                Text(copy("readFailed"))
                    .font(Font.five.secondary)
                    .accessibilityIdentifier("notifications-read-failed")
                LiveWriteNotice(write, language: language) { receipt in
                    Task { await model.confirmed(receipt, target: target, write: write) }
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let value = model.list.value {
            if model.list.problem != nil {
                Section { failure }
            }
            if value.items.isEmpty {
                FiveEmptyState(systemName: "bell", title: copy("empty.title"), subtitle: copy("empty.detail"))
                    .accessibilityIdentifier("notifications-empty")
            }
            ForEach(NotificationsModel.sections(value.items), id: \.group) { section in
                Section(copy("group.\(section.group.rawValue)")) {
                    ForEach(section.items) { item in
                        row(item, group: section.group)
                    }
                }
            }
        } else if let problem = model.list.problem {
            if problem.kind == .unreachable || problem.kind == .tooMany {
                failure
            } else {
                LiveProblemView(problem: problem, language: language) { await model.load() }
            }
        } else {
            LiveStateView(model.list, language: language) { await model.load() } content: { _ in EmptyView() }
        }
    }

    private var failure: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            Text(copy("failed.title"))
                .font(Font.five.headline)
                .accessibilityAddTraits(.isHeader)
            Text(copy("failed.detail"))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
            Button(copy("retry")) {
                Task { await model.load() }
            }
            .frame(minHeight: CGFloat.five.minTapTarget)
            .accessibilityIdentifier("notifications-retry")
        }
    }

    private func row(_ item: NotificationItem, group: NotificationGroup) -> some View {
        Button {
            open(item)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: CGFloat.five.space8) {
                Image(systemName: "circle.fill")
                    .font(Font.five.caption)
                    .foregroundStyle(Color.five.info)
                    .opacity(item.isUnread ? 1 : 0)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                    Text(item.title)
                        .font(item.isUnread ? Font.five.headline : Font.five.secondary)
                        .foregroundStyle(Color.five.ink)
                    if let body = item.body {
                        Text(body)
                            .font(Font.five.secondary)
                            .foregroundStyle(Color.five.inkSecondary)
                    }
                    Text(NotificationsCopy.time(item.createdAt, group: group, language))
                        .font(Font.five.caption)
                        .foregroundStyle(Color.five.inkSecondary)
                }
                .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(item.isUnread ? copy("row.unread") : "")
        .accessibilityIdentifier("notification-row")
    }

    private func open(_ item: NotificationItem) {
        Task { await model.markRead(item) }
        let allowed = context.everywhere
        let leaveArrival = ManagementRequestRoute.leaveNotice(item.targetSection)
        if let arrival = leaveArrival, context.isCurrent(), allowed.contains(.management(.leaves)) {
            dismiss()
            context.openManagementRequest(arrival)
            return
        }
        if NotificationQuestionLink.match(item.targetSection) != .unrelated {
            openedQuestion = model.openQuestion(item, features: context.features, allowed: allowed.contains)
            if model.isPageRefused {
                AccessibilityNotification.Announcement(copy("page.refused")).post()
            }
            return
        }
        if let destination = model.open(item, features: context.features, allowed: allowed.contains) {
            dismiss()
            context.open(destination)
        } else if model.isPageRefused {
            AccessibilityNotification.Announcement(copy("page.refused")).post()
        }
    }

    private func copy(_ key: String) -> String {
        NotificationsCopy.text(key, language)
    }
}
