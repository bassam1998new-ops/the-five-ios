import CoreNetwork
import DesignSystem
import SwiftUI

struct RoleFormView: View {
    @Bindable var form: RoleFormModel
    let language: FiveAppLanguage
    let close: () -> Void

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        NavigationStack {
            Form {
                if form.isRetired {
                    Text(LiveCopy.title(APIProblem(.denied), language: language))
                } else {
                    basics.disabled(form.isLocked || form.creation.savedEarlier)
                    terms.disabled(form.isLocked || form.creation.savedEarlier)
                    sendSection
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.five.grouped)
            .tint(Color.five.primaryAction)
            .navigationTitle(copy(form.original == nil ? "roles.new" : "role.action.edit"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("action.close"), action: close)
                        .accessibilityIdentifier("role-form-close")
                }
            }
        }
        .environment(\.layoutDirection, language.layoutDirection)
        .interactiveDismissDisabled(form.isSending)
        .onChange(of: form.changes) { form.edited() }
    }

    private var basics: some View {
        Section {
            text("form.title", $form.title, .title, identifier: "role-title")
            text("form.department", $form.department, .department, identifier: "role-department")
            text("form.city", $form.city, .city, identifier: "role-city")
            text("form.seniority", $form.seniority, .seniority, identifier: "role-seniority")
            text("form.experience", $form.experience, .experience, identifier: "role-experience")
            Picker(copy("form.priority"), selection: $form.priority) {
                ForEach(HiringRole.Priority.allCases, id: \.self) { priority in
                    Text(copy.priority(priority)).tag(priority)
                }
            }
            text("form.vacancies", $form.vacancies, .vacancies, identifier: "role-vacancies")
                .fieldKeyboard(.wholeNumber)
        }
    }

    private var terms: some View {
        Section {
            text("form.salaryMin", $form.salaryMin, .salaryMin, identifier: "role-salary-min")
                .fieldKeyboard(.amount)
            text("form.salaryMax", $form.salaryMax, .salaryMax, identifier: "role-salary-max")
                .fieldKeyboard(.amount)
            text("form.skills", $form.skills, .skills, identifier: "role-skills")
            Toggle(copy("form.hasDeadline"), isOn: $form.hasDeadline)
                .accessibilityIdentifier("role-has-deadline")
            if form.hasDeadline {
                DatePicker(copy("form.deadline"), selection: $form.deadline, displayedComponents: .date)
                    .environment(\.calendar, WorkplaceTime.calendar)
                    .environment(\.timeZone, WorkplaceTime.zone)
                    .environment(\.locale, FiveLocale.westernDigits(for: language.locale))
            }
            HiringFieldError(text: form.error(.deadline).map { copy($0) })
        } footer: {
            Text(copy("form.skillsHint"))
        }
    }

    private func text(
        _ key: String, _ value: Binding<String>, _ field: RoleFormModel.Field, identifier: String
    ) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(copy(key))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
            TextField(copy(key), text: value, axis: .vertical)
                .accessibilityLabel(copy(key))
                .accessibilityIdentifier(identifier)
            HiringFieldError(text: form.error(field).map { copy($0) })
        }
    }

    private var sendSection: some View {
        Section {
            OnceWriteNotice(write: form.creation, language: language)
            RepeatableWriteNotice(write: form.update, language: language)
            if form.isSending {
                ProgressView(copy("action.saving"))
                    .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget)
            } else if form.canSave, !form.update.canRetryReviewed {
                FiveButton(copy("action.save"), isDisabled: !form.hasChanges) {
                    Task {
                        await form.save()
                        if form.isSaved {
                            close()
                        }
                    }
                }
                .accessibilityIdentifier("role-save")
            }
        }
    }
}
