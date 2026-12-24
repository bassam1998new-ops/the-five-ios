#if DEBUG
import Foundation
import SwiftUI

struct TakeoverJourneyCopy {
    let arabic: Bool

    var locale: Locale {
        Locale(identifier: arabic ? "ar_SA" : "en_US")
    }

    func text(_ english: String, _ arabicText: String) -> String {
        arabic ? arabicText : english
    }

    func days(_ count: Int?) -> String {
        guard let count else { return text("Not calculated", "لم تُحتسب") }
        let number = FiveLocale.formatInteger(count, locale: locale)
        if arabic {
            switch count {
            case 1: return "يوم واحد"
            case 2: return "يومان"
            case 3 ... 10: return "\(number) أيام"
            default: return "\(number) يومًا"
            }
        }
        return "\(number) \(count == 1 ? "day" : "days")"
    }

    func date(_ value: Date) -> String {
        FiveFormDateRange.display(value, locale: locale)
    }

    func dateRange(_ record: TakeoverJourneyRecord) -> String {
        if record.start == record.end {
            return date(record.start)
        }
        let formatter = DateIntervalFormatter()
        formatter.locale = FiveLocale.westernDigits(for: locale)
        formatter.calendar = FiveFormDateRange.calendar
        formatter.timeZone = .gmt
        formatter.dateTemplate = "yMMMd"
        return formatter.string(from: record.start, to: record.end)
    }

    func filterTitle(_ filter: TakeoverJourneyFilter) -> String {
        switch filter {
        case .all: text("All statuses", "كل الحالات")
        case .pending: FiveStatusKind.pending.defaultLabel(arabic: arabic)
        case .approved: FiveStatusKind.approved.defaultLabel(arabic: arabic)
        case .rejected: FiveStatusKind.rejected.defaultLabel(arabic: arabic)
        case .sample: text("Saved samples", "الطلبات التجريبية المحفوظة")
        }
    }
}

struct TakeoverJourneyHome: View {
    let arabic: Bool
    let latest: TakeoverJourneyRecord?

    private var copy: TakeoverJourneyCopy {
        .init(arabic: arabic)
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                    Text(copy.text("Annual leave remaining", "المتبقي من الإجازة السنوية"))
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                        .accessibilityIdentifier("journey-home")
                    Text(copy.days(12))
                        .font(Font.five.numbers(Font.five.largeTitle))
                        .foregroundStyle(Color.five.ink)
                    ProgressView(value: 8, total: 20)
                        .tint(Color.five.moduleAccentLeave)
                        .accessibilityLabel(copy.text("Annual leave used", "الإجازة السنوية المستخدمة"))
                        .accessibilityValue(copy.text("8 of 20 days", "8 من 20 يومًا"))
                    Text(copy.text("8 of 20 days used", "تم استخدام 8 من 20 يومًا"))
                        .font(Font.five.footnote)
                        .foregroundStyle(Color.five.inkSecondary)
                }
                .padding(.vertical, CGFloat.five.space8)
                NavigationLink(value: TakeoverJourneyRoute.myLeave) {
                    TakeoverRichRow(
                        title: copy.text("My leave", "إجازاتي"),
                        subtitle: copy.text("Balances and requests", "الرصيد والطلبات"),
                        leading: .symbol(name: "calendar", tint: Color.five.moduleAccentLeave)
                    )
                }
                .accessibilityIdentifier("journey-home-leave")
            } header: {
                TakeoverListSectionHeader(title: copy.text("Leave", "الإجازات"))
            }
            if let latest {
                Section {
                    NavigationLink(value: TakeoverJourneyRoute.leaveDetail(latest.id)) {
                        TakeoverJourneyRecordRow(arabic: arabic, record: latest)
                    }
                    .accessibilityIdentifier("journey-home-latest")
                } header: {
                    TakeoverListSectionHeader(title: copy.text("Latest request", "أحدث طلب"))
                } footer: {
                    Text(copy.text("Review · Sample data only", "معاينة · بيانات تجريبية فقط"))
                }
            }
        }
        .takeoverJourneyList()
        .navigationTitle(Text(copy.text("Home", "الرئيسية")))
    }
}

struct TakeoverJourneyRecordRow: View {
    let arabic: Bool
    let record: TakeoverJourneyRecord

    private var copy: TakeoverJourneyCopy {
        .init(arabic: arabic)
    }

    var body: some View {
        TakeoverRichRow(
            title: record.type,
            subtitle: copy.dateRange(record),
            value: record.days.map { copy.days($0) },
            status: .init(kind: record.status, label: record.statusLabel(arabic: arabic))
        )
    }
}

struct TakeoverJourneyLeaveList: View {
    let arabic: Bool
    @Binding var session: TakeoverJourneySession

    private var copy: TakeoverJourneyCopy {
        .init(arabic: arabic)
    }

    private var records: [TakeoverJourneyRecord] {
        session.filteredRecords(arabic: arabic)
    }

    private var visible: [TakeoverJourneyRecord] {
        Array(records.prefix(session.pageLimit))
    }

    private var hasFilter: Bool {
        !session.query.isEmpty || session.filter != .all
    }

    var body: some View {
        ScrollViewReader { scroll in
            List {
                Section {
                    if visible.isEmpty {
                        emptyRow
                    } else {
                        ForEach(visible) { record in
                            NavigationLink(value: TakeoverJourneyRoute.leaveDetail(record.id)) {
                                TakeoverJourneyRecordRow(arabic: arabic, record: record)
                            }
                            .accessibilityIdentifier("journey-leave-row-\(record.id)")
                            .id(record.id)
                        }
                        if visible.count < records.count {
                            Button {
                                session.pageLimit += 3
                            } label: {
                                Text(copy.text("Show more", "عرض المزيد"))
                                    .font(Font.five.headline)
                                    .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget)
                            }
                            .accessibilityIdentifier("journey-leave-more")
                        }
                    }
                } header: {
                    listHeader
                }
            }
            .takeoverJourneyList()
            .onAppear {
                if let anchor = session.listAnchor, visible.contains(where: { $0.id == anchor }) {
                    scroll.scrollTo(anchor, anchor: .center)
                }
            }
            .navigationTitle(Text(copy.text("My leave", "إجازاتي")))
            .searchable(text: $session.query, prompt: Text(copy.text("Search leave", "ابحث في الإجازات")))
            .refreshable { await refresh() }
            .onChange(of: session.query) { _, _ in session.resetListScope() }
            .onChange(of: session.filter) { _, _ in session.resetListScope() }
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    filterMenu
                    Button {
                        session.openRequest()
                    } label: {
                        Label(copy.text("Request leave", "طلب إجازة"), systemImage: "plus")
                    }
                    .accessibilityIdentifier("journey-leave-request")
                }
            }
        }
    }

    private var listHeader: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(copy.text("Requests", "الطلبات"))
                .font(Font.five.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("journey-leave")
            Text(resultCount)
                .font(Font.five.footnote)
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityIdentifier("journey-leave-count")
            if hasFilter, !visible.isEmpty {
                VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                    Text(copy.filterTitle(session.filter))
                        .font(Font.five.footnote)
                        .foregroundStyle(Color.five.inkSecondary)
                    Button(copy.text("Clear filters", "مسح التصفية")) { session.clearFilters() }
                        .font(Font.five.footnote.weight(.semibold))
                        .frame(minHeight: CGFloat.five.minTapTarget)
                        .accessibilityIdentifier("journey-leave-clear")
                }
            }
        }
        .textCase(nil)
    }

    private var resultCount: String {
        let showing = FiveLocale.formatInteger(visible.count, locale: copy.locale)
        let count = FiveLocale.formatInteger(records.count, locale: copy.locale)
        return copy.text("Showing \(showing) of \(count) requests", "عرض \(showing) من \(count) طلبات")
    }

    private var filterMenu: some View {
        Menu {
            Picker(copy.text("Status", "الحالة"), selection: $session.filter) {
                ForEach(TakeoverJourneyFilter.allCases) { filter in
                    Text(copy.filterTitle(filter)).tag(filter)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Image(
                systemName: session.filter == .all
                    ? "line.3.horizontal.decrease.circle"
                    : "line.3.horizontal.decrease.circle.fill"
            )
            .accessibilityHidden(true)
        }
        .accessibilityIdentifier("journey-leave-filter")
        .accessibilityLabel(copy.text("Filter by status", "تصفية حسب الحالة"))
        .accessibilityValue(copy.filterTitle(session.filter))
    }

    @ViewBuilder
    private var emptyRow: some View {
        if hasFilter {
            TakeoverListStateRow(
                kind: .empty,
                title: copy.text("No matching requests", "لا توجد طلبات مطابقة"),
                explanation: copy.text("Try another search or status.", "جرّب بحثًا أو حالة أخرى."),
                actionTitle: copy.text("Clear filters", "مسح التصفية"),
                action: { session.clearFilters() }
            )
            .accessibilityIdentifier("journey-leave-empty")
        } else {
            TakeoverListStateRow(
                kind: .empty,
                title: copy.text("No requests", "لا توجد طلبات"),
                explanation: copy.text("Your requests appear here.", "تظهر طلباتك هنا.")
            )
            .accessibilityIdentifier("journey-leave-empty")
        }
    }

    @MainActor
    private func refresh() async {
        session.refreshList(arabic: arabic)
    }
}
#endif
