import CoreNetwork
import DesignSystem
import SwiftUI

struct PersonEditSheet: View {
    let model: PersonModel
    @Environment(\.dismiss) private var dismiss
    @State private var isDiscarding = false

    private var copy: PeopleCopy {
        PeopleCopy(language: model.context.language)
    }

    private var isSaved: Bool {
        model.savedKey != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                if let savedKey = model.savedKey {
                    receipt(savedKey)
                } else {
                    fields
                    sendSection
                }
            }
            .navigationTitle(copy.text("edit.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy.text(model.isLocked || isSaved ? "edit.close" : "edit.cancel"), action: close)
                        .accessibilityIdentifier("person-edit-cancel")
                        .confirmationDialog(
                            copy.text("edit.discard.title"), isPresented: $isDiscarding, titleVisibility: .visible
                        ) {
                            Button(copy.text("edit.discard"), role: .destructive) {
                                model.discardEdit()
                                dismiss()
                            }
                            Button(copy.text("edit.keep"), role: .cancel) {}
                        }
                }
            }
        }
        .environment(\.layoutDirection, model.context.language.layoutDirection)
        .interactiveDismissDisabled(model.isDirty && !model.isLocked && !isSaved)
    }

    private var fields: some View {
        Section {
            field(.phone, label: "person.phone", identifier: "person-field-phone")
                .keyboardType(.phonePad)
                .textContentType(.telephoneNumber)
            field(.jobTitle, label: "person.jobTitle", identifier: "person-field-job")
            field(.department, label: "person.department", identifier: "person-field-department")
        } footer: {
            Text(copy.text("edit.footer"))
        }
        .disabled(model.isLocked)
    }

    private func field(_ field: PersonDraft.Field, label: String, identifier: String) -> some View {
        let text = Binding(
            get: { model.draft[field] },
            set: { value in
                model.draft[field] = value
                model.write.clear()
            }
        )
        return VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(copy.text(label))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityHidden(true)
            TextField(copy.text(label), text: text)
                .accessibilityLabel(copy.text(label))
                .accessibilityIdentifier(identifier)
            if let message = message(field) {
                Text(message)
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.destructive)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func message(_ field: PersonDraft.Field) -> String? {
        if let key = model.draft.error(field, from: model.original) {
            return copy.text(key)
        }
        return model.write.problem?.fields[field.rawValue]
    }

    private var sendSection: some View {
        Section {
            LiveWriteNotice(model.write, language: model.context.language) { _ in
                Task { await model.confirmed() }
            }
            if model.write.unconfirmedDraft == nil {
                FiveButton(
                    copy.text(model.write.isSending ? "edit.saving" : "edit.save"),
                    isDisabled: model.change == nil || model.write.isSending
                ) {
                    Task { await model.save() }
                }
                .accessibilityIdentifier("person-save")
            }
        }
    }

    private func receipt(_ key: String) -> some View {
        Section {
            Label(copy.text(key), systemImage: "checkmark.circle")
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("person-receipt")
            FiveButton(copy.text("edit.done")) { dismiss() }
                .accessibilityIdentifier("person-receipt-done")
        }
    }

    private func close() {
        if model.isDirty, !model.isLocked, !isSaved {
            isDiscarding = true
        } else {
            dismiss()
        }
    }
}
