import CoreAuth
import Foundation
import Observation

/// The exact current workspace's PDF feature, not permission to read an employee record. A
/// route-level canonical refusal persists even if the next configuration still claims it is on.
@MainActor
@Observable
public final class PayslipPDFAvailability {
    private struct Identity: Equatable {
        let scope: SessionScope
        let employeeID: UUID?
        let authorityRevision: Int
    }

    private final class Observer {
        weak var model: PayslipsModel?
        init(_ model: PayslipsModel) { self.model = model }
    }

    private var identity: Identity?
    private var flag = false
    private var contradicted = false
    @ObservationIgnored private var observers: [Observer] = []

    public init() {}

    public func publish(scope: SessionScope, employeeID: UUID?, authorityRevision: Int, flag: Bool) {
        let next = Identity(scope: scope, employeeID: employeeID, authorityRevision: authorityRevision)
        if identity != next {
            retire()
            identity = next
        }
        if !flag || employeeID == nil {
            self.flag = false
            contradicted = false
            closeCopies()
        } else {
            self.flag = true
        }
    }

    public func admits(scope: SessionScope, employeeID: UUID?) -> Bool {
        employeeID != nil && identity?.scope == scope && identity?.employeeID == employeeID && flag && !contradicted
    }

    @discardableResult
    public func refuse(scope: SessionScope, employeeID: UUID?) -> Bool {
        guard admits(scope: scope, employeeID: employeeID) else { return false }
        contradicted = true
        closeCopies()
        return true
    }

    func follow(_ model: PayslipsModel) {
        observers.removeAll { $0.model == nil }
        observers.append(Observer(model))
        if !admits(scope: model.context.scope, employeeID: model.context.employeeID) { model.removePDF() }
    }

    public func retire() {
        identity = nil
        flag = false
        contradicted = false
        closeCopies()
        observers = []
    }

    private func closeCopies() {
        observers.removeAll { $0.model == nil }
        for observer in observers { observer.model?.removePDF() }
    }
}
