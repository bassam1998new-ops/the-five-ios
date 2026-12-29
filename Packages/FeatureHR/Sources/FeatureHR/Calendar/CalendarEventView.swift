import CoreNetwork
import DesignSystem
import SwiftUI

struct CalendarEventView: View {
    let model: CalendarModel
    let id: UUID
    let copy: WorkCopy

    @State private var form: CalendarFormModel?
    @State private var confirmsDelete = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            OnceWriteNotice(write: model.write, language: copy.language)
            if let event = model.event(id) {
                if let problem = model.range.problem {
                    Label(LiveCopy.stale(problem, language: copy.language), systemImage: "exclamationmark.circle")
                        .foregroundStyle(Color.five.inkSecondary)
                        .accessibilityIdentifier("live-stale")
                }
                details(event)
                if model.canChange(event) {
                    actions(event)
                } else if event.applicationID != nil {
                    Text(copy("interview"))
                        .foregroundStyle(Color.five.inkSecondary)
                        .accessibilityIdentifier("calendar-interview-note")
                }
            } else if model.isCurrentQuestion, let problem = model.range.problem {
                LiveProblemView(problem: problem, language: copy.language, retry: model.load)
            } else if model.isCurrentDayQuestion, let problem = model.dayRange.problem {
                LiveProblemView(
                    problem: problem,
                    language: copy.language,
                    retry: { await model.loadSelectedDay(force: true) }
                )
            } else if isLoadingEvent {
                ProgressView(FiveLocalization.text("common.loading", language: copy.language))
                    .accessibilityIdentifier("live-loading")
            } else {
                Text(copy("gone"))
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityIdentifier("calendar-gone")
            }
        }
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .navigationTitle(model.event(id)?.title ?? "")
        .refreshable { await model.load() }
        .sheet(item: $form) { form in
            CalendarFormSheet(model: form, copy: copy) { self.form = nil }
        }
        .confirmationDialog(copy("delete.title"), isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button(copy("delete"), role: .destructive) {
                Task {
                    if let event = model.event(id), await model.delete(event) {
                        dismiss()
                    }
                }
            }
            .accessibilityIdentifier("calendar-delete-confirm")
        } message: {
            Text(copy("delete.body"))
        }
    }

    private var isLoadingEvent: Bool {
        !model.isCurrentQuestion || model.range.isLoading
            || (model.dayQuestion != nil && (!model.isCurrentDayQuestion || model.dayRange.isLoading))
    }

    private func details(_ event: CalendarEvent) -> some View {
        Section {
            Text(event.title)
                .font(Font.five.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("calendar-event-title")
            if let start = event.start {
                LabeledContent(copy("starts"), value: "\(copy.day(of: start)) · \(copy.time(of: start))")
            }
            if let end = event.end {
                LabeledContent(copy("ends"), value: "\(copy.day(of: end)) · \(copy.time(of: end))")
            }
            LabeledContent(copy("kind"), value: CalendarText.kind(event.kind, copy))
            LabeledContent(copy("status"), value: CalendarText.status(event.status, copy))
            if let place = event.place {
                LabeledContent(copy("place"), value: place)
                    .textSelection(.enabled)
            }
            if let candidate = event.candidateName {
                LabeledContent(copy("candidate"), value: candidate)
            }
            if let role = event.roleTitle {
                LabeledContent(copy("role"), value: role)
            }
        } footer: {
            Text(copy("cairo"))
        }
    }

    private func actions(_ event: CalendarEvent) -> some View {
        Section {
            Button(copy("edit")) { form = model.form(event) }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("calendar-edit")
            Button(copy("delete"), role: .destructive) { confirmsDelete = true }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .disabled(model.write.isSending)
                .accessibilityIdentifier("calendar-delete")
        }
    }
}

struct CalendarFormSheet: View {
    @Bindable var model: CalendarFormModel
    let copy: WorkCopy
    let close: () -> Void

    var body: some View {
        WorkFormSheet(
            title: copy(model.event == nil ? "add" : "edit"), identifier: "calendar-form", write: model.write,
            copy: copy, save: model.save, close: close, isAdmitted: model.context.isCurrent()
        ) {
            Section {
                WorkTextField(label: copy("title"), text: $model.title, identifier: "calendar-form-title")
                Picker(copy("kind"), selection: $model.kind) {
                    ForEach(kinds, id: \.self) { Text(CalendarText.kind($0, copy)).tag($0) }
                }
                .accessibilityIdentifier("calendar-form-kind")
                if model.event != nil {
                    Picker(copy("status"), selection: $model.status) {
                        ForEach(statuses, id: \.self) { Text(CalendarText.status($0, copy)).tag($0) }
                    }
                    .accessibilityIdentifier("calendar-form-status")
                }
            }
            Section {
                WorkDatePicker(
                    label: copy("starts"), date: $model.start, components: [.date, .hourAndMinute],
                    language: copy.language, identifier: "calendar-form-start"
                )
                WorkDatePicker(
                    label: copy("ends"), date: $model.end, components: [.date, .hourAndMinute],
                    language: copy.language, identifier: "calendar-form-end"
                )
            } footer: {
                Text(copy("cairo"))
            }
            Section {
                WorkTextField(label: copy("place"), text: $model.place, identifier: "calendar-form-place")
            }
            if let key = model.errorKey {
                Text(copy(key))
                    .foregroundStyle(Color.five.destructive)
                    .accessibilityIdentifier("calendar-form-error")
            }
        }
    }

    private var kinds: [CalendarEventKind] {
        CalendarEventKind.known + (CalendarEventKind.known.contains(model.kind) ? [] : [model.kind])
    }

    private var statuses: [CalendarEventStatus] {
        CalendarEventStatus.known + (CalendarEventStatus.known.contains(model.status) ? [] : [model.status])
    }
}
