import CoreNetwork
import DesignSystem
import SwiftUI

struct ProfileEditSheet: View {
    let editor: ProfileEditor
    @Bindable var model: AccountModel
    let language: FiveAppLanguage

    private var write: SafeWrite<ProfileChange, ProfileReceipt> {
        switch editor {
        case .phone: model.phoneWrite
        case .emergency: model.contactWrite
        case .details: model.detailsWrite
        }
    }

    /// The draft cannot change while a send is out or waiting to be checked.
    private var isLocked: Bool {
        model.isBusy || write.unconfirmedDraft != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    fields.disabled(isLocked)
                }
                if !model.conflictValues.isEmpty {
                    conflictSection
                }
                Section {
                    if model.isBusy {
                        ProgressView(copy("\(editor.rawValue).busy"))
                    }
                    if let problem = model.profile.problem {
                        Text(problem.message ?? copy("profile.review.refresh"))
                            .font(Font.five.secondary)
                            .foregroundStyle(Color.five.inkSecondary)
                            .accessibilityIdentifier("profile-refresh-required")
                    }
                    AccountWriteNotice(write: write, language: language, disabled: model.isBusy) {
                        await model.retry(editor)
                    }
                }
            }
            .navigationTitle(copy(title))
            .accountInlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("action.cancel")) { model.editor = nil }
                        .disabled(model.isBusy)
                        .accessibilityIdentifier("profile-edit-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(copy("action.save")) {
                        Task { await save() }
                    }
                    .disabled(isLocked || !model.conflictValues.isEmpty)
                    .accessibilityIdentifier("profile-edit-save")
                }
            }
        }
        .interactiveDismissDisabled(model.isBusy)
    }

    private var conflictSection: some View {
        Section {
            Label(copy("profile.review.title"), systemImage: "exclamationmark.circle")
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityIdentifier("profile-conflict-review")
            ForEach(ProfileField.fields(for: editor), id: \.self) { field in
                if let current = model.conflictValues[field] {
                    conflict(field, current: current)
                }
            }
        }
    }

    private func conflict(_ field: ProfileField, current: String) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            Text(copy(field.labelKey))
                .font(Font.five.headline)
            reviewValue("profile.review.latest", current, field: field)
            reviewValue("profile.review.mine", model.editedValue(field, in: editor), field: field)
            Button(copy("profile.review.useLatest")) { model.resolve(field, keepMine: false) }
                .buttonStyle(.borderless)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityLabel(AccountCopy.format("profile.review.useLatestField", language, copy(field.labelKey)))
                .accessibilityIdentifier("profile-use-latest-\(field.rawValue)")
            Button(copy("profile.review.keepMine")) { model.resolve(field, keepMine: true) }
                .buttonStyle(.borderless)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityLabel(AccountCopy.format("profile.review.keepMineField", language, copy(field.labelKey)))
                .accessibilityIdentifier("profile-keep-mine-\(field.rawValue)")
        }
        .disabled(model.isBusy)
        .accessibilityIdentifier("profile-conflict-\(field.rawValue)")
    }

    private func reviewValue(_ key: String, _ value: String, field: ProfileField) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(copy(key))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
            Text(value.isEmpty ? copy("profile.review.empty") : (
                field == .phone || field == .emergencyPhone ? FiveLocalization.isolateLTR(value) : value
            ))
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        switch editor {
        case .phone: "phone.sheet.title"
        case .emergency: model.linked?.emergencyContact == nil ? "emergency.sheet.add" : "emergency.sheet.edit"
        case .details: "details.sheet.title"
        }
    }

    @ViewBuilder
    private var fields: some View {
        switch editor {
        case .phone:
            phoneField($model.phoneDraft, id: "profile-phone-field")
        case .emergency:
            TextField(copy("emergency.name"), text: $model.emergencyDraft.name)
                .accessibilityIdentifier("profile-emergency-name")
            error(model.nameError)
            phoneField($model.emergencyDraft.phone, id: "profile-emergency-phone")
        case .details:
            detailField("details.preferredName", $model.detailsDraft.preferredName, id: "profile-preferred-name")
            detailField("details.homeAddress", $model.detailsDraft.homeAddress, id: "profile-home-address")
            detailField("details.relationship", $model.detailsDraft.relationship, id: "profile-relationship")
        }
    }

    /// The label stays visible once the field is filled.
    private func detailField(_ key: String, _ text: Binding<String>, id: String) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(copy(key))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityHidden(true)
            TextField(copy(key), text: text, axis: .vertical)
                .accessibilityLabel(copy(key))
                .accessibilityIdentifier(id)
        }
    }

    @ViewBuilder
    private func phoneField(_ text: Binding<String>, id: String) -> some View {
        TextField(copy("contact.phone"), text: text)
            .fieldKeyboard(.phone)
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
        switch editor {
        case .phone: await model.savePhone()
        case .emergency: await model.saveEmergencyContact()
        case .details: await model.saveDetails()
        }
    }

    private func copy(_ key: String) -> String {
        AccountCopy.text(key, language)
    }
}
