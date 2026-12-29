import CoreNetwork
import Foundation
import Observation

/// One selected, already visible task. This reader never changes links or reuses a retired selection.
@MainActor
@Observable
final class TaskLinksModel {
    let task: WorkTask
    let reading = LiveLoad<TaskLinkRecord>()
    private(set) var isRetired = false
    private let context: HRFeatureContext
    private let stillSelected: @MainActor () -> Bool
    @ObservationIgnored private var generation = UUID()

    init(context: HRFeatureContext, task: WorkTask, stillSelected: @escaping @MainActor () -> Bool) {
        self.context = context
        self.task = task
        self.stillSelected = stillSelected
        context.onRetirement { [weak self] in self?.retire() }
    }

    var isCurrent: Bool {
        !isRetired && context.has(.tasks) && stillSelected()
    }

    var value: TaskLinkRecord? {
        isCurrent ? reading.value : nil
    }

    func reload() async {
        guard isCurrent else { retire(); return }
        let ticket = UUID()
        generation = ticket
        let access = context.api.workToolsAdmitted { [weak self] in
            guard let self else { return false }
            return isCurrent && generation == ticket
        }
        let problem = await reading.load(fresh: true) {
            let result = await access.taskLinks(context.scope, for: task)
            guard isCurrent, generation == ticket, !Task.isCancelled else {
                if generation == ticket { retire() }
                return .failure(APIProblem(.denied))
            }
            // A changed task is not the selection the person opened. Do not show its links.
            if case let .failure(problem) = result, [.conflict, .notFound].contains(problem.kind) { retire() }
            return result
        }
        if isCurrent { context.noteWorkProblem(problem) }
    }

    func retire() {
        isRetired = true
        generation = UUID()
        reading.retire()
    }
}
