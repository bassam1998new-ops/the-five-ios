import DesignSystem
import SwiftUI

/// Composed within the existing AppShell router. Details use a native sheet, not a second global shell.
public struct HiringWorkToolsReadScreen: View {
    private struct Selection: Identifiable {
        let id: UUID
    }

    @State private var selection: Selection?
    private let model: HiringWorkToolsReadModel
    private let arabic: Bool

    public init(model: HiringWorkToolsReadModel, arabic: Bool) {
        self.model = model
        self.arabic = arabic
    }

    public var body: some View {
        directoryList
            .navigationTitle(title)
            .searchable(
                text: Binding(get: { model.searchText }, set: { model.search($0) }),
                prompt: Text(text("Search loaded records", "ابحث في السجلات المحمّلة"))
            )
            .refreshable { await model.load() }
            .task(id: model.accessRevision) { await model.load() }
            .onChange(of: model.accessRevision) { _, _ in selection = nil }
            .sheet(item: $selection, onDismiss: { model.closeDetail() }, content: { selected in
                detailSheet(selected)
            })
            .environment(\.locale, language.locale)
            .environment(\.layoutDirection, language.layoutDirection)
            .accessibilityIdentifier("hwt-list-\(model.access?.surface.rawValue ?? "unavailable")")
    }

    private var directoryList: some View {
        List {
            switch model.state {
            case .idle, .loading:
                ProgressView(text("Loading", "جارٍ التحميل"))
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .accessibilityIdentifier("hwt-loading")
            case .denied:
                stateRow("lock", text("Access denied", "الوصول غير مسموح"), text(
                    "You do not have permission to view these records.",
                    "ليس لديك إذن لعرض هذه السجلات."
                ), retry: false)
                    .accessibilityIdentifier("hwt-denied")
            case .unavailable:
                unavailable
            case .empty:
                stateRow(icon, text("No records", "لا توجد سجلات"), text(
                    "There are no records in your verified view.",
                    "لا توجد سجلات في العرض المسموح لك."
                ), retry: true)
                    .accessibilityIdentifier("hwt-empty")
            case let .content(window):
                records(window)
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #else
        .listStyle(.inset)
        #endif
    }

    private func detailSheet(_ selected: Selection) -> some View {
        NavigationStack {
            detail(selected.id)
                .navigationTitle(text("Details", "التفاصيل"))
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(text("Done", "تم")) {
                            model.closeDetail()
                            selection = nil
                        }
                    }
                }
        }
        .task(id: selected.id) { await model.openDetail(selected.id) }
        .environment(\.locale, language.locale)
        .environment(\.layoutDirection, language.layoutDirection)
    }
}

private extension HiringWorkToolsReadScreen {
    @ViewBuilder
    var unavailable: some View {
        if model.access?.surface == .pipeline, case .granted? = model.access?.permission {
            stateRow(
                "rectangle.3.group",
                text("Pipeline unavailable", "مسار التوظيف غير متاح"),
                text(
                    "A verified view of applications and their stages is not available. " +
                        "Open Roles or Candidates separately when permitted.",
                    "لا يتوفر عرض موثوق للطلبات ومراحلها. افتح الوظائف أو المرشحين بشكل مستقل عند توفر الإذن."
                ),
                retry: false
            )
            .accessibilityIdentifier("hwt-pipeline-unavailable")
        } else {
            stateRow(icon, text("Records unavailable", "السجلات غير متاحة"), text(
                "We couldn't verify the records for this view. Try again.",
                "تعذر التحقق من السجلات في هذا العرض. حاول مرة أخرى."
            ), retry: true)
                .accessibilityIdentifier("hwt-unavailable")
        }
    }

    @ViewBuilder
    func records(_ window: HiringWorkToolsWindow) -> some View {
        statusFilter
        Section {
            if model.visibleRows.isEmpty {
                stateRow("magnifyingglass", text("No matching loaded records", "لا توجد سجلات محمّلة مطابقة"), text(
                    "Try another search or status.",
                    "جرّب البحث أو حالة أخرى."
                ), retry: false)
            } else {
                ForEach(model.visibleRows) { row in
                    if model.canOpen(row.id) {
                        Button {
                            selection = Selection(id: row.id)
                        } label: {
                            HStack(alignment: .center, spacing: 12) {
                                recordContent(row)
                                Image(systemName: "chevron.forward").font(.caption).foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("hwt-open-record")
                    } else {
                        recordContent(row)
                    }
                }
                if model.canRevealMore {
                    Button(text("Show more loaded records", "عرض المزيد من السجلات المحمّلة")) { model.revealMore() }
                        .accessibilityIdentifier("hwt-reveal-more")
                }
            }
        } header: {
            Text(text("Read-only records", "سجلات للعرض فقط"))
        } footer: {
            if window.coverage == .limited {
                Text(text(
                    "Showing only records received. Search and filters apply to these records, not all records.",
                    "تظهر السجلات المستلمة فقط. ينطبق البحث والتصفية عليها وليس على جميع السجلات."
                ))
                .accessibilityIdentifier("hwt-partial")
            }
        }
    }

    var statusFilter: some View {
        Section {
            Picker(text("Status", "الحالة"), selection: Binding(
                get: { model.filter }, set: { model.selectFilter($0) }
            )) {
                ForEach(model.filters, id: \.self) { filter in
                    Text(status(filter)).tag(filter)
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("hwt-status-filter")
        }
    }

    func recordContent(_ row: HiringWorkToolsRecord, showFacts: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(row.title)
                .font(.headline)
            if let subtitle = row.subtitle, !subtitle.isEmpty {
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
            let facts = row.facts.prefix(2).map { "\(field($0.field)): \($0.value)" }
            if showFacts, !facts.isEmpty {
                Text(facts.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
            }
            Text(status(row.status))
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            ForEach(row.additionalStatuses.sorted(by: { $0.rawValue < $1.rawValue }), id: \.self) {
                Text(status($0)).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    func detail(_ id: UUID) -> some View {
        List {
            if model.selectedID != id {
                ProgressView(text("Loading", "جارٍ التحميل"))
            } else {
                switch model.detailState {
                case let .snapshot(row):
                    detailSections(row, related: [], snapshot: true)
                case let .content(detail):
                    detailSections(detail.record, related: detail.related, snapshot: false)
                case .denied:
                    stateRow("lock", text("Access denied", "الوصول غير مسموح"), "", retry: false)
                case .unavailable:
                    stateRow(
                        "exclamationmark.circle",
                        text("Details unavailable", "التفاصيل غير متاحة"),
                        "",
                        retry: false
                    )
                    Button(text("Retry", "إعادة المحاولة")) { Task { await model.openDetail(id) } }
                case .loading, .idle:
                    ProgressView(text("Loading", "جارٍ التحميل"))
                }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #else
        .listStyle(.inset)
        #endif
        .accessibilityIdentifier("hwt-record-detail")
    }

    @ViewBuilder
    func detailSections(
        _ row: HiringWorkToolsRecord, related: [HiringWorkToolsRelatedRow], snapshot: Bool
    ) -> some View {
        Section {
            recordContent(row, showFacts: false)
                .accessibilityAddTraits(.isHeader)
        } footer: {
            if snapshot {
                Text(text(
                    "Details from the loaded list record. No separate detail data was retrieved.",
                    "التفاصيل من السجل المحمّل في القائمة. لم تُسترجع تفاصيل مستقلة."
                ))
                .accessibilityIdentifier("hwt-snapshot-detail")
            }
        }
        if !row.facts.isEmpty {
            Section(text("Information", "المعلومات")) {
                ForEach(row.facts) { fact in factRow(fact) }
            }
        }
        if !related.isEmpty {
            Section(row.surface == .projects ? text("Project members", "أعضاء المشروع") : text(
                "Applications",
                "الطلبات"
            )) {
                ForEach(related) { record in
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(record.facts) { fact in factRow(fact) }
                    }
                }
            }
        }
    }

    func factRow(_ fact: HiringWorkToolsFact) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(field(fact.field)).font(.caption).foregroundStyle(.secondary)
            Text(fact.value.isEmpty ? text("Unavailable", "غير متاح") : fact.value)
                .font(.body)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    func stateRow(_ symbol: String, _ title: String, _ body: String, retry: Bool) -> some View {
        VStack(alignment: .center, spacing: 12) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(title).font(.headline)
            if !body.isEmpty {
                Text(body).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            if retry {
                Button(text("Retry", "إعادة المحاولة")) { Task { await model.load() } }
                    .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, 16)
    }
}

private extension HiringWorkToolsReadScreen {
    var language: FiveAppLanguage {
        arabic ? .arabic : .english
    }

    var title: String {
        switch model.access?.surface {
        case .projects: text("Projects", "المشاريع")
        case .tasks: text("Tasks", "المهام")
        case .calendar: text("Calendar", "التقويم")
        case .assets: text("Assets", "الأصول")
        case .roles: text("Roles", "الوظائف")
        case .candidates: text("Candidates", "المرشحون")
        case .pipeline: text("Pipeline", "مسار التوظيف")
        case nil: text("Records", "السجلات")
        }
    }

    var icon: String {
        switch model.access?.surface {
        case .projects: "folder"
        case .tasks: "checklist"
        case .calendar: "calendar"
        case .assets: "shippingbox"
        case .roles: "briefcase"
        case .candidates: "person.2"
        case .pipeline: "rectangle.3.group"
        case nil: "square.stack"
        }
    }

    func status(_ value: HiringWorkToolsStatus) -> String {
        HiringWorkToolsCopy.status(value, arabic: arabic)
    }

    func field(_ value: HiringWorkToolsField) -> String {
        HiringWorkToolsCopy.field(value, arabic: arabic)
    }

    func text(_ en: String, _ ar: String) -> String {
        arabic ? ar : en
    }
}
