import CoreNetwork
import DesignSystem
import SwiftUI

/// The fields of the add and edit form, with what the server said about each.
struct PersonFormFields: View {
    @Bindable var model: PersonFormModel

    private var copy: PeopleCopy {
        PeopleCopy(language: model.context.language)
    }

    var body: some View {
        Section {
            field("form.name", $model.draft.name, "name", id: "name")
            field("person.email", $model.draft.email, "email", id: "email")
                .fieldKeyboard(.email)
            field("person.phone", $model.draft.phone, "phone", id: "phone")
                .fieldKeyboard(.phone)
        }
        Section {
            field("person.jobTitle", $model.draft.jobTitle, "position", id: "job")
            field("person.department", $model.draft.department, "department", id: "department")
            field("person.branch", $model.draft.branch, "branch", id: "branch")
            field("person.code", $model.draft.code, "code", id: "code")
                .fieldKeyboard(.asTyped)
            if !model.managers.isEmpty {
                manager
            }
        }
        Section {
            field("form.nationalID", $model.draft.nationalID, "national_id", id: "national-id")
                .fieldKeyboard(.asTyped)
            day("person.startDate", $model.draft.startDate, "start_date", id: "start")
            day("form.birthDate", $model.draft.birthDate, "birth_date", id: "birth")
        }
    }

    private var manager: some View {
        Picker(copy.text("person.manager"), selection: $model.draft.managerID) {
            Text(copy.text("form.noManager")).tag(UUID?.none)
            ForEach(
                model.managers.sorted { $0.value.localizedStandardCompare($1.value) == .orderedAscending },
                id: \.key
            ) {
                Text($0.value).tag(UUID?.some($0.key))
            }
        }
        .accessibilityIdentifier("person-field-manager")
    }

    private func field(_ label: String, _ text: Binding<String>, _ server: String, id: String) -> some View {
        WorkTextField(
            label: copy.text(label), text: text, identifier: "person-field-\(id)",
            error: model.write.problem?.fields[server]
        )
    }

    /// A date the record may not have: the switch adds it, the picker chooses it.
    @ViewBuilder
    private func day(_ label: String, _ value: Binding<String?>, _ server: String, id: String) -> some View {
        let isSet = Binding(
            get: { value.wrappedValue != nil },
            set: { value.wrappedValue = $0 ? WorkplaceTime.day(of: Date()) : nil }
        )
        Toggle(copy.text(label), isOn: isSet)
            .accessibilityIdentifier("person-field-\(id)-set")
        if let chosen = value.wrappedValue {
            let date = Binding(
                get: { WorkplaceTime.noon(of: chosen) ?? Date() },
                set: { value.wrappedValue = WorkplaceTime.day(of: $0) }
            )
            WorkDatePicker(
                label: copy.text(label), date: date, language: model.context.language,
                identifier: "person-field-\(id)"
            )
        }
        if let error = model.write.problem?.fields[server] {
            EmployeeNote(text: error)
        }
    }
}
