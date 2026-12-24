#if DEBUG
import SwiftUI

struct TakeoverJourneyDetail: View {
    let arabic: Bool
    let record: TakeoverJourneyRecord

    private var copy: TakeoverJourneyCopy {
        .init(arabic: arabic)
    }

    var body: some View {
        List {
            Section {
                TakeoverJourneyRequestSummary(arabic: arabic, record: record)
            } footer: {
                if record.isLocalSample {
                    Text(copy.text("Saved locally. Nothing was sent.", "تم الحفظ محليًا. لم يُرسل شيء."))
                }
            }
            Section {
                TakeoverRichRow(
                    title: copy.text("Start date", "تاريخ البدء"),
                    value: copy.date(record.start)
                )
                TakeoverRichRow(
                    title: copy.text("End date", "تاريخ الانتهاء"),
                    value: copy.date(record.end)
                )
                TakeoverRichRow(title: copy.text("Duration", "المدة"), value: copy.days(record.days))
                if !record.isLocalSample, record.type == copy.text("Annual leave", "إجازة سنوية") {
                    TakeoverRichRow(
                        title: copy.text("Current sample annual balance", "الرصيد السنوي التجريبي الحالي"),
                        value: copy.days(TakeoverJourneyBalance.sample.remaining)
                    )
                }
            } header: {
                Text(copy.text("Request details", "تفاصيل الطلب"))
                    .font(Font.five.headline)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("journey-detail")
                    .textCase(nil)
            }
            Section {
                Text(record.note.isEmpty ? copy.text("No note", "لا توجد ملاحظة") : record.note)
                    .font(Font.five.body)
                    .foregroundStyle(record.note.isEmpty ? Color.five.inkSecondary : Color.five.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, CGFloat.five.space4)
            } header: {
                TakeoverListSectionHeader(title: copy.text("Note", "ملاحظة"))
            }
        }
        .takeoverJourneyList()
        .navigationTitle(Text(copy.text("Leave request", "طلب إجازة")))
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

/// One purposeful detail header, not a repeated list-row card.
private struct TakeoverJourneyRequestSummary: View {
    let arabic: Bool
    let record: TakeoverJourneyRecord

    @Environment(\.dynamicTypeSize) private var dynamicType

    var body: some View {
        Group {
            if dynamicType.isAccessibilitySize || dynamicType == .xxLarge || dynamicType == .xxxLarge {
                VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                    symbol
                    content
                }
            } else {
                HStack(alignment: .center, spacing: CGFloat.five.space12) {
                    symbol
                    content
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, CGFloat.five.space12)
    }

    private var symbol: some View {
        Image(systemName: record.isLocalSample ? "doc.text" : "calendar")
            .font(Font.five.title2)
            .foregroundStyle(Color.five.moduleAccentLeave)
            .frame(width: 44, height: 44)
            .background(Color.five.grouped, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityHidden(true)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            Text(record.type)
                .font(Font.five.title2)
                .foregroundStyle(Color.five.ink)
                .accessibilityAddTraits(.isHeader)
            HStack(alignment: .center, spacing: 6) {
                Circle()
                    .fill(record.status.foreground)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(record.statusLabel(arabic: arabic))
                    .font(Font.five.secondary.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(record.status.foreground)
            .padding(.horizontal, CGFloat.five.space12)
            .padding(.vertical, CGFloat.five.space8)
            .background(record.status.background, in: Capsule())
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct TakeoverJourneyReceipt: View {
    let arabic: Bool
    let record: TakeoverJourneyRecord
    let onDone: () -> Void
    let onView: () -> Void

    private var copy: TakeoverJourneyCopy {
        .init(arabic: arabic)
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(Color.five.success)
                        .accessibilityHidden(true)
                    Text(copy.text("Sample saved", "تم حفظ الطلب التجريبي"))
                        .font(Font.five.title2)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("journey-receipt")
                    Text(copy.text(
                        "Saved on this preview only. Nothing was sent.",
                        "تم الحفظ في هذه المعاينة فقط. لم يُرسل شيء."
                    ))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                }
                .padding(.vertical, CGFloat.five.space12)
                TakeoverRichRow(
                    title: record.type,
                    subtitle: copy.dateRange(record),
                    status: .init(kind: .draft, label: copy.text("Not sent", "لم يُرسل"))
                )
            } footer: {
                Text(copy.text("Workdays and balance were not calculated.", "لم تُحتسب أيام العمل أو الرصيد."))
            }
            Section {
                Button(action: onView) {
                    Label(copy.text("View sample request", "عرض الطلب التجريبي"), systemImage: "doc.text")
                }
                .accessibilityIdentifier("journey-receipt-view")
            }
        }
        .takeoverJourneyList()
        .navigationTitle(Text(copy.text("Receipt", "إيصال")))
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(copy.text("Done", "تم"), action: onDone)
                        .accessibilityIdentifier("journey-receipt-done")
                }
            }
    }
}
#endif
