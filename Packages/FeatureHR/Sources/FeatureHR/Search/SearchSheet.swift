import CoreNetwork
import DesignSystem
import SwiftUI

struct SearchSheet: View {
    @State private var model: SearchModel
    @State private var people: PeopleModel
    private let dossier: PersonDossierAdmission?
    @State private var opened: UUID?
    @State private var attempt = 0
    @Environment(\.dismiss) private var dismiss

    init(context: HRFeatureContext, dossier: PersonDossierAdmission?) {
        self.dossier = dossier
        _model = State(initialValue: SearchModel(context: context))
        _people = State(initialValue: PeopleModel(context: context, dossier: dossier))
    }

    private var copy: SearchCopy {
        SearchCopy(language: model.context.language)
    }

    var body: some View {
        NavigationStack {
            List {
                content
            }
            .searchable(text: $model.text, prompt: copy.text("prompt"))
            .autocorrectionDisabled()
            .task(id: "\(model.question) \(attempt)") { await model.search() }
            .navigationTitle(copy.text("title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy.text("close")) { dismiss() }
                        .accessibilityIdentifier("search-close")
                }
            }
            .navigationDestination(item: $opened) { id in
                if dossier?.isCurrent == true {
                    PersonView(model: people.person(id), related: people.person, linksToPages: false)
                } else {
                    LiveProblemView(problem: APIProblem(.denied), language: model.context.language, retry: {})
                }
            }
        }
        .environment(\.layoutDirection, model.context.language.layoutDirection)
    }

    @ViewBuilder
    private var content: some View {
        if model.question.utf16.count > 100 {
            EmployeeNote(text: copy.text("tooLong"))
        } else if !model.isReady {
            EmployeeNote(text: "\(copy.text("hint")) \(copy.text("scope"))")
                .accessibilityIdentifier("search-hint")
        } else if !model.hasAnswer {
            ProgressView(copy.text("searching"))
        } else if let problem = model.results.problem {
            LiveProblemView(problem: problem, language: model.context.language) { attempt += 1 }
        } else if model.groups.isEmpty {
            EmployeeNote(text: copy.text("empty"))
                .accessibilityIdentifier("search-empty")
        } else {
            ForEach(model.groups, id: \.kind) { group in
                Section(copy.text("kind.\(group.kind.rawValue)")) {
                    ForEach(group.hits) { hit in
                        row(hit)
                    }
                }
            }
        }
    }

    private func row(_ hit: SearchHit) -> some View {
        Button {
            open(hit)
        } label: {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(hit.title)
                    .font(Font.five.rowTitle)
                    .foregroundStyle(Color.five.ink)
                if let subtitle = hit.subtitle {
                    Text(subtitle)
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(copy.text(hit.kind == .people ? "opensRecord" : "opensPage"))
        .accessibilityIdentifier("search-result-\(hit.kind.rawValue)")
    }

    /// A person's record opens here. Other kinds have no record page yet, so their list page opens.
    private func open(_ hit: SearchHit) {
        guard let destination = SearchModel.destination(for: hit.kind, context: model.context) else { return }
        if hit.kind == .people {
            guard dossier?.isCurrent == true else { return }
            opened = hit.id
        } else {
            dismiss()
            model.context.open(destination)
        }
    }
}
