#if DEBUG
import SwiftUI

/// Synthetic data only. Actions alter this fixture, not application data.
public struct TakeoverStatesGallery: View {
    public enum Scenario: String {
        case overview
        case truthfulTotals
        case access
    }

    private let arabic: Bool
    private let scenario: Scenario
    @State private var retrying = false
    @State private var didReconnect = false
    @State private var showsAccessSheet = false

    public init(arabic: Bool = false, scenario: Scenario = .overview) {
        self.arabic = arabic
        self.scenario = scenario
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space16) {
            Text(local("Data and access states", "حالات البيانات والصلاحيات"))
                .font(Font.five.sectionTitle)
                .accessibilityAddTraits(.isHeader)
            switch scenario {
            case .overview:
                loadingPanel
                emptyPanel
                zeroPanel
                partialPanel
                recoveryPanel
                offlinePanel
                deniedPanel
                readOnlyPanel
            case .truthfulTotals:
                zeroPanel
                partialPanel
                recoveryPanel
            case .access:
                deniedPanel
                readOnlyPanel
                offlinePanel
            }
        }
        .foregroundStyle(Color.five.ink)
        .sheet(isPresented: $showsAccessSheet) {
            FiveNativeActionSheet(
                title: local("Team & access", "الفريق والصلاحيات"),
                closeTitle: local("Close", "إغلاق")
            ) {
                Text(local(
                    "Preview only. No permissions are changed or requested.",
                    "معاينة فقط. لا يتم تغيير الصلاحيات أو طلبها."
                ))
                .font(Font.five.body)
            }
            .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
            .environment(\.locale, Locale(identifier: arabic ? "ar_SA" : "en_US"))
        }
    }

    private var loadingPanel: some View {
        FiveDataStatePanel(
            state: .loading,
            title: local("Loading requests", "جارٍ تحميل الطلبات"),
            detail: local("Checking the latest records.", "نتحقق من أحدث السجلات.")
        )
    }

    private var emptyPanel: some View {
        FiveDataStatePanel(
            state: .empty,
            title: local("No requests yet", "لا توجد طلبات بعد"),
            detail: local("New requests will appear here.", "ستظهر الطلبات الجديدة هنا.")
        )
    }

    private var zeroPanel: some View {
        FiveDataStatePanel(
            state: .verifiedZero,
            title: local("0 pending approvals", "0 موافقات معلّقة"),
            detail: local("All requests are up to date.", "جميع الطلبات محدَّثة.")
        )
    }

    private var partialPanel: some View {
        FiveDataStatePanel(
            state: .partial,
            title: local("Some records are unavailable", "بعض السجلات غير متاحة"),
            detail: local(
                "3 of 5 records loaded. The total is not confirmed.",
                "تم تحميل 3 من 5 سجلات. الإجمالي غير مؤكد."
            )
        )
    }

    private var offlinePanel: some View {
        FiveDataStatePanel(
            state: .offline,
            title: local("You’re offline", "أنت غير متصل"),
            detail: local(
                "Showing your last saved records, updated at 09:41. Editing is unavailable offline.",
                "نعرض آخر السجلات المحفوظة، محدَّثة الساعة 09:41. التعديل غير متاح دون اتصال."
            )
        )
    }

    private var deniedPanel: some View {
        FiveDataStatePanel(
            state: .denied,
            title: local("You don’t have access", "ليس لديك صلاحية الوصول"),
            detail: local(
                "These records are restricted. Review access options for this workspace.",
                "هذه السجلات مقيّدة. راجع خيارات الصلاحيات في مساحة العمل هذه."
            ),
            actionTitle: local("View access options", "عرض خيارات الصلاحيات"),
            onAction: { showsAccessSheet = true }
        )
    }

    private var readOnlyPanel: some View {
        FiveDataStatePanel(
            state: .readOnly,
            title: local("View only", "عرض فقط"),
            detail: local(
                "You can read these records. Editing requires a separate permission.",
                "يمكنك قراءة هذه السجلات. يتطلب التعديل صلاحية منفصلة."
            )
        )
    }

    @ViewBuilder
    private var recoveryPanel: some View {
        if retrying {
            FiveDataStatePanel(
                state: .loading,
                title: local("Retrying", "جارٍ إعادة المحاولة"),
                detail: local("Waiting for the saved preview response.", "في انتظار استجابة المعاينة المحفوظة.")
            )
            FiveButton(local("Complete preview retry", "إكمال محاولة المعاينة"), role: .secondary) {
                retrying = false
                didReconnect = true
            }
        } else if didReconnect {
            FiveDataStatePanel(
                state: .verifiedZero,
                title: local("0 missing records", "0 سجلات مفقودة"),
                detail: local("The simulated retry succeeded.", "نجحت إعادة المحاولة التجريبية.")
            )
            FiveButton(local("Reset preview", "إعادة ضبط المعاينة"), role: .ghost) {
                didReconnect = false
            }
        } else {
            FiveDataStatePanel(
                state: .unavailable,
                title: local("Couldn’t load requests", "تعذر تحميل الطلبات"),
                detail: local(
                    "The request failed. Your balance is unknown, not zero.",
                    "فشل الطلب. رصيدك غير معروف وليس صفرًا."
                ),
                actionTitle: local("Try again", "إعادة المحاولة"),
                onAction: { retrying = true }
            )
        }
    }

    private func local(_ english: String, _ arabicText: String) -> String {
        arabic ? arabicText : english
    }
}
#endif
