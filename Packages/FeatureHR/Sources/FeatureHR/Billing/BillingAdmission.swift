import CoreAuth
import Foundation
import Observation

/// One nonresurrecting Billing lease for the current Management workspace. The shell retires it
/// synchronously on scope, authority, space or published feature change. Expiry is checked on use.
@MainActor
@Observable
public final class BillingAdmission {
    public let id = UUID()
    let scope: SessionScope
    private let authorityRevision: Int
    private let permits: @MainActor @Sendable () -> Bool
    public private(set) var isRetired = false
    @ObservationIgnored private var models: [WeakModel] = []

    private struct WeakModel {
        weak var value: BillingModel?
    }

    init(scope: SessionScope, authorityRevision: Int, permits: @escaping @MainActor @Sendable () -> Bool) {
        self.scope = scope
        self.authorityRevision = authorityRevision
        self.permits = permits
    }

    public var isCurrent: Bool {
        !isRetired && permits()
    }

    func matches(scope: SessionScope, authorityRevision: Int) -> Bool {
        self.scope == scope && self.authorityRevision == authorityRevision && isCurrent
    }

    /// Track loaded models, never retain a disappeared page or write into a newly mounted model.
    func follow(_ model: BillingModel) {
        guard isCurrent else {
            model.retireDisplay()
            return
        }
        models.removeAll { $0.value == nil }
        if !models.contains(where: { $0.value === model }) {
            models.append(WeakModel(value: model))
        }
    }

    func retire() {
        isRetired = true
        models.forEach { $0.value?.retireDisplay() }
        models = []
    }
}

/// Owned by the app, not the Company page. A flag-off/space change is an irreversible retirement
/// of the old admission even if an identical account later regains the feature.
@MainActor
public final class BillingAdmissionOwner {
    private var enabled = false
    private var current: BillingAdmission?

    public init() {}

    public func notePublishedFlag(_ enabled: Bool) {
        self.enabled = enabled
        if !enabled { retire() }
    }

    public func admission(
        scope: SessionScope, authorityRevision: Int, permits: @escaping @MainActor @Sendable () -> Bool
    ) -> BillingAdmission? {
        guard enabled, permits() else { return nil }
        if let current, current.matches(scope: scope, authorityRevision: authorityRevision) {
            return current
        }
        retire()
        let next = BillingAdmission(scope: scope, authorityRevision: authorityRevision, permits: permits)
        current = next
        return next
    }

    public func retire() {
        current?.retire()
        current = nil
    }
}
