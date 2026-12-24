import CoreNetwork
import DesignSystem
import SwiftUI

/// Read-only native entry point. The shell injects the independently authorized model/area.
public struct PayrollBusinessReadView: View {
    private struct RowSelection: Identifiable { let id: String }

    private let model: PayrollBusinessModel
    private let area: PayrollBusinessArea
    private let arabic: Bool
    @State private var selection: RowSelection?

    public init(model: PayrollBusinessModel, area: PayrollBusinessArea, arabic: Bool) {
        self.model = model
        self.area = area
        self.arabic = arabic
    }

    private var copy: PayrollBusinessCopy {
        .init(language: arabic ? .arabic : .english)
    }

    public var body: some View {
        ScreenContainer {
            ScrollView {
                VStack(alignment: .leading, spacing: CGFloat.five.space16) {
                    header
                    stateContent
                }
                .padding(CGFloat.five.screenMargin)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .refreshable { await refresh() }
        }
        .task(id: model.accessRevision) { await refresh() }
        .onChange(of: area) { _, _ in Task { await refresh() } }
        .onChange(of: model.accessRevision) { _, _ in selection = nil }
        .sheet(item: $selection) { selected in
            ScreenContainer {
                ScrollView {
                    VStack(alignment: .leading, spacing: CGFloat.five.space16) {
                        if model.area == area, let row = model.row(id: selected.id), model.canOpen(area) {
                            PayrollBusinessRowDetail(row: row, copy: copy)
                        } else {
                            FiveEmptyState(systemName: "lock", title: copy.unavailable, subtitle: "")
                        }
                        FiveButton(copy.close, role: .secondary) { selection = nil }
                            .accessibilityIdentifier("business-detail-close")
                    }
                    .padding(CGFloat.five.screenMargin)
                }
            }
            .environment(\.locale, copy.language.locale)
            .environment(\.layoutDirection, copy.language.layoutDirection)
        }
    }

    private func refresh() async {
        selection = nil
        await model.load(area)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            Text(copy.title(area)).font(Font.five.title).accessibilityAddTraits(.isHeader)
            Text(copy.subtitle(area)).font(Font.five.secondary).foregroundStyle(Color.five.inkSecondary)
            Label(copy.readOnly, systemImage: "lock")
                .font(Font.five.hint)
                .foregroundStyle(Color.five.inkSecondary)
            if model.isReviewData {
                Text(copy.sample)
                    .font(Font.five.hint)
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityIdentifier("business-synthetic-review")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var stateContent: some View {
        if model.area != area {
            ProgressView(copy.loading)
        } else {
            switch model.state {
            case .idle, .loading:
                ProgressView(copy.loading)
            case .denied:
                FiveEmptyState(systemName: "lock", title: copy.noAccess, subtitle: "")
            case .unavailable:
                FiveEmptyState(systemName: "exclamationmark.circle", title: copy.unavailable,
                               subtitle: copy.text(
                                   "This information could not be verified.",
                                   "تعذر التحقق من هذه المعلومات."
                               ),
                               actionTitle: copy.retry, action: { Task { await refresh() } })
            case .empty:
                FiveEmptyState(systemName: "tray", title: copy.noRecords, subtitle: "")
            case let .content(payload):
                content(payload)
            }
        }
    }

    @ViewBuilder private func content(_ payload: PayrollBusinessPayload) -> some View {
        switch payload {
        case let .overview(data):
            PayrollBusinessSummary.overview(data, copy: copy)
        case .runs, .employees, .reports, .audit:
            listContent
        case let .payrollSettings(data):
            PayrollBusinessSummary.settings(data, copy: copy)
        case let .finance(data):
            PayrollBusinessSummary.finance(data, copy: copy)
        case let .company(data):
            PayrollBusinessSummary.company(data, copy: copy)
        case let .billing(data):
            billingContent(data)
        }
    }

    @ViewBuilder private func billingContent(_ data: PayrollBusinessBilling) -> some View {
        PayrollBusinessSummary.billing(data, copy: copy)
        Text(copy.text("Invoices", "الفواتير")).font(Font.five.sectionTitle).accessibilityAddTraits(.isHeader)
        if data.invoices == nil || (data.invoices?.rows.isEmpty == true && data.invoices?.coverage == .limited) {
            FiveEmptyState(systemName: "doc.text", title: copy.unavailable, subtitle: "")
        } else if data.invoices?.rows.isEmpty == true {
            FiveEmptyState(systemName: "doc.text", title: copy.noRecords, subtitle: "")
        } else {
            listContent
        }
    }

    private var listContent: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space12) {
            if model.coverage == .limited {
                Text(copy.possibleMore).font(Font.five.hint).foregroundStyle(Color.five.inkSecondary)
                    .accessibilityIdentifier("business-partial-window")
            }
            if area != .reports {
                search
            }
            if area == .payrollRuns || area == .payrollHistory {
                runFilter
            }
            if model.visibleRows.isEmpty {
                FiveEmptyState(systemName: "magnifyingglass", title: copy.noMatching, subtitle: "")
            } else {
                rowList
            }
            if model.canRevealMore {
                FiveButton(copy.text("Show more loaded records", "عرض المزيد من السجلات المحمّلة"), role: .secondary) {
                    model.revealMore()
                }
            }
        }
    }

    private var search: some View {
        TextField(searchPrompt, text: Binding(get: { model.searchText }, set: { model.setSearch($0) }))
            .textFieldStyle(.roundedBorder)
            .environment(\.layoutDirection, .leftToRight)
            .multilineTextAlignment(arabic ? .trailing : .leading)
            .accessibilityLabel(searchPrompt)
            .accessibilityIdentifier("business-search")
    }

    private var searchPrompt: String {
        if area == .payrollRuns || area == .payrollHistory {
            return copy.text("Search period (YYYY-MM)", "البحث بالفترة (YYYY-MM)")
        }
        return copy.search
    }

    private var runFilter: some View {
        Picker(copy.text("Run status", "حالة الدورة"), selection: Binding(
            get: { model.runFilter }, set: { model.setRunFilter($0) }
        )) {
            Text(copy.text("All statuses", "كل الحالات")).tag(PayrollBusinessRunStatus?.none)
            ForEach(PayrollBusinessRunStatus.allCases, id: \.self) { status in
                Text(copy.status(status)).tag(Optional(status))
            }
        }
        .pickerStyle(.menu)
    }

    private var rowList: some View {
        VStack(spacing: 0) {
            ForEach(Array(model.visibleRows.enumerated()), id: \.element.id) { index, row in
                Button { selection = .init(id: row.id) } label: {
                    HStack(alignment: .center, spacing: CGFloat.five.space12) {
                        PayrollBusinessRowLabel(row: row, copy: copy)
                        Spacer(minLength: CGFloat.five.space8)
                        Image(systemName: "chevron.forward").foregroundStyle(Color.five.chevron)
                            .accessibilityHidden(true)
                    }
                    .padding(CGFloat.five.space16)
                    .frame(minHeight: 56)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("business-read-row")
                if index + 1 < model.visibleRows.count {
                    Divider().padding(.leading, CGFloat.five.space16)
                }
            }
        }
        .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.card))
    }
}
