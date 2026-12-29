import CoreNetwork
import DesignSystem
import SwiftUI

struct CorrectionSheet: View {
    @Bindable var model: MyAttendanceModel
    let copy: AttendanceCopy
    let close: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                if model.write.isSaved {
                    receipt
                } else {
                    fields
                    actions
                }
            }
            .fiveBoardList()
            .navigationTitle(copy("request.title"))
            .accountInlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("request.close"), action: close)
                        .accessibilityIdentifier("attendance-form-close")
                }
            }
        }
    }

    private var receipt: some View {
        Section {
            Label(copy("request.sent"), systemImage: "checkmark.circle")
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)
                .accessibilityIdentifier("attendance-request-sent")
            Button(copy("request.done"), action: close)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("attendance-request-done")
        }
    }

    private var fields: some View {
        Section {
            DatePicker(copy("request.day"), selection: $model.day, in: model.dayRange, displayedComponents: .date)
                .accessibilityIdentifier("attendance-form-day")
            Picker(selection: $model.kind) {
                ForEach(PunchKind.allCases, id: \.self) { Text(copy.kind($0)).tag($0) }
            } label: {
                Text(copy("request.kind"))
            }
            .accessibilityIdentifier("attendance-form-kind")
            DatePicker(copy("request.time"), selection: $model.time, displayedComponents: .hourAndMinute)
                .accessibilityIdentifier("attendance-form-time")
            TextField(copy("request.reason"), text: $model.reason, axis: .vertical)
                .lineLimit(3 ... 8)
                .accessibilityLabel(copy("request.reason"))
                .accessibilityIdentifier("attendance-form-reason")
            ForEach(["date", "kind", "time", "reason"], id: \.self) { name in
                if let message = model.write.problem?.fields[name] {
                    Text(message)
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.destructive)
                }
            }
        } header: {
            Text(copy("request.hint"))
                .textCase(nil)
        } footer: {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(copy("request.dayHint"))
                Text(copy("request.zone"))
            }
        }
        .environment(\.timeZone, WorkplaceTime.zone)
        .environment(\.calendar, WorkplaceTime.calendar)
        .disabled(model.write.isSending || model.write.unconfirmedDraft != nil)
    }

    private var actions: some View {
        Section {
            if model.showsInvalid, model.request == nil {
                Text(copy("request.invalid"))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.destructive)
                    .accessibilityIdentifier("attendance-form-invalid")
            }
            LiveWriteNotice(model.write, language: copy.language) { _ in
                Task { await model.confirmed() }
            }
            if model.write.unconfirmedDraft == nil {
                Button(model.write.isSending ? copy("request.sending") : copy("request.send")) {
                    Task { await model.send() }
                }
                .font(Font.five.button)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .disabled(model.write.isSending)
                .accessibilityIdentifier("attendance-form-send")
            }
        }
    }
}
