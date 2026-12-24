import CoreNetwork
import DesignSystem
import SwiftUI

struct ProfileEditSheet: View {
    let editor: ProfileEditor
    @Bindable var model: AccountModel
    let language: FiveAppLanguage

    private var write: SafeWrite<ProfileChange, ProfileReceipt> {
        editor == .phone ? model.phoneWrite : model.contactWrite
    }

    /// The draft cannot change while a send is out or waiting to be checked.
    private var isLocked: Bool {
        write.isSending || write.unconfirmedDraft != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    fields.disabled(isLocked)
                }
                Section {
                    if write.isSending {
                        ProgressView(copy(editor == .phone ? "phone.busy" : "emergency.busy"))
                    }
                    LiveWriteNotice(write, language: language) { _ in
                        Task { await model.saved(editor == .phone ? "phone.done" : "emergency.done") }
                    }
                }
            }
            .navigationTitle(copy(title))
            .accountInlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("action.cancel")) { model.editor = nil }
                        .disabled(write.isSending)
                        .accessibilityIdentifier("profile-edit-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(copy("action.save")) {
                        Task { await save() }
                    }
                    .disabled(isLocked)
                    .accessibilityIdentifier("profile-edit-save")
                }
            }
        }
        .interactiveDismissDisabled(write.isSending)
    }

    private var title: String {
        if editor == .phone {
            return "phone.sheet.title"
        }
        return model.linked?.emergencyContact == nil ? "emergency.sheet.add" : "emergency.sheet.edit"
    }

    @ViewBuilder
    private var fields: some View {
        if editor == .phone {
            phoneField($model.phoneDraft, id: "profile-phone-field")
        } else {
            TextField(copy("emergency.name"), text: $model.emergencyDraft.name)
                .accessibilityIdentifier("profile-emergency-name")
            error(model.nameError)
            phoneField($model.emergencyDraft.phone, id: "profile-emergency-phone")
        }
    }

    @ViewBuilder
    private func phoneField(_ text: Binding<String>, id: String) -> some View {
        TextField(copy("contact.phone"), text: text)
            .accountPhoneKeyboard()
            .environment(\.layoutDirection, .leftToRight)
            .accessibilityIdentifier(id)
        error(model.phoneError)
        if let message = write.problem?.fields["phone"] ?? write.problem?.fields["emergencyContact.phone"] {
            errorText(message)
        }
    }

    @ViewBuilder
    private func error(_ key: String?) -> some View {
        if let key {
            errorText(copy(key))
        }
    }

    private func errorText(_ value: String) -> some View {
        Text(value)
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.destructive)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("profile-field-error")
    }

    private func save() async {
        if editor == .phone {
            await model.savePhone()
        } else {
            await model.saveEmergencyContact()
        }
    }

    private func copy(_ key: String) -> String {
        AccountCopy.text(key, language)
    }
}
