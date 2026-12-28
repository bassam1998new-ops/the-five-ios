import CoreNetwork
import DesignSystem
import SwiftUI

struct CalendarPage: View {
    @State private var model: CalendarModel
    @State private var form: CalendarFormModel?
    @State private var selected: CalendarRoute?

    init(context: HRFeatureContext) {
        _model = State(initialValue: CalendarModel(context: context))
    }

    private var copy: WorkCopy {
        WorkCopy(language: model.context.language, table: "Calendar")
    }

    var body: some View {
        List {
            header
            OnceWriteNotice(write: model.write, language: copy.language)
            if model.isCurrentQuestion {
                RecordRows(load: model.range, language: copy.language, retry: model.load) { range in
                    agenda(range)
                }
            } else {
                ProgressView(FiveLocalization.text("common.loading", language: copy.language))
                    .frame(maxWidth: .infinity, minHeight: 160)
                    .accessibilityIdentifier("live-loading")
            }
        }
        .task(id: model.question) { await model.load() }
        .task(id: model.dayQuestion) { await model.loadSelectedDay() }
        .refreshable { await model.load() }
        .navigationDestination(item: $selected) { route in
            CalendarEventView(model: model, id: route.id, copy: copy)
        }
        .sheet(item: $form) { form in
            CalendarFormSheet(model: form, copy: copy) { self.form = nil }
        }
    }

    private var header: some View {
        Section {
            Picker(copy("span"), selection: $model.period.span) {
                ForEach(CalendarSpan.allCases, id: \.self) { Text(copy("span.\($0.rawValue)")).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("calendar-span")
            Picker(copy("status"), selection: $model.status) {
                Text(copy("filter.all")).tag(CalendarEventStatus?.none)
                ForEach(CalendarEventStatus.known, id: \.self) {
                    Text(CalendarText.status($0, copy)).tag(CalendarEventStatus?.some($0))
                }
            }
            .accessibilityIdentifier("calendar-status")
            PeriodStepper(
                title: model.period.title(copy.language), previous: copy("previous"), next: copy("next"),
                canNext: true, identifier: "calendar-period"
            ) { step in
                model.move(by: step)
            }
            HStack(spacing: CGFloat.five.space8) {
                Button(copy("today")) { model.showToday() }
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("calendar-today")
                Spacer(minLength: 0)
                if model.canManage {
                    Button {
                        form = model.form(nil)
                    } label: {
                        Label(copy("add"), systemImage: "plus")
                            .frame(minHeight: CGFloat.five.minTapTarget)
                    }
                    .disabled(model.write.isLocked)
                    .accessibilityIdentifier("calendar-add")
                }
            }
            .buttonStyle(.borderless)
        } footer: {
            Text(copy("cairo"))
        }
    }

    @ViewBuilder
    private func agenda(_ range: CalendarRange) -> some View {
        let incomplete = range.isTruncated || model.range.problem != nil || model.range.isLoading
        if let problem = model.range.problem, LiveCopy.canRetry(problem) {
            Button(LiveCopy.retry(copy.language)) {
                Task { await model.load() }
            }
            .frame(minHeight: CGFloat.five.minTapTarget)
            .accessibilityIdentifier("live-retry")
        }
        if range.isTruncated {
            Text(copy.shared("truncated", copy.number(range.events.count)))
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityIdentifier("calendar-truncated")
        }
        if model.period.span == .month {
            monthSection(incomplete: incomplete)
        }
        if model.dayQuestion != nil {
            focusedDayAgenda
        } else {
            agendaRows(incomplete: incomplete)
        }
    }

    /// The cap is a property of the month response, not this independently checked day.
    @ViewBuilder
    private var focusedDayAgenda: some View {
        Section {
            Text(copy("month.day.checkedSeparately"))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityIdentifier("calendar-day-focused")
        }
        if model.isCurrentDayQuestion {
            RecordRows(
                load: model.dayRange,
                language: copy.language,
                retry: retryFocusedDay
            ) { day in
                if day.isTruncated {
                    Text(copy("month.day.stillIncomplete"))
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                        .accessibilityIdentifier("calendar-day-truncated")
                }
                agendaRows(incomplete: day.isTruncated || model.dayRange.problem != nil || model.dayRange.isLoading)
            }
        } else {
            ProgressView(FiveLocalization.text("common.loading", language: copy.language))
                .frame(maxWidth: .infinity, minHeight: 160)
                .accessibilityIdentifier("calendar-day-loading")
        }
    }

    private func retryFocusedDay() async {
        await model.loadSelectedDay(force: true)
    }

    @ViewBuilder
    private func agendaRows(incomplete: Bool) -> some View {
        if model.visibleDays.isEmpty {
            emptyAgenda(incomplete: incomplete)
        }
        ForEach(model.visibleDays) { day in
            Section(day.day.map(copy.day) ?? copy("untimed")) {
                ForEach(day.events) { row($0) }
            }
        }
    }

    private func monthSection(incomplete: Bool) -> some View {
        Section {
            CalendarMonthView(
                period: model.period, counts: model.dayCounts, today: model.today,
                selected: model.selectedDay, incomplete: incomplete, copy: copy, select: model.selectDay
            )
            .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4))
            if model.selectedDay != nil {
                Button(copy("month.allDays")) { model.showAllDays() }
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("calendar-all-days")
            }
        } footer: {
            Text(copy(incomplete ? "month.grid.incomplete" : "month.hint"))
        }
    }

    @ViewBuilder
    private func emptyAgenda(incomplete: Bool) -> some View {
        if let day = model.selectedDay {
            Section(copy.day(day)) {
                FiveEmptyRow(
                    systemName: "calendar",
                    text: copy(incomplete ? "month.emptyDay.incomplete" : "month.emptyDay")
                )
                .accessibilityIdentifier("calendar-day-empty")
            }
        } else {
            FiveEmptyRow(
                systemName: "calendar",
                text: copy(incomplete ? "month.emptyPeriod.incomplete" : emptyKey)
            )
            .accessibilityIdentifier("calendar-empty")
        }
    }

    private var emptyKey: String {
        model.status == nil ? "empty" : "empty.filtered"
    }

    private func row(_ event: CalendarEvent) -> some View {
        Button {
            model.write.clear()
            selected = CalendarRoute(id: event.id)
        } label: {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(event.title)
                    .font(Font.five.headline)
                    .foregroundStyle(Color.five.ink)
                if let times = CalendarText.times(event, copy) {
                    Text(times)
                }
                Text(CalendarText.kind(event.kind, copy))
                if event.status != .booked {
                    Text(CalendarText.status(event.status, copy))
                }
            }
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.inkSecondary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
        .accessibilityIdentifier("calendar-row")
    }
}

struct CalendarRoute: Hashable, Identifiable {
    let id: UUID
}

enum CalendarText {
    static func times(_ event: CalendarEvent, _ copy: WorkCopy) -> String? {
        guard let start = event.start else { return nil }
        guard let end = event.end else { return copy.time(of: start) }
        return "\(copy.time(of: start)) – \(copy.time(of: end))"
    }

    static func kind(_ kind: CalendarEventKind, _ copy: WorkCopy) -> String {
        if case .unknown = kind {
            return copy("kind.other")
        }
        return copy("kind.\(kind.wireValue)")
    }

    static func status(_ status: CalendarEventStatus, _ copy: WorkCopy) -> String {
        if case .unknown = status {
            return copy("status.other")
        }
        return copy("status.\(status.wireValue)")
    }
}
