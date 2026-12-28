import CoreNetwork
import DesignSystem
import SwiftUI

/// Read-only evidence on the existing task detail/editor. Linked record IDs are not navigation grants.
struct TaskLinksSection: View {
    let model: TaskLinksModel
    let copy: WorkCopy

    var body: some View {
        Section(copy("links.title")) {
            if !model.isCurrent {
                message("links.retired")
            } else if let value = model.value {
                Text(entity(value.entity))
                    .accessibilityIdentifier("task-links-entity")
                if value.people.isEmpty {
                    message("links.noPeople")
                } else {
                    Text(copy("links.people"))
                        .font(Font.five.headline)
                    ForEach(value.people) { person in
                        Text(person.name)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("task-linked-person")
                    }
                }
            } else if model.reading.isLoading {
                ProgressView(FiveLocalization.text("common.loading", language: copy.language))
            } else if let problem = model.reading.problem {
                LiveProblemView(problem: problem, language: copy.language, retry: model.reload)
            } else {
                message("links.unavailable")
            }
        }
    }

    private func entity(_ value: TaskLinkedEntity) -> String {
        switch value {
        case .none: copy("links.none")
        case .unavailable: copy("links.unavailable")
        case let .visible(kind, _): copy("links.kind.\(kind.rawValue)")
        }
    }

    private func message(_ key: String) -> some View {
        Text(copy(key))
            .foregroundStyle(Color.five.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
