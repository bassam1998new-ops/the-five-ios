import CoreNetwork
import DesignSystem
import SwiftUI

struct CandidateEditView: View {
    @Bindable var form: CandidateEditModel
    let language: FiveAppLanguage
    let close: () -> Void

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        NavigationStack {
            Form {
                person.disabled(form.isLocked)
                work.disabled(form.isLocked)
                if form.canEditPay {
                    pay.disabled(form.isLocked)
                }
                sendSection
            }
            .scrollContentBackground(.hidden)
            .background(Color.five.grouped)
            .tint(Color.five.primaryAction)
            .navigationTitle(copy("edit.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("action.close"), action: close)
                        .accessibilityIdentifier("candidate-edit-close")
                }
            }
        }
        .environment(\.layoutDirection, language.layoutDirection)
        .interactiveDismissDisabled(form.write.isSending)
        .onChange(of: form.changes) { form.edited() }
    }

    private var person: some View {
        Section {
            field("edit.name", $form.name, identifier: "candidate-edit-name", error: .name)
            field("candidate.email", $form.email, identifier: "candidate-edit-email")
            field("candidate.phone", $form.phone, identifier: "candidate-edit-phone")
            field("form.city", $form.city, identifier: "candidate-edit-city")
            Toggle(copy("edit.warm"), isOn: $form.isWarm)
                .accessibilityIdentifier("candidate-edit-warm")
        }
    }

    private var work: some View {
        Section {
            field("candidate.jobTitle", $form.title, identifier: "candidate-edit-title")
            field("candidate.company", $form.company, identifier: "candidate-edit-company")
            field("form.experience", $form.experience, identifier: "candidate-edit-experience")
            field("candidate.notice", $form.noticePeriod, identifier: "candidate-edit-notice")
            field("form.skills", $form.skills, identifier: "candidate-edit-skills")
        } footer: {
            Text(copy("form.skillsHint"))
        }
    }

    private var pay: some View {
        Section(copy("candidate.pay")) {
            field(
                "candidate.currentSalary", $form.currentSalary, identifier: "candidate-edit-current-salary",
                error: .currentSalary
            )
            .fieldKeyboard(.amount)
            field(
                "candidate.expectedSalary", $form.expectedSalary, identifier: "candidate-edit-expected-salary",
                error: .expectedSalary
            )
            .fieldKeyboard(.amount)
        }
    }

    private func field(
        _ key: String, _ value: Binding<String>, identifier: String, error: CandidateEditModel.Field? = nil
    ) -> some View {
        WorkTextField(
            label: copy(key), text: value, identifier: identifier,
            error: error.flatMap { form.error($0) }.map { copy($0) }
        )
    }

    private var sendSection: some View {
        Section {
            LiveWriteNotice(form.write, language: language) { _ in
                Task { await form.reload() }
                close()
            }
            if form.write.isSending {
                ProgressView(copy("action.saving"))
                    .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget)
            } else if form.write.unconfirmedDraft == nil {
                FiveButton(copy("action.save"), isDisabled: !form.hasChanges) {
                    Task {
                        await form.save()
                        if form.write.isSaved {
                            close()
                        }
                    }
                }
                .accessibilityIdentifier("candidate-edit-save")
            }
        }
    }
}
