import CoreNetwork
import DesignSystem
import SwiftUI

/// Native form and explicit review. All data comes from the selected shift's complete template.
struct ShiftTemplateEditor: View {
    @Bindable var model: ShiftTemplateModel
    let copy: AttendanceCopy
    let saved: () async -> Void
    let close: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                if model.isRetired {
                    Text(copy("template.disabled"))
                        .accessibilityIdentifier("shift-template-denied")
                } else if let receipt = model.receipt {
                    receiptSection(receipt)
                } else if model.isReviewing || model.waitsForAnswer {
                    review
                } else if let details = model.details {
                    ShiftTemplateFields(model: model, details: details, copy: copy) {
                        Task { await model.review() }
                    }
                } else if let problem = model.problem {
                    Text(problem.message ?? copy("template.loadFailed"))
                        .accessibilityIdentifier("shift-template-failed")
                    Button(copy("template.retry")) { Task { await model.load() } }
                        .frame(minHeight: CGFloat.five.minTapTarget)
                } else {
                    ProgressView(copy("template.loading"))
                        .accessibilityIdentifier("shift-template-loading")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.five.canvas)
            .navigationTitle(copy(model.isReviewing ? "template.review" : "template.edit"))
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("request.close"), action: close)
                        .disabled(model.write.isSending)
                        .accessibilityIdentifier("shift-template-close")
                }
            }
        }
        .task { await model.open() }
        .interactiveDismissDisabled(model.write.isSending)
        .environment(\.layoutDirection, copy.language.layoutDirection)
    }

    @ViewBuilder private var review: some View {
        if let preview = model.preview {
            ShiftTemplateReview(preview: preview, places: model.details?.places ?? [], copy: copy) {
                Task { await model.more() }
            }
        }
        Section {
            if model.waitsForAnswer {
                Text(copy(model.write.isSending ? "template.sending" : "template.unknown"))
                    .accessibilityIdentifier("shift-template-uncertain")
                if !model.write.isSending {
                    Button(copy("template.checkOriginal")) {
                        Task {
                            await model.retry()
                            if model.receipt != nil { await saved() }
                        }
                    }
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("shift-template-retry-original")
                }
            } else if model.isLoading {
                ProgressView(copy("schedule.previewing"))
            } else {
                reviewActions
            }
        }
    }

    @ViewBuilder private var reviewActions: some View {
        if let failure = model.problem ?? model.write.problem {
            Text(failure.message ?? copy(model.detailsFailed ? "template.detailsFailed" : "template.previewFailed"))
                .foregroundStyle(Color.five.destructive)
                .accessibilityIdentifier("shift-template-problem")
        }
        if let preview = model.preview {
            if !preview.canApply {
                Text(copy("schedule.reason.\(SchedulePreviewSheet.reasonKey(preview.reason))"))
                    .foregroundStyle(Color.five.destructive)
                    .accessibilityIdentifier("shift-template-held")
            } else if preview.expiresAt <= Date() || model.detailsFailed {
                Text(copy("template.reviewAgain"))
                    .foregroundStyle(Color.five.destructive)
            } else {
                if preview.impact.confirmCount > 0 {
                    Toggle(isOn: $model.reviewed) {
                        Text(copy("template.confirmPeople").replacingOccurrences(
                            of: "%@", with: copy.number(preview.impact.confirmCount)
                        ))
                    }
                    .accessibilityIdentifier("shift-template-reviewed-people")
                }
                Button(copy("template.apply")) {
                    Task {
                        await model.confirm()
                        if model.receipt != nil { await saved() }
                    }
                }
                .font(Font.five.button)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .disabled(model.confirmation == nil)
                .accessibilityIdentifier("shift-template-confirm")
            }
        }
        Button(copy("template.back")) { model.backToEdit() }
            .frame(minHeight: CGFloat.five.minTapTarget)
            .accessibilityIdentifier("shift-template-back-to-edit")
        if model.preview == nil || model.detailsFailed || model.preview.map({ $0.expiresAt <= Date() }) == true {
            Button(copy("template.reviewAgain")) { Task { await model.review() } }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("shift-template-review-again")
        }
    }

    private func receiptSection(_ receipt: ShiftTemplateReceipt) -> some View {
        Section {
            Label(copy("template.saved"), systemImage: "checkmark.circle")
                .font(Font.five.headline)
                .accessibilityIdentifier("shift-template-receipt")
            LabeledContent(copy("template.finding.target"), value: copy.number(receipt.targetCount))
            LabeledContent(copy("template.finding.affected"), value: copy.number(receipt.affectedCount))
            LabeledContent(copy("template.startsOn"), value: copy.day(receipt.startsOn))
            Button(copy("request.done"), action: close)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("shift-template-done")
        }
    }
}

struct ShiftTemplateFields: View {
    @Bindable var model: ShiftTemplateModel
    let details: ShiftTemplateDetails
    let copy: AttendanceCopy
    let review: () -> Void

    var body: some View {
        Section(copy("template.details")) {
            TextField(copy("template.field.name"), text: $model.draft.name)
                .accessibilityIdentifier("shift-template-name")
            clock(copy("template.field.start"), text: $model.draft.start, id: "shift-template-start")
            clock(copy("template.field.end"), text: $model.draft.end, id: "shift-template-end")
            Toggle(copy("template.field.hasBreak"), isOn: $model.draft.hasBreak)
                .accessibilityIdentifier("shift-template-break")
            LabeledContent(copy("shifts.assigned"), value: copy.number(details.assigned))
            LabeledContent(copy("template.finding.future"), value: copy.number(details.futureAssigned))
        }
        Section(copy("template.field.workdays")) {
            ForEach(WeekDay.allCases.indices, id: \.self) { day in
                dayFields(day)
            }
        }
        Section(copy("template.field.placeId")) {
            let active = details.places.filter(\.live)
            Picker(copy("template.field.placeId"), selection: $model.draft.placeID) {
                Text(copy("template.noPlace")).tag(UUID?.none)
                ForEach(active) { place in
                    Text(place.name).tag(UUID?.some(place.id))
                }
            }
            .accessibilityIdentifier("shift-template-place")
            if let original = details.template.placeID, !active.contains(where: { $0.id == original }) {
                Text(copy("template.inactivePlace"))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
            }
        }
        Section {
            TextField(copy("template.field.paidHours"), text: $model.draft.paid)
                .accessibilityIdentifier("shift-template-paid-hours")
            TextField(copy("template.field.overtimeAfterHours"), text: $model.draft.overtime)
                .accessibilityIdentifier("shift-template-overtime-hours")
            Text(copy("template.defaultHours"))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
        }
        #if os(iOS)
        .keyboardType(.decimalPad)
        #endif
        Section {
            if model.showsInvalid {
                Text(copy("template.invalid"))
                    .foregroundStyle(Color.five.destructive)
                    .accessibilityIdentifier("shift-template-invalid")
            }
            Button(copy("template.review"), action: review)
                .font(Font.five.button)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("shift-template-review")
        }
    }

    @ViewBuilder private func dayFields(_ day: Int) -> some View {
        Toggle(copy("week.\(WeekDay.allCases[day].rawValue)"), isOn: Binding(
            get: { model.draft.days.contains(day) }, set: { model.draft.setDay(day, working: $0) }
        ))
        .accessibilityIdentifier("shift-template-day-\(day)")
        if model.draft.days.contains(day) {
            Toggle(copy("template.customHours"), isOn: Binding(
                get: { model.draft.overrides[day] != nil }, set: { model.draft.setCustom(day, enabled: $0) }
            ))
            .accessibilityIdentifier("shift-template-custom-\(day)")
            if model.draft.overrides[day] != nil {
                clock(copy("template.field.start"), text: custom(day, start: true), id: "shift-template-start-\(day)")
                clock(copy("template.field.end"), text: custom(day, start: false), id: "shift-template-end-\(day)")
            }
        }
    }

    private func custom(_ day: Int, start: Bool) -> Binding<String> {
        Binding(get: {
            let override = model.draft.overrides[day]
            return start ? override?.start ?? model.draft.start : override?.end ?? model.draft.end
        }, set: { value in
            guard var override = model.draft.overrides[day] else { return }
            if start { override.start = value } else { override.end = value }
            model.draft.overrides[day] = override
        })
    }

    /// A wall-clock time, not the phone's time zone. The stored HH:mm is unchanged when the phone travels.
    private func clock(_ title: String, text: Binding<String>, id: String) -> some View {
        DatePicker(title, selection: Binding(get: {
            let parts = text.wrappedValue.split(separator: ":").compactMap { Int($0) }
            let hour = parts.first ?? 9, minute = parts.count == 2 ? parts[1] : 0
            return WorkplaceTime.calendar.date(from: .init(year: 2000, month: 6, day: 1, hour: hour, minute: minute))
                ?? Date(timeIntervalSince1970: 0)
        }, set: { text.wrappedValue = WorkplaceTime.clock(of: $0) }), displayedComponents: .hourAndMinute)
            .environment(\.timeZone, WorkplaceTime.zone)
            .environment(\.locale, FiveLocale.westernDigits(for: copy.language.locale))
            .accessibilityIdentifier(id)
    }
}
