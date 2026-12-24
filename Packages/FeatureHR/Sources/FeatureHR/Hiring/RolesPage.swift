import CoreNetwork
import DesignSystem
import SwiftUI

struct RolesPage: View {
    private let language: FiveAppLanguage
    @State private var model: RolesModel
    @State private var selected: UUID?
    @State private var form: RoleFormModel?

    init(context: HRFeatureContext) {
        language = context.language
        _model = State(initialValue: RolesModel(context: context))
    }

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        List {
            if model.list.value != nil {
                controls
            }
            results
        }
        .searchable(text: $model.query, prompt: copy("roles.search"))
        .refreshable { await model.reload() }
        .task { await model.reload() }
        .navigationDestination(item: $selected) { id in
            RoleDetailView(model: model, id: id, language: language)
        }
        .sheet(isPresented: Binding(get: { form != nil }, set: {
            if !$0 {
                form = nil
            }
        })) {
            if let form {
                RoleFormView(form: form, language: language) { self.form = nil }
            }
        }
        .accessibilityIdentifier("hiring-roles")
    }

    private var controls: some View {
        Section {
            Button(copy("roles.new")) {
                form = model.form(editing: nil)
            }
            .frame(minHeight: CGFloat.five.minTapTarget)
            .accessibilityIdentifier("role-new")
            Picker(copy("roles.filter"), selection: $model.filter) {
                ForEach(RolesModel.Filter.allCases, id: \.self) { filter in
                    Text(copy("roles.filter.\(filter.rawValue)")).tag(filter)
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("role-filter")
        }
    }

    private var results: some View {
        Section {
            if model.list.value == nil || model.list.problem != nil {
                LiveStateView(model.list, language: language, retry: { await model.reload() }, content: { _ in
                    EmptyView()
                })
            }
            if let list = model.list.value {
                if model.rows.isEmpty {
                    HiringNote(copy(list.roles.isEmpty ? "roles.empty" : "list.noMatch"))
                        .accessibilityIdentifier("roles-empty")
                }
                ForEach(model.rows) { role in
                    row(role)
                }
                if list.total > list.roles.count {
                    HiringNote(copy.format(
                        "list.partial", copy.number(list.roles.count), copy.number(list.total)
                    ))
                }
            }
        }
    }

    private func row(_ role: HiringRole) -> some View {
        Button {
            selected = role.id
        } label: {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                HiringRowText(title: role.title, lines: [
                    [role.department, role.city].compactMap(\.self).joined(separator: " · "),
                    copy.plural("openings", role.vacancies),
                ].map { $0.isEmpty ? nil : $0 })
                FiveStatusBadge(kind: role.status.badge, label: copy.status(role.status))
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("role-row")
    }
}
