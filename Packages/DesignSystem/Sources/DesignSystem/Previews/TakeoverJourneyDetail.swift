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
                TakeoverRichRow(
                    title: record.type,
                    status: .init(kind: record.status, label: record.statusLabel(arabic: arabic))
                )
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
                        value: copy.days(12)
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
