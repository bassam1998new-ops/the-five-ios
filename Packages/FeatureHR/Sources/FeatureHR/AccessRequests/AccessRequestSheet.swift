import CoreNetwork
import DesignSystem
import SwiftUI

struct AccessRequestSheet: View {
    let model: AccessRequestsModel
    @Environment(\.dismiss) private var dismiss

    private var copy: AccessCopy {
        AccessCopy(language: model.context.language)
    }

    var body: some View {
        NavigationStack {
            Form {
                if model.write.isSaved {
                    sent(model.receipt)
                } else {
                    fields
                    sendSection
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.five.canvas)
            .navigationTitle(copy.text("ask.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy.text("ask.cancel")) { dismiss() }
                        .accessibilityIdentifier("access-close")
                }
            }
        }
        .environment(\.layoutDirection, model.context.language.layoutDirection)
        .onDisappear { model.reset() }
    }

    private var fields: some View {
        @Bindable var model = model
        return Section {
            Picker(copy.text("ask.section"), selection: $model.section) {
                Text(copy.text("ask.choose")).tag(String?.none)
                ForEach(model.choices, id: \.self) { key in
                    Text(copy.section(key)).tag(String?.some(key))
                }
            }
            .accessibilityIdentifier("access-section")
            TextField(copy.text("ask.reason"), text: $model.note, axis: .vertical)
                .lineLimit(2...)
                .accessibilityIdentifier("access-note")
            if model.note.utf16.count > AccessAskDraft.noteLimit {
                Text(copy.text("ask.tooLong"))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.destructive)
            }
        }
        .disabled(model.isLocked)
        .onChange(of: model.section) { _, _ in model.write.clear() }
        .onChange(of: model.note) { _, _ in model.write.clear() }
    }

    private var sendSection: some View {
        Section {
            LiveWriteNotice(model.write, language: model.context.language) { _ in
                Task { await model.load() }
            }
            if model.write.unconfirmedDraft == nil {
                FiveButton(
                    copy.text(model.write.isSending ? "ask.sending" : "ask.send"),
                    isDisabled: model.draft == nil || model.write.isSending
                ) {
                    Task { await model.send() }
                }
                .accessibilityIdentifier("access-send")
            }
        }
    }

    private func sent(_ receipt: AccessRequestReceipt?) -> some View {
        Section {
            Label(copy.text("ask.sent"), systemImage: "checkmark.circle")
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("access-receipt")
            if let receipt {
                EmployeeNote(text: copy.section(receipt.section))
                EmployeeNote(text: copy.text("card.deciders", String(receipt.grantorCount)))
            }
            FiveButton(copy.text("ask.done")) { dismiss() }
                .accessibilityIdentifier("access-done")
        }
    }
}
