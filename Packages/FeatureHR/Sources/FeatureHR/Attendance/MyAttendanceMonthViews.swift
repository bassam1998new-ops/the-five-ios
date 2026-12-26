import CoreNetwork
import DesignSystem
import SwiftUI

struct MonthSections: View {
    let model: MyAttendanceModel
    let copy: AttendanceCopy
    let open: (String) -> Void

    var body: some View {
        Section(copy("month.title")) {
            PeriodStepper(
                title: copy.month(model.shownMonth), previous: copy("month.previous"), next: copy("month.next"),
                canNext: model.canGoForward, identifier: "attendance-month"
            ) { delta in
                Task { await model.moveMonth(delta) }
            }
            RecordRows(load: model.month, language: copy.language, retry: reload) { value in
                LabeledContent(copy("summary.present"), value: copy.number(value.present))
                LabeledContent(copy("summary.late"), value: copy.number(value.late))
                LabeledContent(copy("summary.absent"), value: copy.number(value.absent))
                LabeledContent(copy("summary.leave"), value: copy.number(value.leave))
                LabeledContent(copy("summary.worked"), value: copy.duration(minutes: value.totalMinutes))
            }
        }
        if let value = model.month.value {
            Section(copy("month.days")) {
                if value.days.isEmpty {
                    Text(copy("month.empty"))
                        .foregroundStyle(Color.five.inkSecondary)
                }
                ForEach(value.days) { day in
                    Button {
                        open(day.day)
                    } label: {
                        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                            Text(copy.day(day.day))
                                .font(Font.five.headline)
                                .foregroundStyle(Color.five.ink)
                            Text(copy.state(day.state))
                                .font(Font.five.secondary)
                                .foregroundStyle(Color.five.inkSecondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
                    }
                    .accessibilityIdentifier("attendance-day-row")
                }
            }
        }
    }

    private func reload() async {
        await model.loadMonth()
    }
}

struct MyAttendanceDayView: View {
    let model: MyAttendanceModel
    let day: String
    let copy: AttendanceCopy

    var body: some View {
        List {
            RecordRows(load: model.dayDetail, language: copy.language, retry: reload) { detail in
                if detail.day.day == day {
                    summary(detail)
                    events(detail.events)
                }
            }
        }
        .navigationTitle(copy.day(day))
        .task { await reload() }
        .refreshable { await reload() }
    }

    private func reload() async {
        await model.loadDay(day)
    }

    private func summary(_ detail: AttendanceDayDetail) -> some View {
        Section {
            LabeledContent(copy("day.status"), value: copy.state(detail.day.state))
            LabeledContent(copy("day.checkIn"), value: copy.time(detail.day.checkInAt))
            LabeledContent(copy("day.checkOut"), value: copy.time(detail.day.checkOutAt))
            LabeledContent(copy("summary.worked"), value: copy.duration(minutes: detail.day.workedMinutes))
            if detail.correctionPending {
                Label(copy("day.correctionPending"), systemImage: "clock")
                    .accessibilityIdentifier("attendance-day-correction-pending")
            }
        }
    }

    @ViewBuilder
    private func events(_ events: [AttendanceEvent]) -> some View {
        if !events.isEmpty {
            Section(copy("day.events")) {
                ForEach(events) { event in
                    VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                        Text("\(copy.kind(event.kind)) · \(copy.time(event.recordedAt))")
                            .font(Font.five.headline)
                        if let place = event.placeName {
                            Text(place)
                                .font(Font.five.secondary)
                                .foregroundStyle(Color.five.inkSecondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
