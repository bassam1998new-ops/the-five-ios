import CoreNetwork
import DesignSystem
import SwiftUI

/// The requests inbox and the team leave list.
struct ApprovalsPage: View {
    private let language: FiveAppLanguage
    private let context: HRFeatureContext
    @State private var showsAway = false
    @State private var recordsLeave = false
    @State private var showsBalances = false
    @State private var model: ApprovalsModel
    @State private var selected: ApprovalItem.ID?
    @State private var missingArrival = false
    @State private var openingArrival = false

    init(source: ApprovalsModel.Source, context: HRFeatureContext) {
        language = context.language
        self.context = context
        _model = State(initialValue: ApprovalsModel(source: source, context: context))
    }

    private var copy: ApprovalsCopy {
        ApprovalsCopy(language: language)
    }

    private var isTeam: Bool {
        model.source == .teamLeave
    }

    var body: some View {
        List {
            ApprovalNotices(model: model, language: language)
            if missingArrival {
                Section { Text(copy("detail.routeUnavailable")).accessibilityIdentifier("approval-route-unavailable") }
            }
            unconfirmed
            recoverOriginal
            away
            filters
            results
        }
        .fiveBoardList()
        .searchable(text: $model.query, prompt: copy("search"))
        .refreshable { await model.reload() }
        .task(id: context.managementRequestArrival) { await openArrival() }
        .onChange(of: model.status) {
            if !openingArrival { Task { await model.reload(fresh: true) } }
        }
        .onChange(of: model.notice) {
            // A question keeps a row that is still listed open, so what was asked stays in view.
            if case let .asked(id) = model.notice, model.item(id) != nil {
                return
            }
            // A withdrawn approval is said on the page it was withdrawn from.
            if case .withdrawn = model.notice {
                return
            }
            if model.notice != nil {
                selected = nil
            }
        }
        .navigationDestination(item: $selected) { id in
            if id.kind == .payslipQuestion {
                PayslipQuestionPage(model: model.questionModel(id.id), language: language)
            } else {
                ApprovalDetailView(model: model, id: id, language: language)
            }
        }
        .navigationDestination(isPresented: $showsAway) {
            AwayPage(context: context)
        }
        .navigationDestination(isPresented: $showsBalances) {
            TeamBalancesPage(context: context)
        }
        .sheet(isPresented: $recordsLeave) {
            RecordLeaveSheet(context: context) { await model.reload() }
        }
        .accessibilityIdentifier(isTeam ? "team-leave" : "requests-inbox")
    }

    private func openArrival() async {
        missingArrival = false
        guard let arrival = context.managementRequestArrival else {
            await model.reload()
            return
        }
        guard context.isCurrent(), context.consumeManagementRequest(arrival) else { return }
        openingArrival = true
        defer { openingArrival = false }
        let target: ApprovalItem.ID
        switch arrival {
        case let .inbox(id) where !isTeam: target = id
        case let .teamLeave(id) where isTeam:
            model.status = nil
            target = ApprovalItem.ID(kind: .leave, id: id)
        default:
            await model.reload()
            return
        }
        selected = nil
        await model.reload(fresh: true)
        guard context.isCurrent(), !Task.isCancelled else { return }
        if model.currentItem(target) != nil {
            selected = target
        } else {
            missingArrival = true
        }
    }

    /// Offered on team leave only, and not to someone the server has just refused.
    @ViewBuilder
    private var away: some View {
        if isTeam, model.load.problem?.kind != .denied {
            Section {
                Button {
                    showsAway = true
                } label: {
                    FiveRecordRow(copy("away.title"), leading: .symbol("person.badge.clock"), showsChevron: true)
                }
                .accessibilityIdentifier("team-leave-away")
                if context.has(.leaveTeam) {
                    Button {
                        recordsLeave = true
                    } label: {
                        FiveRecordRow(
                            LeaveCopy(language: language).text("record.button"), leading: .symbol("plus"),
                            showsChevron: true
                        )
                    }
                    .accessibilityIdentifier("team-leave-record")
                    Button {
                        showsBalances = true
                    } label: {
                        FiveRecordRow(
                            LeaveCopy(language: language).text("team.balances"), leading: .symbol("chart.bar"),
                            showsChevron: true
                        )
                    }
                    .accessibilityIdentifier("team-leave-balances")
                }
            }
        }
    }

    @ViewBuilder
    private var unconfirmed: some View {
        let visible = model.unconfirmed.filter { item in
            item.id.kind == .payslipQuestion || model.currentItem(item.id) != nil
        }
        if !visible.isEmpty {
            Section(copy("list.unconfirmed")) {
                ForEach(visible) { row($0) }
            }
        }
    }

    @ViewBuilder
    private var recoverOriginal: some View {
        if !model.recoverable.isEmpty {
            Section(copy("list.unconfirmed")) {
                ForEach(model.recoverable, id: \.self) { id in
                    Button {
                        Task { await model.recover(id) }
                    } label: {
                        Label(copy("list.checkOriginal"), systemImage: "arrow.clockwise")
                            .frame(minHeight: CGFloat.five.minTapTarget)
                    }
                    .accessibilityIdentifier("approval-check-original-\(id.id.uuidString.lowercased())")
                }
            }
        }
    }

    @ViewBuilder
    private var filters: some View {
        if isTeam, model.load.problem?.kind != .denied {
            Section {
                Picker(copy("status.filter"), selection: $model.status) {
                    Text(copy("status.all")).tag(TeamLeaveRequest.Status?.none)
                    ForEach(TeamLeaveRequest.Status.allCases, id: \.self) { status in
                        Text(copy.status(status)).tag(TeamLeaveRequest.Status?.some(status))
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("approvals-status-filter")
            }
        } else if !isTeam, model.load.value != nil {
            Section {
                Picker(copy("filter.type"), selection: $model.kind) {
                    Text(filterTitle("filter.all", nil)).tag(ApprovalItem.Kind?.none)
                    Text(filterTitle("filter.attendance", .attendance)).tag(ApprovalItem.Kind?.some(.attendance))
                    Text(filterTitle("filter.leave", .leave)).tag(ApprovalItem.Kind?.some(.leave))
                    Text(filterTitle("filter.details", .details)).tag(ApprovalItem.Kind?.some(.details))
                    Text(filterTitle("filter.service", .service)).tag(ApprovalItem.Kind?.some(.service))
                    if model.count(.payslipQuestion) > 0 || model.kind == .payslipQuestion {
                        Text(filterTitle("filter.payslip", .payslipQuestion))
                            .tag(ApprovalItem.Kind?.some(.payslipQuestion))
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("approvals-type-filter")
            }
        }
    }

    private var results: some View {
        Section {
            if model.load.value != nil {
                Text(copy("list.loadedOnly"))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
            }
            if model.load.value == nil || model.load.problem != nil {
                LiveStateView(model.load, language: language, retry: { await model.reload() }, content: { _ in
                    EmptyView()
                })
            }
            if model.load.value != nil {
                if model.rows.isEmpty {
                    FiveEmptyRow(systemName: "checkmark.circle", text: emptyText)
                        .accessibilityIdentifier("approvals-empty")
                } else {
                    ForEach(model.rows) { row($0) }
                }
            }
        }
    }

    private var emptyText: String {
        if model.load.value?.isEmpty == false {
            return copy("list.noMatch")
        }
        return copy(isTeam ? "team.empty" : "inbox.empty")
    }

    private func filterTitle(_ key: String, _ kind: ApprovalItem.Kind?) -> String {
        copy.format(key, copy.number(model.count(kind)))
    }

    private func row(_ item: ApprovalItem) -> some View {
        Button {
            selected = item.id
        } label: {
            ApprovalRow(item: item, language: language, marksDecision: isTeam)
        }
        .buttonStyle(.plain)
    }
}
