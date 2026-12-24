import CoreNetwork
import DesignSystem
import SwiftUI

public struct EmployeeHomeReadView: View {
    private let model: EmployeeReadModel
    private let arabic: Bool

    public init(model: EmployeeReadModel, arabic: Bool) {
        self.model = model
        self.arabic = arabic
    }

    public var body: some View {
        ScreenContainer {
            ScrollView {
                VStack(alignment: .leading, spacing: CGFloat.five.space16) {
                    switch model.home {
                    case .idle, .loading:
                        ProgressView(text("common.loading"))
                    case let .content(identity):
                        identityCard(identity)
                        FiveEmptyState(
                            systemName: "chart.bar",
                            title: text("home.metricsUnavailable"),
                            subtitle: ""
                        )
                    case .denied:
                        FiveEmptyState(systemName: "lock", title: text("common.accessDenied"), subtitle: "")
                    case .empty, .unavailable:
                        FiveEmptyState(
                            systemName: "person.crop.circle.badge.exclamationmark",
                            title: text("home.identityUnavailable"),
                            subtitle: "",
                            actionTitle: text("common.retry"),
                            action: { Task { await model.loadHome() } }
                        )
                    }
                }
                .padding(CGFloat.five.screenMargin)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .refreshable { await model.loadHome() }
        }
        .task(id: model.accessRevision) { await model.loadHome() }
    }

    private func identityCard(_ identity: OwnHomeIdentity) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            if [identity.displayName, identity.jobTitle, identity.roleLabel].allSatisfy({ $0?.isEmpty != false }) {
                Text(text("home.profileDetailsUnavailable"))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
            }
            if let name = identity.displayName, !name.isEmpty {
                Text(name)
                    .font(Font.five.sectionTitle)
                    .accessibilityAddTraits(.isHeader)
            }
            if let title = identity.jobTitle, !title.isEmpty {
                Text(title)
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
            }
            if let label = identity.roleLabel, !label.isEmpty {
                Text(label)
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(CGFloat.five.cardPadding)
        .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.card))
    }

    private func text(_ key: String) -> String {
        FiveLocalization.text(key, language: arabic ? .arabic : .english)
    }
}

public struct OwnLeaveReadView: View {
    private struct Selection: Identifiable {
        let id: String
    }

    @State private var selection: Selection?
    private let model: EmployeeReadModel
    private let arabic: Bool

    public init(model: EmployeeReadModel, arabic: Bool) {
        self.model = model
        self.arabic = arabic
    }

    public var body: some View {
        ScreenContainer {
            ScrollView {
                VStack(alignment: .leading, spacing: CGFloat.five.space16) {
                    if model.canFilterLeave {
                        controls
                    }
                    stateContent
                }
                .padding(CGFloat.five.screenMargin)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .refreshable { await model.refreshLeave() }
        }
        .task(id: model.accessRevision) { await model.loadLeave() }
        .onChange(of: model.accessRevision) { _, _ in selection = nil }
        .sheet(item: $selection) { selected in
            Group {
                if let row = model.leaveRequest(id: selected.id) {
                    detail(row)
                } else {
                    FiveEmptyState(
                        systemName: "exclamationmark.circle",
                        title: text("leave.historyUnavailable"),
                        subtitle: "",
                        actionTitle: text("common.close"),
                        action: { selection = nil }
                    )
                }
            }
            // The presentation host does not reliably inherit the in-app language direction.
            .environment(\.locale, language.locale)
            .environment(\.layoutDirection, language.layoutDirection)
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space12) {
            Picker(
                text("leave.status"),
                selection: Binding(
                    get: { model.leaveStatus },
                    set: { value in Task { await model.setLeaveStatus(value) } }
                )
            ) {
                ForEach(OwnLeaveStatusFilter.allCases, id: \.self) { status in
                    Text(text("leave.status.\(status.rawValue)")).tag(status)
                }
            }
            .pickerStyle(.menu)
            TextField(
                text("common.search"),
                text: Binding(get: { model.searchText }, set: { model.setSearch($0) }),
                prompt: Text(text("common.search")).foregroundStyle(Color.five.inkSecondary)
            )
            .textFieldStyle(.roundedBorder)
            // As in the verified auth fields, explicitly align the native editor's hint.
            .environment(\.layoutDirection, .leftToRight)
            .multilineTextAlignment(arabic ? .trailing : .leading)
            .accessibilityLabel(text("common.search"))
            .accessibilityIdentifier("employee-leave-search")
        }
    }

    @ViewBuilder
    private var stateContent: some View {
        switch model.leave {
        case .idle, .loading:
            ProgressView(text("common.loading"))
        case .denied:
            FiveEmptyState(systemName: "lock", title: text("common.accessDenied"), subtitle: "")
        case .unavailable:
            FiveEmptyState(
                systemName: "exclamationmark.circle",
                title: text("leave.historyUnavailable"),
                subtitle: "",
                actionTitle: text("common.retry"),
                action: { Task { await model.refreshLeave() } }
            )
        case .empty:
            FiveEmptyState(systemName: "calendar", title: text("leave.noRequests"), subtitle: "")
        case let .content(window):
            if window.coverage == .limited {
                Text(text("leave.receivedOnly"))
                    .accessibilityIdentifier("employee-leave-limited")
                    .font(Font.five.hint)
                    .foregroundStyle(Color.five.inkSecondary)
            }
            Text(text("leave.balanceUnavailable"))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
            if model.visibleLeaveRows.isEmpty {
                FiveEmptyState(systemName: "magnifyingglass", title: text("leave.noMatchingLoaded"), subtitle: "")
            } else {
                rows
            }
        }
    }

    private var rows: some View {
        VStack(spacing: CGFloat.five.space8) {
            ForEach(model.visibleLeaveRows) { row in
                Button {
                    selection = Selection(id: row.id)
                } label: {
                    VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                        Text(row.leaveTypeName ?? text("leave.typeUnavailable"))
                            .font(Font.five.rowTitle)
                        Text(dateRange(row))
                            .font(Font.five.secondary)
                            .foregroundStyle(Color.five.inkSecondary)
                        statusLabel(row.status)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(CGFloat.five.space16)
                    .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.row))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("employee-leave-row")
            }
            if model.canRevealMoreLeaveRows {
                FiveButton(text("leave.loadMore"), role: .secondary) {
                    model.revealMoreLeaveRows()
                }
            }
        }
    }

    private func detail(_ row: OwnLeaveRequest) -> some View {
        LeaveDetailPresentation {
            VStack(alignment: .leading, spacing: CGFloat.five.space16) {
                Text(row.leaveTypeName ?? text("leave.typeUnavailable"))
                    .font(Font.five.sectionTitle)
                    .accessibilityAddTraits(.isHeader)
                Text(dateRange(row))
                    .font(Font.five.body)
                statusLabel(row.status)
                VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                    Text(text("leave.workdays"))
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                    Text(workdays(row.workdays))
                        .font(Font.five.body)
                }
                if let reason = row.reason, !reason.isEmpty {
                    Text(text("leave.note")).font(Font.five.secondary)
                    Text(reason).font(Font.five.body)
                }
                if let note = row.decisionNote, !note.isEmpty {
                    Text(text("leave.decisionNote")).font(Font.five.secondary)
                    Text(note).font(Font.five.body)
                }
                FiveButton(text("common.close"), role: .secondary) {
                    selection = nil
                }
                .accessibilityIdentifier("employee-leave-close")
            }
        }
    }

    @ViewBuilder
    private func statusLabel(_ status: String) -> some View {
        if let kind = FiveStatusKind(rawValue: status), [.pending, .approved, .rejected].contains(kind) {
            FiveStatusBadge(kind: kind, label: text("leave.status.\(status)"))
        } else if status == "cancelled" {
            Text(text("leave.status.cancelled"))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
        } else {
            Text(text("leave.status.unknown"))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
        }
    }

    private func dateRange(_ row: OwnLeaveRequest) -> String {
        let language: FiveAppLanguage = arabic ? .arabic : .english
        guard let start = FiveLocalization.dateOnly(row.startDate, language: language),
              let end = FiveLocalization.dateOnly(row.endDate, language: language)
        else {
            return text("leave.dateUnavailable")
        }
        return start == end ? start : "\(start) – \(end)"
    }

    private func workdays(_ value: EmployeeReadQuantity) -> String {
        guard case let .verified(number) = value, number.isFinite, number >= 0, number < Double(Int.max) else {
            return text("leave.workdaysUnavailable")
        }
        let language: FiveAppLanguage = arabic ? .arabic : .english
        if number.rounded() == number, let count = FiveLocalization.dayCount(Int(number), language: language) {
            return count
        }
        let formatted = FiveLocale.formatDecimal(
            Decimal(number),
            locale: language.locale,
            fractionDigits: 2
        )
        return "\(formatted) \(text("leave.daysUnit"))"
    }

    private var language: FiveAppLanguage {
        arabic ? .arabic : .english
    }

    private func text(_ key: String) -> String {
        FiveLocalization.text(key, language: language)
    }
}

/// Keep the short detail sheet content-sized; longer notes and larger text can use native detents and scroll.
private struct LeaveDetailPresentation<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var compactDetent: PresentationDetent = .medium
    @State private var selectedDetent: PresentationDetent = .medium
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ScreenContainer {
            ScrollView {
                content
                    .padding(CGFloat.five.screenMargin)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.height
                    } action: { height in
                        fit(to: height)
                    }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .presentationDetents([compactDetent, .large], selection: $selectedDetent)
        .presentationDragIndicator(.visible)
    }

    private func fit(to height: CGFloat) {
        guard height.isFinite, height > 0 else {
            return
        }
        // Only compact short content. For a long note or accessibility text size, keep native scroll/large.
        let next: PresentationDetent = !dynamicTypeSize.isAccessibilitySize && height <= 420
            ? .height(height.rounded(.up)) : .medium
        if compactDetent != next {
            compactDetent = next
            if selectedDetent != .large {
                selectedDetent = next
            }
        }
        if dynamicTypeSize.isAccessibilitySize {
            selectedDetent = .large
        }
    }
}
