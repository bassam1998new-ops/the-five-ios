import CoreNetwork
import DesignSystem
import SwiftUI

struct ProjectMemberFormSheet: View {
    @Bindable var model: ProjectMemberFormModel
    let copy: WorkCopy
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                fields
                    .disabled(model.write.isSending || model.write.unconfirmedDraft != nil)
                Section {
                    LiveWriteNotice(model.write, language: copy.language) { _ in
                        Task { await finish(model.finished()) }
                    }
                    if model.write.unconfirmedDraft == nil {
                        FiveButton(copy.shared(model.write.isSending ? "saving" : "save"), isDisabled: !model.canSave) {
                            Task { await finish(model.save()) }
                        }
                        .accessibilityIdentifier("project-member-save")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.five.grouped)
            .tint(Color.five.primaryAction)
            .navigationTitle(copy("member.add"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy.shared("cancel")) { dismiss() }
                        .accessibilityIdentifier("project-member-cancel")
                }
            }
        }
        .environment(\.layoutDirection, copy.language.layoutDirection)
    }

    private var fields: some View {
        Section {
            if model.choices.isEmpty {
                Text(copy("member.nobody"))
                    .foregroundStyle(Color.five.inkSecondary)
            } else {
                Picker(copy("member.person"), selection: $model.employeeID) {
                    Text(copy("member.choose")).tag(UUID?.none)
                    ForEach(model.choices, id: \.id) { Text($0.name).tag(UUID?.some($0.id)) }
                }
                .accessibilityIdentifier("project-member-person")
                WorkTextField(label: copy("member.role"), text: $model.role, identifier: "project-member-role")
                if model.isRoleTooLong {
                    Text(copy("member.role.tooLong"))
                        .foregroundStyle(Color.five.destructive)
                }
            }
        }
    }

    private func finish(_ saved: Bool) {
        if saved {
            dismiss()
        }
    }
}
