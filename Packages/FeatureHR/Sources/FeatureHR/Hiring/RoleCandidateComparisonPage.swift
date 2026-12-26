import CoreNetwork
import DesignSystem
import SwiftUI

/// The read-only comparison uses the current server response for each selected application.
struct RoleCandidateComparisonPage: View {
    @Bindable var model: RoleCandidateComparisonModel
    let language: FiveAppLanguage
    @Environment(\.dynamicTypeSize) private var textSize

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        List {
            if let snapshot = model.snapshot.value, model.snapshot.problem == nil {
                overview(snapshot)
                metrics(snapshot)
            } else {
                LiveStateView(model.snapshot, language: language, retry: { await model.load() }, content: { _ in
                    EmptyView()
                })
            }
        }
        .navigationTitle(copy("compare.title"))
        .task { await model.load() }
        .refreshable { await model.load() }
        .onDisappear { Task { await model.retire() } }
        .accessibilityIdentifier("role-candidate-comparison")
    }

    private func name(_ candidate: ComparedRoleCandidate, first: Bool) -> String {
        model.blind ? copy(first ? "compare.candidateA" : "compare.candidateB") : candidate.name
    }

    private func overview(_ snapshot: RoleComparisonSnapshot) -> some View {
        Section {
            Text(snapshot.roleTitle)
                .font(Font.five.headline)
                .accessibilityAddTraits(.isHeader)
            Toggle(copy("compare.blind"), isOn: $model.blind)
                .accessibilityIdentifier("role-compare-blind")
            if model.blind {
                HiringNote(copy("compare.blindHint"))
            }
            Toggle(copy("compare.differences"), isOn: $model.differencesOnly)
                .accessibilityIdentifier("role-compare-differences")
            HiringNote(copy("compare.readOnly"))
        }
    }

    @ViewBuilder
    private func metrics(_ snapshot: RoleComparisonSnapshot) -> some View {
        let fields = snapshot.fields(differencesOnly: model.differencesOnly)
        if fields.isEmpty {
            Section {
                HiringNote(copy("compare.noDifferences"))
                    .accessibilityIdentifier("role-compare-no-differences")
            }
        } else {
            ForEach(fields, id: \.self) { field in
                Section(copy("compare.field.\(field.rawValue)")) {
                    if textSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                            comparisonCell(snapshot.first, first: true, field: field)
                            Divider()
                            comparisonCell(snapshot.second, first: false, field: field)
                        }
                    } else {
                        HStack(alignment: .top, spacing: CGFloat.five.space12) {
                            comparisonCell(snapshot.first, first: true, field: field)
                            Divider()
                            comparisonCell(snapshot.second, first: false, field: field)
                        }
                    }
                }
                .accessibilityIdentifier("role-compare-metric-\(field.rawValue)")
            }
        }
        if !snapshot.payVisible {
            Section { HiringNote(copy("compare.payHeld")) }
        }
    }

    private func comparisonCell(
        _ candidate: ComparedRoleCandidate, first: Bool, field: RoleComparisonSnapshot.Field
    ) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(name(candidate, first: first))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
            Text(value(candidate, field))
                .font(Font.five.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func value(_ candidate: ComparedRoleCandidate, _ field: RoleComparisonSnapshot.Field) -> String {
        let value: String? = switch field {
        case .stage: copy.stage(candidate.stage)
        case .match: candidate.match.map(copy.amount)
        case .expectedSalary: candidate.expectedSalary.map(copy.amount)
        case .notice: candidate.notice
        case .experience: candidate.experience
        case .skills: candidate.skills.joined(separator: " · ").nilIfEmpty
        }
        return value ?? copy("compare.notRecorded")
    }
}
