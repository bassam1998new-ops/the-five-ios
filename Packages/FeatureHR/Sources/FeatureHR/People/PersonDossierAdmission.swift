import CoreAuth
import CoreNetwork
import Foundation
import Observation

/// Retirement clears only the models that belong to this dossier, never another page's private copy.
@MainActor
protocol PersonDossierRetiring: AnyObject {
    func retireDossier()
}

@MainActor
private struct WeakDossierModel {
    weak var value: (any PersonDossierRetiring)?
}

/// One live Management admission or its exact, positively verified selected record. A retired instance
/// cannot become valid again, even if the same account later receives the same feature or permission.
@MainActor
@Observable
public final class PersonDossierAdmission: PersonDossierRetiring {
    public let id = UUID()
    let employee: UUID?
    private let parent: PersonDossierAdmission?
    private let permits: @MainActor @Sendable (PersonDossierOperation) -> Bool
    public private(set) var isRetired = false
    @ObservationIgnored private var models: [WeakDossierModel] = []

    init(
        employee: UUID? = nil, parent: PersonDossierAdmission? = nil,
        permits: @escaping @MainActor @Sendable (PersonDossierOperation) -> Bool
    ) {
        self.employee = employee
        self.parent = parent
        self.permits = permits
    }

    public var isCurrent: Bool { allows(.record) }

    func allows(_ area: PersonDossierOperation) -> Bool {
        !isRetired && permits(area)
    }

    /// At explicit action boundaries, expire the original owner, not a different requesting snapshot.
    @discardableResult
    func checkCurrent() -> Bool {
        if parent?.checkCurrent() == false || !isCurrent { retireDossier() }
        return !isRetired
    }

    func follow(_ model: any PersonDossierRetiring) {
        guard checkCurrent() else {
            model.retireDossier()
            return
        }
        models.removeAll { $0.value == nil }
        if !models.contains(where: { $0.value === model }) {
            models.append(WeakDossierModel(value: model))
        }
    }

    func selected(_ employee: UUID) -> PersonDossierAdmission {
        let selected = PersonDossierAdmission(employee: employee, parent: self) { area in self.allows(area) }
        follow(selected)
        return selected
    }

    func retireDossier() {
        guard !isRetired else { return }
        isRetired = true
        let retiring = models
        models = []
        retiring.forEach { $0.value?.retireDossier() }
    }
}

/// The shell owns this lease; no page or old record can create new workspace authority.
@MainActor
@Observable
public final class PersonDossierAdmissionOwner {
    private var foreground = false
    private var verified = false
    private struct Entry {
        let scope: SessionScope
        let revision: Int
        let admission: PersonDossierAdmission
    }

    @ObservationIgnored private var core: Entry?

    public init() {}

    public func becameActive() { foreground = true }

    public func verifiedWorkspace() { verified = true }

    public func suspend() {
        verified = false
        retire()
    }

    public func enteredBackground() {
        foreground = false
        retire()
    }

    public func admission(
        scope: SessionScope, revision: Int,
        permits: @escaping @MainActor @Sendable (PersonDossierOperation) -> Bool
    ) -> PersonDossierAdmission? {
        // Expire the existing lease according to ITS own scope, never a stale requester's predicate.
        retireIfInvalid()
        guard foreground, verified, permits(.record) else { return nil }
        if let core, core.scope == scope, core.revision == revision, core.admission.isCurrent {
            return core.admission
        }
        retire()
        let next = PersonDossierAdmission(permits: permits)
        core = Entry(scope: scope, revision: revision, admission: next)
        return next
    }

    public func retireIfInvalid() {
        if let core, !core.admission.checkCurrent() { self.core = nil }
    }

    public func retire() {
        core?.admission.retireDossier()
        core = nil
    }
}
