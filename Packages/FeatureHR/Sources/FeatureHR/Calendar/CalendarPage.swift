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
            RecordRows(load: model.range, language: copy.language, retry: model.load) { range in
                if range.isTruncated {
                    Text(copy.shared("truncated", copy.number(range.events.count)))
                        .foregroundStyle(Color.five.inkSecondary)
                        .accessibilityIdentifier("calendar-truncated")
                }
                if range.events.isEmpty {
                    Text(copy(model.status == nil ? "empty" : "empty.filtered"))
                        .foregroundStyle(Color.five.inkSecondary)
                        .accessibilityIdentifier("calendar-empty")
                }
                ForEach(model.days) { day in
                    Section(day.day.map(copy.day) ?? copy("untimed")) {
                        ForEach(day.events) { row($0) }
                    }
                }
            }
        }
        .task(id: model.question) { await model.load() }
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
                model.period = model.period.moved(by: step)
            }
            Button(copy("today")) { model.showToday() }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("calendar-today")
            if model.range.value?.canManage == true {
                Button {
                    form = model.form(nil)
                } label: {
                    Label(copy("add"), systemImage: "plus")
                        .frame(minHeight: CGFloat.five.minTapTarget)
                }
                .accessibilityIdentifier("calendar-add")
            }
        } footer: {
            Text(copy("cairo"))
        }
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
