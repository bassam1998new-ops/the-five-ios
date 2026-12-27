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
    private let permits: @MainActor @Sendable (PersonDossierOperation) -> Bool
    public private(set) var isRetired = false
    @ObservationIgnored private var models: [WeakDossierModel] = []

    init(employee: UUID? = nil, permits: @escaping @MainActor @Sendable (PersonDossierOperation) -> Bool) {
        self.employee = employee
        self.permits = permits
    }

    public var isCurrent: Bool { allows(.record) }

    func allows(_ area: PersonDossierOperation) -> Bool {
        !isRetired && permits(area)
    }

    func follow(_ model: any PersonDossierRetiring) {
        guard isCurrent else {
            model.retireDossier()
            return
        }
        models.removeAll { $0.value == nil }
        if !models.contains(where: { $0.value === model }) {
            models.append(WeakDossierModel(value: model))
        }
    }

    func selected(_ employee: UUID) -> PersonDossierAdmission {
        let selected = PersonDossierAdmission(employee: employee) { area in self.allows(area) }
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
        guard foreground, verified, permits(.record) else { return nil }
        if let core, core.scope == scope, core.revision == revision, core.admission.isCurrent {
            return core.admission
        }
        retire()
        let next = PersonDossierAdmission(permits: permits)
        core = Entry(scope: scope, revision: revision, admission: next)
        return next
    }

    public func retire() {
        core?.admission.retireDossier()
        core = nil
    }
}
