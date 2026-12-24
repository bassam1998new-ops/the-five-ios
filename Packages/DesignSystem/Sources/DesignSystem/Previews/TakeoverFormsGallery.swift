#if DEBUG
import SwiftUI

/// Interactive review-only leave form. All choices and dates are synthetic.
public struct TakeoverFormsGallery: View {
    @State private var leaveType: Set<String> = ["sample-annual"]
    @State private var range = FiveFormDateRange(
        start: Date(timeIntervalSince1970: 1_801_353_600),
        end: Date(timeIntervalSince1970: 1_801_526_400)
    )
    @State private var note = ""
    @State private var filters: Set<String> = ["sample-pending"]
    @State private var attemptedReview = false
    @State private var showsReview = false
    private let appearance: ColorScheme
    private let arabic: Bool

    public init(appearance: ColorScheme = .light, arabic: Bool = false) {
        self.appearance = appearance
        self.arabic = arabic
    }

    public var body: some View {
        ScreenContainer {
            ScrollView {
                VStack(alignment: .leading, spacing: CGFloat.five.space24) {
                    heading
                    requestFields
                    reviewSection
                    filterExample
                }
                .frame(maxWidth: CGFloat.five.iPadContentMaxWidth, alignment: .leading)
                .padding(.horizontal, CGFloat.five.screenMargin)
                .padding(.vertical, CGFloat.five.space24)
                .frame(maxWidth: .infinity)
            }
        }
        .environment(\.locale, locale)
        .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
        .preferredColorScheme(appearance)
        .onChange(of: leaveType) { _, _ in showsReview = false }
        .onChange(of: range) { _, _ in showsReview = false }
        .onChange(of: note) { _, _ in showsReview = false }
    }

    private var locale: Locale {
        Locale(identifier: arabic ? "ar_EG" : "en_US")
    }

    private var copy: TakeoverFormsCopy {
        TakeoverFormsCopy(arabic: arabic)
    }

    private var selectedType: FiveFormOption? {
        guard leaveType.count == 1 else { return nil }
        return copy.leaveOptions.first { leaveType.contains($0.id) && $0.isEnabled }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            Text(copy.title)
                .font(Font.five.screenTitle)
                .foregroundStyle(Color.five.ink)
                .accessibilityAddTraits(.isHeader)
            FiveFormFeedback(copy.previewNotice)
        }
    }

    private var requestFields: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space20) {
            FiveFormOptionsPicker(
                title: copy.leaveType,
                placeholder: copy.chooseType,
                options: copy.leaveOptions,
                selection: $leaveType,
                error: attemptedReview && selectedType == nil ? copy.typeError : nil
            )
            .accessibilityIdentifier("takeover.forms.leave.type")
            FiveFormDateRangeSelector(
                range: $range,
                startLabel: copy.start,
                endLabel: copy.end,
                error: !range.isChronological ? copy.dateError : nil
            )
            FiveFormNoteField(label: copy.note, text: $note, hint: copy.optionalHint)
                .accessibilityIdentifier("takeover.forms.leave.note")
            FiveButton(copy.review) {
                attemptedReview = true
                showsReview = selectedType != nil && range.isChronological
            }
            .accessibilityIdentifier("takeover.forms.leave.review")
        }
    }

    @ViewBuilder
    private var reviewSection: some View {
        if showsReview, let selectedType, range.isChronological {
            VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                Text(copy.reviewHeading)
                    .font(Font.five.sectionTitle)
                    .accessibilityAddTraits(.isHeader)
                reviewRow(copy.leaveType, value: selectedType.title)
                reviewRow(copy.start, value: FiveFormDateRange.display(range.start, locale: locale))
                reviewRow(copy.end, value: FiveFormDateRange.display(range.end, locale: locale))
                reviewRow(copy.note, value: note.isEmpty ? copy.noNote : note)
                FiveFormFeedback(copy.reviewNotice, kind: .review)
            }
            .padding(CGFloat.five.cardPadding)
            .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.card))
            .accessibilityIdentifier("takeover.forms.leave.review-summary")
        } else if attemptedReview, selectedType == nil || !range.isChronological {
            FiveFormFeedback(copy.reviewError, kind: .validation)
        }
    }

    private func reviewRow(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(label)
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
            Text(value)
                .font(Font.five.body)
                .foregroundStyle(Color.five.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private var filterExample: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space12) {
            Text(copy.filterHeading)
                .font(Font.five.sectionTitle)
                .foregroundStyle(Color.five.ink)
                .accessibilityAddTraits(.isHeader)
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
        .padding(CGFloat.five.cardPadding)
        .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.card))
    }
}

private struct TakeoverFormsCopy {
    let arabic: Bool

    var title: String {
        arabic ? "طلب إجازة" : "Request leave"
    }

    var previewNotice: String {
        arabic ? "معاينة ببيانات تجريبية فقط. لن يُرسل أي طلب." : "Sample data only. No request will be sent."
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
        arabic ? "ملاحظات (اختياري)" : "Note (optional)"
    }

    var optionalHint: String {
        arabic ? "أضف ملاحظة قصيرة عند الحاجة." : "Add a short note if needed."
    }

    var review: String {
        arabic ? "مراجعة الطلب" : "Review request"
    }

    var reviewHeading: String {
        arabic ? "تفاصيل الطلب التجريبي" : "Sample request details"
    }

    var noNote: String {
        arabic ? "لا توجد ملاحظات" : "No note"
    }

    var reviewNotice: String {
        arabic
            ? "هذه معاينة فقط. لم يُحتسب الرصيد أو أيام العمل ولم يُرسل أي طلب."
            : "Preview only. No balance or workday calculation was made, and no request was sent."
    }

    var reviewError: String {
        arabic ? "تحقق من الحقول أعلاه قبل المراجعة." : "Check the fields above before reviewing."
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
