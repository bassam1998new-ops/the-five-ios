import CoreNetwork
import DesignSystem
import SwiftUI

/// Search and select two candidates inside a single, currently authorized role.
struct RoleCandidateReviewPage: View {
    @State private var model: RoleCandidateReviewModel
    @State private var comparison: RoleCandidateComparisonModel?
    @State private var showsComparison = false
    let language: FiveAppLanguage

    init(context: HRFeatureContext, roleID: UUID) {
        _model = State(initialValue: RoleCandidateReviewModel(context: context, roleID: roleID))
        language = context.language
    }

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        @Bindable var model = model
        List {
            if let role = model.role.value, model.role.problem == nil {
                Section {
                    Text(role.role.title)
                        .font(Font.five.headline)
                        .accessibilityAddTraits(.isHeader)
                    HiringNote(copy("compare.chooseTwo"))
                    Text(copy.format("compare.selected", copy.number(model.selected.count)))
                        .font(Font.five.secondary)
                        .accessibilityIdentifier("role-compare-selection")
                    FiveButton(copy("compare.review"), isDisabled: !model.canCompare) {
                        comparison = RoleCandidateComparisonModel(
                            context: model.context, roleID: model.roleID, candidateIDs: model.selected
                        )
                        showsComparison = true
                    }
                    .accessibilityIdentifier("role-compare-open")
                    if !model.selected.isEmpty {
                        Button(copy("compare.clear"), action: model.clearSelection)
                            .frame(minHeight: CGFloat.five.minTapTarget)
                            .accessibilityIdentifier("role-compare-clear")
                    }
                }
            }
            if model.role.value == nil || model.role.problem != nil {
                LiveStateView(model.role, language: language, retry: { await model.reload() }, content: { _ in
                    EmptyView()
                })
            } else {
                rows
            }
        }
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .navigationTitle(copy("compare.roleCandidates"))
        .searchable(text: $model.query, prompt: copy("candidates.search"))
        .task(id: model.question) { await model.questionChanged() }
        .refreshable { await model.reload() }
        .navigationDestination(isPresented: $showsComparison) {
            if let comparison { RoleCandidateComparisonPage(model: comparison, language: language) }
        }
        .onChange(of: showsComparison) {
            if !showsComparison { comparison = nil }
        }
        .accessibilityIdentifier("role-candidate-review")
    }

    private var rows: some View {
        Section {
            if model.pages.load.value == nil || model.pages.load.problem != nil {
                LiveStateView(model.pages.load, language: language, retry: { await model.reload() }, content: { _ in
                    EmptyView()
                })
            }
            if let list = model.pages.load.value, model.pages.load.problem == nil {
                if list.rows.isEmpty {
                    HiringNote(copy(model.query.isEmpty ? "compare.noCandidates" : "list.noMatch"))
                        .accessibilityIdentifier("role-compare-empty")
                }
                ForEach(list.rows) { candidate in row(candidate) }
                HiringMore(pages: model.pages, language: language) { await model.loadMore() }
            }
        }
    }

    private func row(_ candidate: RoleReviewCandidate) -> some View {
        let selected = model.selected.contains(candidate.id)
        return Button {
            model.toggle(candidate.id)
        } label: {
            HStack(spacing: CGFloat.five.space12) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Color.five.ink : Color.five.inkSecondary)
                    .accessibilityHidden(true)
                HiringRowText(title: candidate.name, lines: [candidate.title, candidate.company])
            }
            .frame(minHeight: CGFloat.five.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!model.hasCurrentRead || (!selected && model.selected.count == 2))
        .accessibilityValue(copy(selected ? "compare.chosen" : "compare.notChosen"))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("role-compare-candidate")
    }
}
