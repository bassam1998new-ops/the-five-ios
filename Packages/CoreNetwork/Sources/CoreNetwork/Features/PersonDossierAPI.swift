import CoreAuth
import Foundation

/// The independently admitted parts of one selected People record.
public enum PersonDossierOperation: Sendable, Equatable {
    case record, leave, documents, upload
}

/// A narrow copy of the existing generated operations, bound to one employee and the current local
/// admission. The normal session owner and server authority remain authoritative.
public struct PersonDossierAccess: Sendable {
    let api: LiveAPI
    let scope: SessionScope
    let employee: UUID
    let permits: @MainActor @Sendable (PersonDossierOperation) -> Bool

    private func admitted(_ area: PersonDossierOperation) -> LiveAPI {
        api.locallyAdmitted { permits(area) }
    }

    public func person() async -> Result<PersonRecord, APIProblem> {
        await admitted(.record).person(scope, id: employee)
    }

    public func signIn() async -> Result<PersonSignIn, APIProblem> {
        await admitted(.record).personSignIn(scope, id: employee)
    }

    public func invite(_ delivery: InviteDelivery) async -> Result<PersonInvite, APIProblem> {
        await admitted(.record).invitePerson(scope, id: employee, delivery)
    }

    public func changeSignIn(_ change: PersonAccessChange, key: UUID) async -> Result<PersonAccessChange, APIProblem> {
        await admitted(.record).changePersonAccess(scope, key: key, id: employee, change)
    }

    public func leaveHistory(offset: Int) async -> Result<LeaveHistory, APIProblem> {
        await admitted(.leave).employeeLeaveHistory(scope, employee: employee, offset: offset)
    }

    public func leaveBalances(year: Int) async -> Result<TeamLeaveBalances, APIProblem> {
        await admitted(.leave).teamLeaveBalances(scope, year: year)
    }

    public func documents() async -> Result<[EmployeeDocument], APIProblem> {
        await admitted(.documents).documents(scope, employeeID: employee)
    }

    public func download(
        _ id: UUID, stillListed: @escaping @MainActor @Sendable () -> Bool
    ) async -> Result<DocumentFile, APIProblem> {
        await api.locallyAdmitted { permits(.documents) && stillListed() }.downloadedDocument(scope, id: id)
    }

    public func upload(_ file: DocumentFile) async -> Result<String, APIProblem> {
        // The guarded transport also fences the separate signed-storage PUT after a held sign answer.
        await admitted(.upload).uploadDocumentFile(scope, file, managedFor: employee)
    }

    public func register(_ document: DocumentRegistration, key: UUID) async -> Result<UUID, APIProblem> {
        guard document.employeeID == employee else { return .failure(APIProblem(.denied)) }
        // Keep an actual, already admitted server receipt, and never send/retry after retirement.
        return await admitted(.upload).registerDocument(scope, key: key, document)
    }
}

public extension LiveAPI {
    func personDossier(
        _ scope: SessionScope, employee: UUID,
        whileAdmitted permits: @escaping @MainActor @Sendable (PersonDossierOperation) -> Bool
    ) -> PersonDossierAccess {
        PersonDossierAccess(api: self, scope: scope, employee: employee, permits: permits)
    }
}
