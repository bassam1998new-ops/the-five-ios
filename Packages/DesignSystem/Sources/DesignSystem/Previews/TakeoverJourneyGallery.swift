#if DEBUG
import SwiftUI

/// A connected synthetic navigation journey. The preview never calls authentication, HR, or AI services.
public struct TakeoverJourneyGallery: View {
    private let appearance: ColorScheme
    private let linkedProducts: Bool
    @State private var arabic: Bool
    @State private var session: TakeoverJourneySession

    public init(
        appearance: ColorScheme = .light,
        arabic: Bool = false,
        start: TakeoverJourneyStart = .home,
        linkedProducts: Bool = true
    ) {
        self.appearance = appearance
        self.linkedProducts = linkedProducts
        _arabic = State(initialValue: arabic)
        _session = State(initialValue: TakeoverJourneySession(start: start))
    }

    public var body: some View {
        Group {
            if session.authenticated {
                tabShell
            } else {
                TakeoverAuthGallery(
                    appearance: appearance,
                    arabic: arabic,
                    onAuthenticated: { session.authenticated = true },
                    onLanguageChange: { arabic = $0 }
                )
            }
        }
        .environment(\.locale, Locale(identifier: arabic ? "ar_SA" : "en_US"))
        .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
        .preferredColorScheme(appearance)
        .tint(Color.five.ink)
    }

    private var tabShell: some View {
        TabView(selection: $session.tab) {
            homeTab
                .tabItem {
                    Label(localized("Home", "الرئيسية"), systemImage: "house")
                }
                .tag(TakeoverJourneyTab.home)
            NavigationStack { dinaTab }
                .tabItem { Label(localized("Dina", "دينا"), systemImage: "bubble.left.and.bubble.right") }
                .tag(TakeoverJourneyTab.dina)
            NavigationStack { moreTab }
                .tabItem { Label(localized("More", "المزيد"), systemImage: "ellipsis.circle") }
                .tag(TakeoverJourneyTab.more)
        }
    }

    @ViewBuilder
    private var homeTab: some View {
        if session.product == .hr {
            NavigationStack(path: $session.hrPath) {
                TakeoverJourneyHome(
                    arabic: arabic,
                    latest: session.records(arabic: arabic).first
                )
                .toolbar {
                    ToolbarItem(placement: .navigation) { productMenu }
                }
                .navigationDestination(for: TakeoverJourneyRoute.self) { route in
                    destination(route)
                        .takeoverJourneyHideTabBar()
                }
            }
            .onChange(of: session.hrPath) { oldPath, newPath in
                if oldPath.last == .myLeave, case let .leaveDetail(id)? = newPath.last {
                    session.listAnchor = id
                }
            }
        } else {
            NavigationStack {
                workplaceHome
                    .toolbar {
                        ToolbarItem(placement: .navigation) { productMenu }
                    }
            }
        }
    }

    @ViewBuilder
    private func destination(_ route: TakeoverJourneyRoute) -> some View {
        switch route {
        case .myLeave:
            TakeoverJourneyLeaveList(arabic: arabic, session: $session)
        case let .leaveDetail(id):
            if let record = session.records(arabic: arabic).first(where: { $0.id == id }) {
                TakeoverJourneyDetail(arabic: arabic, record: record)
            } else {
                unavailable
            }
        case .requestLeave:
            TakeoverLeaveRequestScreen(
                appearance: appearance,
                arabic: arabic,
                typeID: $session.draft.typeID,
                range: $session.draft.range,
                note: $session.draft.note,
                showsCancel: true,
                onReview: { session.beginReview() },
                onCancel: { session.cancelRequest() }
            )
        case .reviewLeave:
            reviewScreen
        case let .leaveReceipt(id):
            receiptScreen(id)
        }
    }

    @ViewBuilder
    private var reviewScreen: some View {
        if let snapshot = session.reviewSnapshot, let typeID = snapshot.typeID {
            TakeoverLeaveReviewScreen(
                appearance: appearance,
                arabic: arabic,
                typeID: typeID,
                range: snapshot.range,
                note: snapshot.note,
                onSubmit: { session.submitReview() },
                onEdit: { session.editReview() }
            )
        } else {
            unavailable
        }
    }

    @ViewBuilder
    private func receiptScreen(_ id: Int) -> some View {
        if let record = session.records(arabic: arabic).first(where: { $0.id == id && $0.isLocalSample }) {
            TakeoverJourneyReceipt(
                arabic: arabic,
                record: record,
                onDone: { session.returnToList() },
                onView: { session.showReceiptRecord(id) }
            )
        } else {
            unavailable
        }
    }

    @ViewBuilder
    private var productMenu: some View {
        if linkedProducts {
            Menu {
                Picker(localized("Switch product", "تبديل المنتج"), selection: $session.product) {
                    ForEach(TakeoverJourneyProduct.allCases) { product in
                        Label(productName(product), systemImage: productSymbol(product))
                            .tag(product)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                HStack(spacing: CGFloat.five.space8) {
                    Image(systemName: productSymbol(session.product))
                        .accessibilityHidden(true)
                    Text(productName(session.product))
                    Image(systemName: "chevron.down")
                        .font(Font.five.caption.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .font(Font.five.headline)
                .frame(minHeight: CGFloat.five.minTapTarget)
            }
            .accessibilityIdentifier("journey-product-switcher")
            .accessibilityLabel(localized("Switch product", "تبديل المنتج"))
            .accessibilityValue(productName(session.product))
        } else {
            Text(productName(.hr))
                .font(Font.five.headline)
                .accessibilityIdentifier("journey-product-title")
        }
    }
}

extension TakeoverJourneyGallery {
    private var workplaceHome: some View {
        List {
            Section {
                TakeoverRichRow(
                    title: localized("Sample workspace", "مساحة عمل تجريبية"),
                    leading: .symbol(name: "building.2.fill", tint: Color.five.productTintWorkplace)
                )
                Button {
                    session.openLeave()
                } label: {
                    TakeoverRichRow(
                        title: localized("Open HR leave", "افتح إجازات الموارد البشرية"),
                        leading: .symbol(name: "calendar", tint: Color.five.moduleAccentLeave)
                    )
                }
                .accessibilityIdentifier("journey-workplace-hr")
            } footer: {
                Text(localized(
                    "This review demonstrates the HR leave journey.",
                    "تعرض هذه المعاينة رحلة الإجازات في الموارد البشرية."
                ))
            }
        }
        .takeoverJourneyList()
        .navigationTitle(Text(localized("Workplace", "مساحة العمل")))
    }

    private var dinaTab: some View {
        List {
            Section {
                HStack(spacing: CGFloat.five.space12) {
                    DinaOrb(size: .inline)
                    Text(localized("Local shortcuts", "اختصارات المعاينة"))
                        .font(Font.five.rowTitle)
                }
                Button {
                    session.openLeave()
                } label: {
                    TakeoverRichRow(title: localized("View my leave", "عرض إجازاتي"))
                }
                .accessibilityIdentifier("journey-dina-leave")
                Button {
                    session.openRequest()
                } label: {
                    TakeoverRichRow(title: localized("Request leave", "طلب إجازة"))
                }
                .accessibilityIdentifier("journey-dina-request")
            } footer: {
                Text(localized(
                    "Dina is not connected to an AI service in this review.",
                    "دينا غير متصلة بخدمة ذكاء اصطناعي في هذه المعاينة."
                ))
            }
        }
        .takeoverJourneyList()
        .navigationTitle(Text(localized("Dina", "دينا")))
    }

    private var moreTab: some View {
        List {
            Section {
                Picker(localized("Language", "اللغة"), selection: $arabic) {
                    Text("English").tag(false)
                    Text("العربية").tag(true)
                }
                .accessibilityIdentifier("journey-language")
                Button(role: .destructive) {
                    session.signOut()
                } label: {
                    Text(localized("Exit sample session", "إنهاء الجلسة التجريبية"))
                }
                .accessibilityIdentifier("journey-sign-out")
            } footer: {
                Text(localized("Only local review data is cleared.", "سيتم مسح بيانات المعاينة المحلية فقط."))
            }
        }
        .takeoverJourneyList()
        .navigationTitle(Text(localized("More", "المزيد")))
    }

    private var unavailable: some View {
        ContentUnavailableView(
            localized("Sample not found", "لم يتم العثور على الطلب التجريبي"),
            systemImage: "doc"
        )
    }

    private func productName(_ product: TakeoverJourneyProduct) -> String {
        switch product {
        case .hr: localized("HR", "الموارد البشرية")
        case .workplace: localized("Workplace", "مساحة العمل")
        }
    }

    private func productSymbol(_ product: TakeoverJourneyProduct) -> String {
        switch product {
        case .hr: "person.2.fill"
        case .workplace: "building.2.fill"
        }
    }

    private func localized(_ english: String, _ arabicText: String) -> String {
        arabic ? arabicText : english
    }
}

extension View {
    func takeoverJourneyList() -> some View {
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

    @ViewBuilder
    func takeoverJourneyHideTabBar() -> some View {
        #if os(iOS)
        toolbar(.hidden, for: .tabBar)
        #else
        self
        #endif
    }
}
#endif
