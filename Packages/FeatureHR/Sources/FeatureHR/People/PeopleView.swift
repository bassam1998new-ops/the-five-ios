import CoreNetwork
import DesignSystem
import SwiftUI

public struct PeopleView: View {
    @State private var model: PeopleModel
    @State private var opened: UUID?
    @State private var isAdding = false

    public init(context: HRFeatureContext, dossier: PersonDossierAdmission? = nil) {
        _model = State(initialValue: PeopleModel(context: context, dossier: dossier))
    }

    private var copy: PeopleCopy {
        PeopleCopy(language: model.context.language)
    }

    public var body: some View {
        List {
            addSection
            filterSection
            resultSection
            accessSection
        }
        .searchable(text: $model.query.search, prompt: copy.text("list.search"))
        .task(id: model.query) { await model.queryChanged() }
        .task { await model.loadDepartments() }
        .task { await model.loadOptions() }
        .sheet(isPresented: $isAdding) {
            if let form = model.adding {
                PersonFormSheet(model: form)
            }
        }
        .refreshable {
            await model.load()
            await model.loadDepartments()
            await model.loadOptions()
        }
        .navigationDestination(item: $opened) { id in
            PersonView(model: model.person(id), related: model.person)
        }
    }

    @ViewBuilder
    private var addSection: some View {
        if model.canAdd {
            Section {
                Button {
                    model.beginAdding()
                    isAdding = true
                } label: {
                    Label(copy.text("add.title"), systemImage: "person.badge.plus")
                        .frame(minHeight: CGFloat.five.minTapTarget)
                }
                .accessibilityIdentifier("person-add")
            }
        }
    }

    private var filterSection: some View {
        Section {
            Picker(copy.text("list.status"), selection: $model.query.status) {
                ForEach(PeopleStatusFilter.allCases, id: \.self) { filter in
                    Text(copy.filter(filter)).tag(filter)
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("people-status")
            if !model.departmentChoices.isEmpty {
                Picker(copy.text("list.department"), selection: $model.query.department) {
                    Text(copy.text("list.department.all")).tag(String?.none)
                    ForEach(model.departmentChoices, id: \.self) { Text($0).tag(String?.some($0)) }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("people-department")
            }
        }
    }

    @ViewBuilder
    private var resultSection: some View {
        if let page = model.directory.value {
            Section {
                if let problem = model.directory.problem {
                    EmployeeNote(text: LiveCopy.stale(problem, language: model.context.language))
                        .accessibilityIdentifier("live-stale")
                }
                if page.items.isEmpty {
                    empty
                }
                ForEach(page.items) { person in
                    PersonRow(person: person, copy: copy) { opened = person.id }
                }
            } footer: {
                if !page.items.isEmpty {
                    Text(copy.text("list.count", String(page.items.count), String(page.total)))
                }
            }
            if model.hasMore || model.moreProblem != nil {
                moreSection
            }
        } else {
            Section {
                LiveStateView(
                    model.directory, language: model.context.language, retry: { await model.load() },
                    content: { _ in EmptyView() }
                )
            }
        }
    }

    @ViewBuilder
    private var empty: some View {
        if model.isFiltered {
            EmployeeNote(text: "\(copy.text("list.emptyFiltered")). \(copy.text("list.emptyFilteredHint"))")
                .accessibilityIdentifier("people-empty-filtered")
            Button(copy.text("list.clear")) { model.query = PeopleQuery() }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("people-clear")
        } else {
            EmployeeNote(text: copy.text("list.empty"))
                .accessibilityIdentifier("people-empty")
        }
    }

    private var moreSection: some View {
        Section {
            if let problem = model.moreProblem {
                EmployeeNote(text: problem.message ?? LiveCopy.title(problem, language: model.context.language))
            }
            if model.hasMore {
                Button(copy.text(model.isLoadingMore ? "list.loadingMore" : "list.more")) {
                    Task { await model.loadMore() }
                }
                .disabled(model.isLoadingMore)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("people-more")
            } else {
                Button(LiveCopy.retry(model.context.language)) { Task { await model.load() } }
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("people-reload")
            }
        }
    }

    @ViewBuilder
    private var accessSection: some View {
        if model.context.has(.accessRequests) {
            Section {
                HRAccessRequestsCard(context: model.context)
            }
        }
    }
}

struct PersonRow: View {
    let person: PersonSummary
    let copy: PeopleCopy
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: CGFloat.five.space12) {
                    identity
                    Spacer(minLength: 0)
                    badge
                }
                VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                    identity
                    badge
                }
            }
            .frame(minHeight: CGFloat.five.minTapTarget)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("people-row")
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(person.name)
                .font(Font.five.rowTitle)
                .foregroundStyle(Color.five.ink)
            let detail = [person.title, person.department, person.branch].compactMap(\.self).joined(separator: " · ")
            if !detail.isEmpty {
                Text(detail)
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var badge: some View {
        FiveStatusBadge(kind: PeopleCopy.badge(person.status), label: copy.status(person.status))
    }
}
