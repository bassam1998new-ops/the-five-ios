import CoreAuth
import CoreContracts
import Foundation
import Observation

/// Lives only in the currently verified workspace and space, and keeps one original unresolved write accessible.
@MainActor
@Observable
public final class ShiftTemplateStore {
    public let id = UUID()
    private let scope: SessionScope
    private let revision: Int
    private let space: HRSpace
    private var models: [UUID: ShiftTemplateModel] = [:]
    public private(set) var isRetired = false

    public init(scope: SessionScope, authorityRevision: Int, space: HRSpace) {
        self.scope = scope
        revision = authorityRevision
        self.space = space
    }

    public func matches(scope: SessionScope, authorityRevision: Int, space: HRSpace) -> Bool {
        !isRetired && self.scope == scope && revision == authorityRevision && self.space == space
    }

    var waitingShift: UUID? {
        guard !isRetired else { return nil }
        return models.values.first(where: \.waitsForAnswer)?.id
    }

    func model(id: UUID, context: HRFeatureContext) -> ShiftTemplateModel {
        guard context.isCurrent(), !isRetired, scope == context.scope, space == .management,
              context.space == .management,
              context.can(.management(.attendance)), context.has(.attendanceTeam)
        else {
            let retired = ShiftTemplateModel(id: id, context: context)
            retired.retire()
            return retired
        }
        if let existing = models[id], !existing.isRetired {
            existing.bind(context)
            return existing
        }
        let next = ShiftTemplateModel(id: id, context: context) { [weak self] in
            guard let self, !isRetired else { return false }
            return waitingShift == nil || waitingShift == id
        }
        models[id] = next
        return next
    }

    public func retire() {
        isRetired = true
        models.values.forEach { $0.retire() }
        models = [:]
    }
}

@MainActor
public final class ShiftTemplateStoreOwner {
    private var current: ShiftTemplateStore?

    public init() {}

    public func store(
        scope: SessionScope, authorityRevision: Int, space: HRSpace, isCurrent: Bool
    ) -> ShiftTemplateStore {
        guard isCurrent else {
            let stale = ShiftTemplateStore(scope: scope, authorityRevision: authorityRevision, space: space)
            stale.retire()
            return stale
        }
        if let current, current.matches(scope: scope, authorityRevision: authorityRevision, space: space) {
            return current
        }
        retire()
        let next = ShiftTemplateStore(scope: scope, authorityRevision: authorityRevision, space: space)
        current = next
        return next
    }

    public func retire() {
        current?.retire()
        current = nil
    }
}
