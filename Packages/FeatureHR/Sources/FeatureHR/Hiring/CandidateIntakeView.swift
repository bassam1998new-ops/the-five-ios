import CoreNetwork
import DesignSystem
import SwiftUI

/// One sheet, including the receipt: a failed role assignment must never create the candidate again.
struct CandidateIntakeView: View {
    @Bindable var form: CandidateIntakeModel
    let language: FiveAppLanguage
    let close: () -> Void
    let open: (UUID) -> Void
    @State private var confirming = false
    @State private var distinctAction = false

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        NavigationStack {
            Form {
                if !form.write.isSaved {
                    person.disabled(form.isLocked)
                    work.disabled(form.isLocked)
                }
                sendSection
            }
            .scrollContentBackground(.hidden)
            .background(Color.five.grouped)
            .tint(Color.five.primaryAction)
            .navigationTitle(copy("intake.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("action.close"), action: close)
                        .disabled(!form.canClose)
                        .accessibilityIdentifier("candidate-create-close")
                }
            }
            .confirmationDialog(
                copy(distinctAction ? "intake.distinctConfirm" : "intake.confirm"),
                isPresented: $confirming, titleVisibility: .visible
            ) {
                if distinctAction {
                    Button(copy("intake.distinct")) { form.confirmDistinct() }
                } else {
                    Button(copy("action.save")) { Task { await form.submit() } }
                }
                Button(copy("action.cancel"), role: .cancel) {}
            }
        }
        .environment(\.layoutDirection, language.layoutDirection)
        .interactiveDismissDisabled(!form.canClose)
    }

    private var person: some View {
        Section {
            field("edit.name", $form.name, "candidate-create-name")
            field("candidate.email", $form.email, "candidate-create-email")
            field("candidate.phone", $form.phone, "candidate-create-phone")
            field("form.city", $form.city, "candidate-create-city")
        }
    }

    private var work: some View {
        Section {
            field("candidate.jobTitle", $form.title, "candidate-create-title")
            field("candidate.company", $form.company, "candidate-create-company")
            field("form.experience", $form.experience, "candidate-create-experience")
            field("candidate.source", $form.source, "candidate-create-source")
            if !form.roles.isEmpty {
                Picker(copy("candidates.role"), selection: $form.roleID) {
                    Text(copy("intake.noRole")).tag(UUID?.none)
                    ForEach(form.roles) { Text($0.title).tag(UUID?.some($0.id)) }
                }
                .accessibilityIdentifier("candidate-create-role")
            }
        }
    }

    private func field(_ key: String, _ value: Binding<String>, _ identifier: String) -> some View {
        WorkTextField(label: copy(key), text: value, identifier: identifier, error: nil)
    }

    private var sendSection: some View {
        Section {
            if let receipt = form.receipt {
                Label(copy(receiptKey(receipt)), systemImage: "checkmark.circle")
                    .accessibilityIdentifier("candidate-create-receipt")
                FiveButton(copy("intake.openRecord")) { open(receipt.candidateID) }
                    .accessibilityIdentifier("candidate-create-open")
            } else if form.write.isSaved {
                HiringNote(copy("intake.savedEarlier"))
            } else if form.write.isSending || form.checking {
                ProgressView(copy("action.saving"))
            } else {
                HiringFieldError(text: form.validation.map { copy($0) })
                if form.draft.distinct {
                    HiringNote(copy("intake.distinctAccepted"))
                } else if let problem = form.abilityProblem ?? form.write.problem {
                    HiringFieldError(text: problem.message ?? copy("intake.failed"))
                }
                if form.canConfirmDistinct {
                    Button(copy("intake.distinct")) {
                        distinctAction = true
                        confirming = true
                    }
                    .accessibilityIdentifier("candidate-create-distinct")
                }
                if form.write.unconfirmedDraft != nil {
                    HiringNote(copy("intake.unconfirmed"))
                    FiveButton(copy("recheck.action")) { Task { await form.submit() } }
                        .accessibilityIdentifier("candidate-create-retry")
                } else {
                    FiveButton(copy("action.save"), isDisabled: !form.draft.isValid) {
                        distinctAction = false
                        confirming = true
                    }
                    .accessibilityIdentifier("candidate-create-save")
                }
            }
        }
    }

    private func receiptKey(_ receipt: CandidateIntakeReceipt) -> String {
        switch receipt.application {
        case .saved: "intake.savedWithRole"
        case .failed: "intake.savedRoleFailed"
        case .notRequested: "intake.saved"
        }
    }
}
