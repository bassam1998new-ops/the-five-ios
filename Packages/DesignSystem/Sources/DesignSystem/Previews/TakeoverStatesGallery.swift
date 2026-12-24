#if DEBUG
import SwiftUI

/// One synthetic approvals context at a time, never a stack of contradictory states.
public struct TakeoverStatesGallery: View {
    public enum Scenario: String {
        case overview
        case truthfulTotals
        case access
        case verifiedZero
        case partial
        case unavailable

        var initialState: FiveDataStateKind {
            switch self {
            case .overview, .truthfulTotals, .verifiedZero: .verifiedZero
            case .access: .denied
            case .partial: .partial
            case .unavailable: .unavailable
            }
        }

        var exampleStates: [FiveDataStateKind] {
            switch self {
            case .overview: FiveDataStateKind.allCases.filter { $0 != .success }
            case .truthfulTotals: [.verifiedZero, .partial, .unavailable]
            case .access: [.denied, .readOnly, .offline]
            case .verifiedZero, .partial, .unavailable: []
            }
        }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let arabic: Bool
    private let scenario: Scenario
    @State private var state: FiveDataStateKind
    @State private var isRetrying = false
    @State private var showsAccessSheet = false
    @State private var feedback: FiveActionFeedback?

    public init(arabic: Bool = false, scenario: Scenario = .overview) {
        self.arabic = arabic
        self.scenario = scenario
        _state = State(initialValue: scenario.initialState)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space16) {
            Text(local("Pending approvals", "الموافقات المعلّقة"))
                .font(Font.five.screenTitle)
                .accessibilityAddTraits(.isHeader)
            if !scenario.exampleStates.isEmpty {
                Picker(local("Preview state", "حالة المعاينة"), selection: $state) {
                    ForEach(scenario.exampleStates, id: \.self) { example in
                        Text(exampleLabel(example))
                            .tag(example)
                    }
                }
                .pickerStyle(.menu)
                .disabled(isRetrying)
                .accessibilityIdentifier("preview-approval-state")
            }
            Text(local("Sample data", "بيانات تجريبية"))
                .font(Font.five.hint)
                .foregroundStyle(Color.five.inkSecondary)
            VStack(alignment: .leading, spacing: CGFloat.five.space16) {
                stateContent
            }
            .animation(reduceMotion ? nil : FiveMotion.reduceMotionCrossfade, value: displayedState)
        }
        .foregroundStyle(Color.five.ink)
        .fiveActionFeedback(feedback)
        .task(id: isRetrying) {
            guard isRetrying else {
                return
            }
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                return
            }
            guard !Task.isCancelled, isRetrying else {
                return
            }
            state = .verifiedZero
            isRetrying = false
            feedback = FiveActionFeedback(
                id: UUID(),
                kind: .information,
                announcement: local(
                    "Sample retry completed. No pending approvals.",
                    "اكتملت محاولة المعاينة. لا توجد موافقات معلّقة."
                )
            )
        }
        .sheet(isPresented: $showsAccessSheet) {
            FiveNativeActionSheet(
                title: local("Team & access", "الفريق والصلاحيات"),
                closeTitle: local("Close", "إغلاق")
            ) {
                VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                    Text(local("Approval permissions", "صلاحيات الموافقات"))
                        .font(Font.five.headline)
                    Text(local(
                        "You need approval access for this workspace. This preview does not change access.",
                        "تحتاج إلى صلاحية الموافقات في مساحة العمل هذه. لا تغيّر المعاينة أي صلاحيات."
                    ))
                    .font(Font.five.body)
                }
            }
            .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
            .environment(\.locale, galleryLocale)
        }
    }

    private var displayedState: FiveDataStateKind {
        isRetrying ? .loading : state
    }

    @ViewBuilder
    private var stateContent: some View {
        if displayedState == .loading {
            FiveDataStatePanel(
                state: .loading,
                title: local("Loading approvals", "جارٍ تحميل الموافقات"),
                detail: local("Checking the current pending count.", "نتحقق من العدد الحالي للموافقات المعلّقة.")
            )
        } else {
            selectedStateContent
        }
    }

    @ViewBuilder
    private var selectedStateContent: some View {
        switch state {
        case .loading:
            EmptyView()
        case .empty:
            FiveDataStatePanel(
                state: .empty,
                title: local("No approvals yet", "لا توجد موافقات بعد"),
                detail: local("Approvals assigned to you will appear here.", "ستظهر هنا الموافقات المعيّنة لك.")
            )
        case .verifiedZero, .success:
            FiveDataStatePanel(
                state: .verifiedZero,
                title: local("Pending approvals: 0", "الموافقات المعلّقة: 0"),
                detail: local("Latest check completed. No pending approvals.", "اكتمل التحقق. لا توجد موافقات معلّقة.")
            )
        case .partial:
            FiveDataStatePanel(
                state: .partial,
                title: local("Some approvals are unavailable", "بعض الموافقات غير متاحة"),
                detail: local(
                    "3 approvals loaded. The current total is unavailable.",
                    "تم تحميل 3 موافقات. تعذّر التحقق من الإجمالي الحالي."
                ),
                presentation: .inline
            )
            previewRows
        case .unavailable:
            FiveDataStatePanel(
                state: .unavailable,
                title: local("Couldn’t load approvals", "تعذر تحميل الموافقات"),
                detail: local("The current count is unavailable.", "العدد الحالي غير متاح."),
                actionTitle: local("Try again", "إعادة المحاولة"),
                onAction: { isRetrying = true }
            )
        case .offline:
            FiveDataStatePanel(
                state: .offline,
                title: local("You’re offline", "أنت غير متصل"),
                detail: local(
                    "Showing approvals saved at 09:41. Decisions are unavailable offline.",
                    "نعرض الموافقات المحفوظة الساعة 09:41. لا يمكن اتخاذ القرارات دون اتصال."
                ),
                presentation: .inline
            )
            previewRows
        case .denied:
            FiveDataStatePanel(
                state: .denied,
                title: local("You don’t have access to approvals", "ليس لديك صلاحية الوصول إلى الموافقات"),
                detail: local(
                    "Review the access options for this workspace.",
                    "راجع خيارات الصلاحيات في مساحة العمل هذه."
                ),
                actionTitle: local("View access options", "عرض خيارات الصلاحيات"),
                onAction: { showsAccessSheet = true }
            )
        case .readOnly:
            FiveDataStatePanel(
                state: .readOnly,
                title: local("View only", "عرض فقط"),
                detail: local(
                    "You can read the approvals, but cannot make decisions.",
                    "يمكنك قراءة الموافقات، لكن لا يمكنك اتخاذ القرارات."
                ),
                presentation: .inline
            )
            previewRows
        }
    }

    private var previewRows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(1 ... 3, id: \.self) { index in
                let number = FiveLocale.formatInteger(index, locale: galleryLocale)
                VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                    Text(verbatim: "\(local("Approval request", "طلب موافقة")) \(number)")
                        .font(Font.five.rowTitle)
                    Text(local("Pending", "معلّق"))
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(CGFloat.five.space12)
                if index < 3 {
                    Divider()
                }
            }
        }
        .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.groupedCard))
        .accessibilityIdentifier("preview-permitted-approvals")
    }

    private func exampleLabel(_ kind: FiveDataStateKind) -> String {
        switch kind {
        case .loading: local("Loading", "جارٍ التحميل")
        case .empty: local("Empty", "لا توجد نتائج")
        case .verifiedZero: local("Verified zero", "صفر مؤكد")
        case .partial: local("Partial", "جزئي")
        case .unavailable: local("Unavailable", "غير متاح")
        case .offline: local("Offline", "دون اتصال")
        case .denied: local("No access", "لا توجد صلاحية")
        case .readOnly: local("View only", "عرض فقط")
        case .success: local("Success", "تم بنجاح")
        }
    }

    private var galleryLocale: Locale {
        Locale(identifier: arabic ? "ar_SA" : "en_US")
    }

    private func local(_ english: String, _ arabicText: String) -> String {
        arabic ? arabicText : english
    }
}
#endif
