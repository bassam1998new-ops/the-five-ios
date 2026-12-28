import CoreNetwork
import DesignSystem
import SwiftUI

struct PersonFormSheet: View {
    @Bindable var model: PersonFormModel
    @Environment(\.dismiss) private var dismiss
    @State private var isDiscarding = false

    private var copy: PeopleCopy {
        PeopleCopy(language: model.context.language)
    }

    var body: some View {
        NavigationStack {
            Form {
                if model.write.isSaved {
                    receipt
                } else {
                    PersonFormFields(model: model)
                        .disabled(model.isLocked)
                    sendSection
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.five.canvas)
            .navigationTitle(copy.text(model.isAdding ? "add.title" : "edit.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(
                        copy.text(model.isLocked || model.write.isSaved ? "edit.close" : "edit.cancel"),
                        action: close
                    )
                    .accessibilityIdentifier("person-form-cancel")
                    .confirmationDialog(
                        copy.text("edit.discard.title"), isPresented: $isDiscarding, titleVisibility: .visible
                    ) {
                        Button(copy.text("edit.discard"), role: .destructive) { dismiss() }
                        Button(copy.text("edit.keep"), role: .cancel) {}
                    }
                }
            }
        }
        .environment(\.layoutDirection, model.context.language.layoutDirection)
        .interactiveDismissDisabled(model.isDirty && !model.isLocked && !model.write.isSaved)
        .task { await model.loadManagers() }
        .onChange(of: model.draft) { model.edited() }
    }

    private var sendSection: some View {
        Section {
            LiveWriteNotice(model.write, language: model.context.language) { _ in
                Task { await model.confirmed() }
            }
            if model.write.unconfirmedDraft == nil {
                FiveButton(
                    copy.text(model.write.isSending ? "edit.saving" : model.isAdding ? "add.save" : "edit.save"),
                    isDisabled: !model.canSave
                ) {
                    Task { await model.save() }
                }
                .accessibilityIdentifier("person-form-save")
            }
        }
    }

    private var receipt: some View {
        Section {
            Label(copy.text(model.isAdding ? "add.done" : "saved.details"), systemImage: "checkmark.circle")
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("person-form-receipt")
            FiveButton(copy.text("edit.done")) { dismiss() }
                .accessibilityIdentifier("person-form-done")
        }
    }

    private func close() {
        if model.isDirty, !model.isLocked, !model.write.isSaved {
            isDiscarding = true
        } else {
            dismiss()
        }
    }
}
