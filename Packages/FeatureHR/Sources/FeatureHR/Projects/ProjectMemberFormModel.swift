import CoreNetwork
import Foundation
import Observation

/// Putting one person on a project.
@MainActor
@Observable
final class ProjectMemberFormModel: Identifiable {
    let context: HRFeatureContext
    let choices: [(id: UUID, name: String)]
    let write: SafeWrite<NewProjectMember, UUID>
    var employeeID: UUID?
    var role = ""
    private let reload: @MainActor () async -> Void

    init(
        context: HRFeatureContext, project: UUID, choices: [(id: UUID, name: String)],
        reload: @escaping @MainActor () async -> Void
    ) {
        self.context = context
        self.choices = choices
        self.reload = reload
        write = SafeWrite { member, key in
            guard context.isCurrent(),
                  case let .success(detail) = await context.currentWorkAPI.project(context.scope, id: project),
                  context.isCurrent(), detail.project.id == project, detail.canChangeMembers
            else {
                return .failure(APIProblem(.denied))
            }
            return await context.currentWorkAPI.addProjectMember(context.scope, key: key, project: project, member)
        }
        _ = context.onRetirement { [weak self] in self?.write.retire() }
    }

    private var member: NewProjectMember? {
        let text = role.trimmingCharacters(in: .whitespacesAndNewlines)
        guard context.isCurrent(), let employeeID, !isRoleTooLong,
              choices.contains(where: { $0.id == employeeID }) else { return nil }
        return NewProjectMember(employeeID: employeeID, role: text.isEmpty ? nil : text)
    }

    var isRoleTooLong: Bool {
        role.trimmingCharacters(in: .whitespacesAndNewlines).utf16.count > 80
    }

    var canSave: Bool {
        member != nil && !write.isSending
    }

    /// True once the server has the person on the project.
    func save() async -> Bool {
        guard let member else { return false }
        await write.send(member)
        return await finished()
    }

    /// Also reached when an unanswered save is checked again.
    func finished() async -> Bool {
        if case let .refused(problem) = write.phase {
            context.noteWorkProblem(problem)
        }
        if write.isSaved || write.unconfirmedDraft == nil {
            await reload()
        }
        return write.isSaved
    }
}
