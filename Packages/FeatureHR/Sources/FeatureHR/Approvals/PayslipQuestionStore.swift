import CoreAuth
import CoreContracts
import CoreNetwork
import Foundation
import Observation

/// One in-memory store for a verified workspace and its active space. The shell owns its lifetime;
/// no global cache, persistence, or reuse after a scope/authority/space change.
@MainActor
@Observable
public final class PayslipQuestionStore {
    public let id = UUID()
    private let scope: SessionScope
    private let authorityRevision: Int
    private let space: HRSpace
    public private(set) var isRetired = false
    private var models: [UUID: PayslipQuestionModel] = [:]

    public init(scope: SessionScope, authorityRevision: Int, space: HRSpace) {
        self.scope = scope
        self.authorityRevision = authorityRevision
        self.space = space
    }

    public func matches(scope: SessionScope, authorityRevision: Int, space: HRSpace) -> Bool {
        !isRetired && self.scope == scope && self.authorityRevision == authorityRevision && self.space == space
    }

    func model(
        id: UUID, api: LiveAPI, scope: SessionScope, report: @escaping @MainActor (APIProblem) -> Void
    ) -> PayslipQuestionModel {
        // Even a stale view trying to open a detail after its lifetime ends receives no cached data or intent.
        guard !isRetired, self.scope == scope else {
            let retired = PayslipQuestionModel(id: id, api: api, scope: scope, report: report)
            retired.retire()
            return retired
        }
        if let existing = models[id] {
            return existing
        }
        let model = PayslipQuestionModel(id: id, api: api, scope: scope, report: report)
        models[id] = model
        return model
    }

    var activeModels: [PayslipQuestionModel] {
        isRetired ? [] : Array(models.values)
    }

    /// Called synchronously before the previous scope, permission snapshot or space is replaced.
    public func retire() {
        isRetired = true
        models.values.forEach { $0.retire() }
        models = [:]
    }
}

/// Owned by one app model. Makes replacement/retirement a single operation without any static storage.
@MainActor
public final class PayslipQuestionStoreOwner {
    private var current: PayslipQuestionStore?

    public init() {}

    public func store(
        scope: SessionScope, authorityRevision: Int, space: HRSpace, isCurrent: Bool
    ) -> PayslipQuestionStore {
        guard isCurrent else {
            let stale = PayslipQuestionStore(scope: scope, authorityRevision: authorityRevision, space: space)
            stale.retire()
            return stale
        }
        if let current, current.matches(scope: scope, authorityRevision: authorityRevision, space: space) {
            return current
        }
        retire()
        let next = PayslipQuestionStore(scope: scope, authorityRevision: authorityRevision, space: space)
        current = next
        return next
    }

    public func retire() {
        current?.retire()
        current = nil
    }
}
