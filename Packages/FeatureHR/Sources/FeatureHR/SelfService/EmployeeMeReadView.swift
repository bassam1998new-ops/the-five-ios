import CoreNetwork
import DesignSystem
import SwiftUI

/// Account-only grants expose only account identity, including the limited Work Space variant.
public struct EmployeeMeReadView: View {
    private let model: EmployeeSelfServiceModel
    private let copy: EmployeeSelfServiceCopy

    public init(model: EmployeeSelfServiceModel, language: FiveAppLanguage) {
        self.model = model
        copy = EmployeeSelfServiceCopy(language: language)
    }

    public var body: some View {
        List {
            if case let .content(profile) = model.profile {
                Section(copy.text("employee.profile.account")) {
                    VStack(alignment: .leading, spacing: 8) {
                        Image(systemName: "person.crop.circle")
                            .font(.system(size: 40))
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text(copy.optional(profile.name)).font(.title2.weight(.semibold))
                        if let email = profile.email {
                            Text(email).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("employee-self-profile-identity")
                    if let role = profile.roleLabel {
                        EmployeeReadField(label: copy.text("employee.profile.role"), value: role)
                    }
                }
                if let employment = profile.employmentDetails {
                    Section(copy.text("employee.profile.employment")) {
                        EmployeeReadField(
                            label: copy.text("employee.profile.title"),
                            value: copy.optional(employment.jobTitle)
                        )
                        EmployeeReadField(
                            label: copy.text("employee.profile.department"),
                            value: copy.optional(employment.department)
                        )
                        EmployeeReadField(
                            label: copy.text("employee.profile.phone"),
                            value: copy.optional(employment.phone)
                        )
                    }
                    Section(copy.text("employee.profile.emergency")) {
                        EmployeeReadField(
                            label: copy.text("employee.profile.contactName"),
                            value: copy.optional(employment.emergencyName)
                        )
                        EmployeeReadField(
                            label: copy.text("employee.profile.phone"),
                            value: copy.optional(employment.emergencyPhone)
                        )
                    }
                }
            } else {
                EmployeeReadStatusRow(state: model.profile, copy: copy, retry: reload)
            }
        }
        .navigationTitle(copy.text("employee.profile.me"))
        .employeeReadPresentation(language: copy.language)
        .task(id: model.accessRevision) { await reload() }
        .refreshable { await reload() }
    }

    private func reload() async {
        await model.loadProfile()
    }
}
