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
            if model.pages.hasLoaded {
                controls
            }
            results
        }
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .searchable(text: $model.query, prompt: copy("roles.search"))
        .refreshable { await model.reload() }
        .task(id: model.question) { await model.questionChanged() }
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
            FiveButton(copy("roles.new"), systemName: "plus") {
                form = model.form(editing: nil)
            }
            .accessibilityIdentifier("role-new")
            BoardMenuFilter(
                title: copy("roles.filter"), selection: $model.filter, options: RolesModel.Filter.allCases,
                name: { copy("roles.filter.\($0.rawValue)") }, showsTitle: true
            )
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
            if model.list.value != nil {
                if model.rows.isEmpty {
                    HiringNote(copy(model.isFiltered ? "list.noMatch" : "roles.empty"))
                        .accessibilityIdentifier("roles-empty")
                }
                ForEach(model.rows) { role in
                    row(role)
                }
                HiringMore(pages: model.pages, language: language) { await model.loadMore() }
            }
        }
    }

    private func row(_ role: HiringRole) -> some View {
        Button {
            selected = role.id
        } label: {
            FiveRecordRow(
                role.title,
                subtitle: [role.department, role.city].compactMap(\.self).joined(separator: " · ").nilIfEmpty,
                detail: copy.plural("openings", role.vacancies), leading: .symbol("briefcase"), showsChevron: true
            ) {
                FiveStatusBadge(kind: role.status.badge, label: copy.status(role.status))
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("role-row")
    }
}
