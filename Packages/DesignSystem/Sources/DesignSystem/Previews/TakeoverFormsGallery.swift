#if DEBUG
import SwiftUI

/// Standalone component gallery retained for old preview entry points. No receipt is created here.
public struct TakeoverFormsGallery: View {
    private enum Route: Hashable {
        case request
        case review
        case filters
    }

    @State private var path: [Route] = [.request]
    @State private var leaveType: String? = "sample-annual"
    @State private var range = FiveFormDateRange(
        start: Date(timeIntervalSince1970: 1_801_353_600),
        end: Date(timeIntervalSince1970: 1_801_526_400)
    )
    @State private var note = ""
    @State private var filters: Set<String> = ["sample-pending"]
    private let appearance: ColorScheme
    private let arabic: Bool

    public init(appearance: ColorScheme = .light, arabic: Bool = false) {
        self.appearance = appearance
        self.arabic = arabic
    }

    public var body: some View {
        NavigationStack(path: $path) {
            overview
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .request:
                        TakeoverLeaveRequestScreen(
                            appearance: appearance,
                            arabic: arabic,
                            typeID: $leaveType,
                            range: $range,
                            note: $note,
                            showsCancel: true,
                            onReview: { path.append(.review) },
                            onCancel: { path.removeAll() }
                        )
                    case .review:
                        if let leaveType {
                            TakeoverLeaveReviewScreen(
                                appearance: appearance,
                                arabic: arabic,
                                typeID: leaveType,
                                range: range,
                                note: note,
                                allowsSubmit: false,
                                onSubmit: {},
                                onEdit: { path.removeLast() }
                            )
                        }
                    case .filters:
                        filterExample
                    }
                }
        }
        .environment(\.locale, copy.locale)
        .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
        .preferredColorScheme(appearance)
        .tint(Color.five.ink)
    }

    private var copy: TakeoverFormsCopy {
        TakeoverFormsCopy(arabic: arabic)
    }

    private var overview: some View {
        List {
            NavigationLink(copy.title, value: Route.request)
            NavigationLink(copy.filterHeading, value: Route.filters)
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #else
        .listStyle(.inset)
        #endif
        .scrollContentBackground(.hidden)
        .background(Color.five.canvas)
        .navigationTitle(Text(copy.galleryTitle))
    }

    private var filterExample: some View {
        ScreenContainer {
            ScrollView {
                VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                    Text(copy.filterHint)
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                    FiveFormOptionsPicker(
                        title: copy.status,
                        placeholder: copy.allStatuses,
                        options: copy.filterOptions,
                        selection: $filters,
                        mode: .multiple
                    )
                    .accessibilityIdentifier("takeover.forms.filter")
                }
                .padding(CGFloat.five.screenMargin)
            }
        }
        .navigationTitle(Text(copy.filterHeading))
    }
}

struct TakeoverFormsCopy {
    let arabic: Bool

    var locale: Locale {
        Locale(identifier: arabic ? "ar_EG" : "en_US")
    }

    var title: String {
        arabic ? "طلب إجازة" : "Request leave"
    }

    var previewNotice: String {
        arabic ? "معاينة فقط. لن يُرسل أي طلب." : "Preview only. No request will be sent."
    }

    var leaveType: String {
        arabic ? "نوع الإجازة" : "Leave type"
    }

    var chooseType: String {
        arabic ? "اختر نوع الإجازة" : "Choose leave type"
    }

    var typeError: String {
        arabic ? "اختر نوع إجازة متاحًا." : "Choose an available leave type."
    }

    var dates: String {
        arabic ? "التواريخ" : "Dates"
    }

    var start: String {
        arabic ? "تاريخ البداية" : "Start date"
    }

    var end: String {
        arabic ? "تاريخ النهاية" : "End date"
    }

    var dateError: String {
        arabic ? "يجب ألا يسبق تاريخ النهاية تاريخ البداية." : "End date must not be before start date."
    }

    var note: String {
        arabic ? "ملاحظة (اختيارية)" : "Note (optional)"
    }

    var optionalHint: String {
        arabic ? "أضف ملاحظة…" : "Add a note…"
    }

    var review: String {
        arabic ? "مراجعة الطلب" : "Review request"
    }

    var reviewHint: String {
        arabic ? "راجع التفاصيل قبل الحفظ التجريبي." : "Review the details before saving a sample."
    }

    var formHeading: String {
        arabic ? "تفاصيل الإجازة" : "Leave details"
    }

    var requestStep: String {
        arabic ? "الخطوة 1 من 2" : "Step 1 of 2"
    }

    var reviewStep: String {
        arabic ? "الخطوة 2 من 2" : "Step 2 of 2"
    }

    var chooseTypeToContinue: String {
        arabic ? "اختر نوع الإجازة للمتابعة." : "Choose a leave type to continue."
    }

    var correctDatesToContinue: String {
        arabic ? "صحّح التواريخ للمتابعة." : "Correct the dates to continue."
    }

    var reviewHeading: String {
        arabic ? "تفاصيل الطلب" : "Request details"
    }

    var noNote: String {
        arabic ? "لا توجد ملاحظة" : "No note"
    }

    var reviewNotice: String {
        arabic
            ? "لن يُحتسب الرصيد أو أيام العمل في هذه المعاينة."
            : "Balances and workdays are not calculated in this preview."
    }

    var reviewError: String {
        arabic ? "عدّل الطلب قبل الحفظ." : "Edit the request before saving."
    }

    var saveSample: String {
        arabic ? "حفظ الطلب التجريبي" : "Save sample"
    }

    var cancel: String {
        arabic ? "إلغاء" : "Cancel"
    }

    var edit: String {
        arabic ? "تعديل" : "Edit"
    }

    var standaloneNotice: String {
        arabic
            ? "الحفظ التجريبي متاح في المسار المتكامل فقط."
            : "Sample saving is only available in the connected review flow."
    }

    var galleryTitle: String {
        arabic ? "الحقول والاختيار" : "Forms and selection"
    }

    var filterHeading: String {
        arabic ? "مثال على التصفية" : "Filter example"
    }

    var filterHint: String {
        arabic ? "اختيارات تجريبية مستقلة عن الطلب." : "Sample selections, separate from the request."
    }

    var status: String {
        arabic ? "الحالة" : "Status"
    }

    var allStatuses: String {
        arabic ? "كل الحالات" : "All statuses"
    }

    var leaveOptions: [FiveFormOption] {
        [
            FiveFormOption(id: "sample-annual", title: arabic ? "إجازة سنوية" : "Annual leave"),
            FiveFormOption(id: "sample-sick", title: arabic ? "إجازة مرضية" : "Sick leave"),
            FiveFormOption(id: "sample-unpaid", title: arabic ? "إجازة بدون راتب" : "Unpaid leave"),
            FiveFormOption(
                id: "sample-other",
                title: arabic ? "إجازة أخرى" : "Other leave",
                subtitle: arabic ? "خيار غير متاح في المثال" : "Disabled example option",
                isEnabled: false
            ),
        ]
    }

    var filterOptions: [FiveFormOption] {
        [
            FiveFormOption(id: "sample-pending", title: arabic ? "قيد الانتظار" : "Pending"),
            FiveFormOption(id: "sample-approved", title: arabic ? "مقبول" : "Approved"),
            FiveFormOption(id: "sample-declined", title: arabic ? "مرفوض" : "Declined"),
        ]
    }
}
#endif
