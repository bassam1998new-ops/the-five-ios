#if DEBUG
import SwiftUI

public enum TakeoverListsScreen: String, Sendable {
    case home
    case leave
    case detail
}

public enum TakeoverListsFixtureState: String, Sendable, Equatable {
    case normal
    case empty
    case busy
    case failed
    case refreshing
    case refreshFailed
    case paging
    case pagingFailed
}

/// A navigable, synthetic-only review gallery. It has no production network or actor.
public struct TakeoverListsGallery: View {
    private enum Route: Hashable {
        case leave
        case detail(Int)
    }

    private enum Filter: String, CaseIterable, Identifiable {
        case all
        case pending
        case approved
        case rejected

        var id: Self {
            self
        }

        func includes(_ status: FiveStatusKind) -> Bool {
            self == .all || rawValue == status.rawValue
        }
    }

    private let arabic: Bool
    private let appearance: ColorScheme
    @State private var path: [Route]
    @State private var fixtureState: TakeoverListsFixtureState
    @State private var query = ""
    @State private var filter: Filter = .all
    @State private var pageLimit = 3

    public init(
        appearance: ColorScheme = .light,
        arabic: Bool = false,
        screen: TakeoverListsScreen = .home,
        fixtureState: TakeoverListsFixtureState = .normal
    ) {
        self.appearance = appearance
        self.arabic = arabic
        _fixtureState = State(initialValue: fixtureState)
        switch screen {
        case .home:
            _path = State(initialValue: [])
        case .leave:
            _path = State(initialValue: [.leave])
        case .detail:
            _path = State(initialValue: [.leave, .detail(1)])
        }
    }

    public var body: some View {
        NavigationStack(path: $path) {
            home
                .navigationDestination(for: Route.self) { destination in
                    switch destination {
                    case .leave:
                        leaveList
                    case let .detail(id):
                        if let request = requests.first(where: { $0.id == id }) {
                            detail(for: request)
                        } else {
                            ContentUnavailableView(
                                localized("Request not found", "لم يتم العثور على الطلب"),
                                systemImage: "doc"
                            )
                        }
                    }
                }
        }
        .environment(\.locale, samples.locale)
        .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
        .preferredColorScheme(appearance)
        .tint(Color.five.ink)
    }

    private var home: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                    Text(localized("Annual leave remaining", "المتبقي من الإجازة السنوية"))
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                    Text(samples.dayCount(12))
                        .font(Font.five.numbers(Font.five.largeTitle))
                        .foregroundStyle(Color.five.ink)
                    Text(localized("8 of 20 days used", "تم استخدام 8 من 20 يومًا"))
                        .font(Font.five.footnote)
                        .foregroundStyle(Color.five.inkSecondary)
                    ProgressView(value: 8, total: 20)
                        .tint(Color.five.moduleAccentLeave)
                        .accessibilityLabel(localized("Annual leave used", "الإجازة السنوية المستخدمة"))
                        .accessibilityValue(localized("8 of 20 days", "8 من 20 يومًا"))
                }
                .padding(.vertical, CGFloat.five.space8)
                NavigationLink(value: Route.leave) {
                    TakeoverRichRow(
                        title: localized("My leave", "إجازاتي"),
                        subtitle: localized("View balances and requests", "عرض الرصيد والطلبات"),
                        leading: .symbol(name: "calendar", tint: Color.five.moduleAccentLeave)
                    )
                }
            } header: {
                TakeoverListSectionHeader(title: localized("Leave", "الإجازات"))
            }
            Section {
                if let request = requests.first {
                    requestLink(request)
                }
            } header: {
                TakeoverListSectionHeader(title: localized("Latest request", "أحدث طلب"))
            }
        }
        .fiveTakeoverNativeList()
        .navigationTitle(Text(localized("Home", "الرئيسية")))
    }

    private var leaveList: some View {
        List {
            if fixtureState == .busy || fixtureState == .failed {
                Section {
                    if fixtureState == .busy {
                        TakeoverListStateRow(
                            kind: .busy,
                            title: localized("Loading requests…", "جارٍ تحميل الطلبات…")
                        )
                    } else {
                        failureRow()
                    }
                }
            } else {
                Section {
                    if fixtureState == .refreshing {
                        TakeoverListStateRow(
                            kind: .busy,
                            title: localized("Refreshing requests…", "جارٍ تحديث الطلبات…")
                        )
                    }
                    if fixtureState == .refreshFailed {
                        TakeoverListStateRow(
                            kind: .failed,
                            title: localized("Couldn't refresh", "تعذر تحديث الطلبات"),
                            explanation: localized(
                                "The previous results are still visible.",
                                "لا تزال النتائج السابقة معروضة."
                            ),
                            actionTitle: localized("Retry", "إعادة المحاولة"),
                            action: reset
                        )
                    }
                    if displayedRequests.isEmpty {
                        emptyRow
                    } else {
                        ForEach(displayedRequests) { request in
                            requestLink(request)
                        }
                        pagingRow
                    }
                } header: {
                    TakeoverListSectionHeader(
                        title: localized("Requests", "الطلبات"),
                        context: resultCount
                    )
                }
            }
        }
        .fiveTakeoverNativeList()
        .navigationTitle(Text(localized("My leave", "إجازاتي")))
        .searchable(text: $query, prompt: Text(localized("Search leave", "ابحث في الإجازات")))
        .refreshable { await refreshFixtures() }
        .onChange(of: query) { _, _ in pageLimit = 3 }
        .onChange(of: filter) { _, _ in pageLimit = 3 }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker(localized("Status", "الحالة"), selection: $filter) {
                        ForEach(Filter.allCases) { option in
                            Text(filterTitle(option)).tag(option)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Image(
                        systemName: filter == .all
                            ? "line.3.horizontal.decrease.circle"
                            : "line.3.horizontal.decrease.circle.fill"
                    )
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityHidden(true)
                }
                .accessibilityLabel(localized("Filter by status", "تصفية حسب الحالة"))
                .accessibilityValue(filterTitle(filter))
            }
        }
    }

    private func requestLink(_ request: TakeoverSampleLeaveRequest) -> some View {
        NavigationLink(value: Route.detail(request.id)) {
            TakeoverRichRow(
                title: request.type,
                subtitle: samples.dateRange(request),
                leading: .symbol(name: "calendar", tint: Color.five.moduleAccentLeave),
                value: samples.dayCount(request.days),
                status: .init(kind: request.status, label: request.status.defaultLabel(arabic: arabic))
            )
        }
    }

    private func detail(for request: TakeoverSampleLeaveRequest) -> some View {
        List {
            Section {
                TakeoverRichRow(
                    title: request.type,
                    subtitle: samples.dateRange(request),
                    leading: .symbol(name: "calendar", tint: Color.five.moduleAccentLeave),
                    value: samples.dayCount(request.days),
                    status: .init(kind: request.status, label: request.status.defaultLabel(arabic: arabic))
                )
            }
            Section {
                TakeoverRichRow(title: localized("From", "من"), value: samples.fullDate(request.start))
                TakeoverRichRow(title: localized("To", "إلى"), value: samples.fullDate(request.end))
                TakeoverRichRow(title: localized("Duration", "المدة"), value: samples.dayCount(request.days))
                if request.type == localized("Annual leave", "إجازة سنوية") {
                    TakeoverRichRow(
                        title: localized("Remaining annual leave", "رصيد الإجازة السنوية المتبقي"),
                        value: samples.dayCount(12)
                    )
                }
            } header: {
                TakeoverListSectionHeader(title: localized("Request details", "تفاصيل الطلب"))
            }
            Section {
                Text(request.note)
                    .font(Font.five.body)
                    .foregroundStyle(Color.five.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, CGFloat.five.space4)
            } header: {
                TakeoverListSectionHeader(title: localized("Note", "ملاحظة"))
            }
        }
        .fiveTakeoverNativeList()
        .navigationTitle(Text(localized("Leave request", "طلب إجازة")))
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

extension TakeoverListsGallery {
    @ViewBuilder
    private var pagingRow: some View {
        if fixtureState == .paging {
            TakeoverListStateRow(kind: .busy, title: localized("Loading more…", "جارٍ تحميل المزيد…"))
        } else if fixtureState == .pagingFailed {
            TakeoverListStateRow(
                kind: .failed,
                title: localized("Couldn't load more", "تعذر تحميل المزيد"),
                explanation: localized("These requests are still available.", "لا تزال هذه الطلبات متاحة."),
                actionTitle: localized("Retry", "إعادة المحاولة"),
                action: loadMore
            )
        } else if filteredRequests.count > displayedRequests.count {
            TakeoverListStateRow(
                kind: .more,
                title: localized("More requests", "طلبات أخرى"),
                actionTitle: localized("Show more", "عرض المزيد"),
                action: loadMore
            )
        }
    }

    private var emptyRow: TakeoverListStateRow {
        if !query.isEmpty || filter != .all {
            return TakeoverListStateRow(
                kind: .empty,
                title: localized("No matching requests", "لا توجد طلبات مطابقة"),
                explanation: localized("Try another search or status.", "جرّب بحثًا أو حالة أخرى."),
                actionTitle: localized("Clear filters", "مسح التصفية"),
                action: clearFilters
            )
        }
        return TakeoverListStateRow(
            kind: .empty,
            title: localized("No leave requests", "لا توجد طلبات إجازة"),
            explanation: localized("Your leave requests will appear here.", "ستظهر طلبات إجازاتك هنا.")
        )
    }

    private func failureRow() -> some View {
        TakeoverListStateRow(
            kind: .failed,
            title: localized("Couldn't load requests", "تعذر تحميل الطلبات"),
            explanation: localized("Try again to reload the sample list.", "أعد المحاولة لتحميل القائمة التجريبية."),
            actionTitle: localized("Retry", "إعادة المحاولة"),
            action: reset
        )
    }

    private var filteredRequests: [TakeoverSampleLeaveRequest] {
        guard fixtureState != .empty else { return [] }
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return requests.filter { request in
            filter.includes(request.status) && (
                needle.isEmpty
                    || request.type.localizedCaseInsensitiveContains(needle)
                    || request.status.defaultLabel(arabic: arabic).localizedCaseInsensitiveContains(needle)
                    || samples.dateRange(request).localizedCaseInsensitiveContains(needle)
            )
        }
    }

    private var displayedRequests: [TakeoverSampleLeaveRequest] {
        Array(filteredRequests.prefix(pageLimit))
    }

    private var resultCount: String {
        let total = FiveLocale.formatInteger(filteredRequests.count, locale: samples.locale)
        let shown = FiveLocale.formatInteger(displayedRequests.count, locale: samples.locale)
        return localized("\(shown) of \(total)", "\(shown) من \(total)")
    }

    @MainActor
    private func refreshFixtures() async {
        fixtureState = .refreshing
        try? await Task.sleep(for: .milliseconds(300))
        reset()
    }

    private func reset() {
        fixtureState = .normal
        pageLimit = 3
    }

    private func loadMore() {
        fixtureState = .normal
        pageLimit += 3
    }

    private func clearFilters() {
        query = ""
        filter = .all
        pageLimit = 3
    }

    private func filterTitle(_ value: Filter) -> String {
        switch value {
        case .all: localized("All statuses", "كل الحالات")
        case .pending: FiveStatusKind.pending.defaultLabel(arabic: arabic)
        case .approved: FiveStatusKind.approved.defaultLabel(arabic: arabic)
        case .rejected: FiveStatusKind.rejected.defaultLabel(arabic: arabic)
        }
    }

    private func localized(_ english: String, _ arabicText: String) -> String {
        arabic ? arabicText : english
    }

    private var samples: TakeoverLeaveSampleData {
        TakeoverLeaveSampleData(arabic: arabic)
    }

    private var requests: [TakeoverSampleLeaveRequest] {
        samples.requests
    }
}

private extension View {
    func fiveTakeoverNativeList() -> some View {
        #if os(iOS)
        listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.five.canvas)
        #else
        listStyle(.inset)
            .scrollContentBackground(.hidden)
            .background(Color.five.canvas)
        #endif
    }
}
#endif
