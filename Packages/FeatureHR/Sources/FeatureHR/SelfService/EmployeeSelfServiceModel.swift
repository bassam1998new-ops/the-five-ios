import CoreAuth
import CoreNetwork
import Foundation
import Observation

public enum EmployeeDomainReadGrant: Equatable, Sendable {
    case unknown
    case denied
    case granted
}

public enum EmployeeProfileReadGrant: Equatable, Sendable {
    case unknown
    case denied
    case accountOnly
    case employeeDetails
}

public struct EmployeeSelfServiceGrants: Equatable, Sendable {
    public let attendance: EmployeeDomainReadGrant
    public let payslips: EmployeeDomainReadGrant
    public let documents: EmployeeDomainReadGrant
    public let profile: EmployeeProfileReadGrant

    public init(
        attendance: EmployeeDomainReadGrant, payslips: EmployeeDomainReadGrant,
        documents: EmployeeDomainReadGrant, profile: EmployeeProfileReadGrant
    ) {
        self.attendance = attendance
        self.payslips = payslips
        self.documents = documents
        self.profile = profile
    }

    public static let unknown = Self(attendance: .unknown, payslips: .unknown, documents: .unknown, profile: .unknown)
}

/// The shell passes independent authoritative grants and the verified own employee ID.
/// No route, label, person ID, or role supplies a personal employee identity.
@MainActor
@Observable
public final class EmployeeSelfServiceModel {
    public private(set) var attendance: EmployeeReadState<OwnAttendanceMonth> = .idle
    public private(set) var attendanceDay: EmployeeReadState<OwnAttendanceDayDetail> = .idle
    public private(set) var payslips: EmployeeReadState<OwnPayslipWindow> = .idle
    public private(set) var payslipDetail: EmployeeReadState<OwnPayslipDetail> = .idle
    public private(set) var documents: EmployeeReadState<OwnDocumentWindow> = .idle
    public private(set) var profile: EmployeeReadState<OwnSelfProfile> = .idle
    public private(set) var accessRevision = UUID()

    private enum Read: Hashable {
        case attendance, attendanceDay, payslips, payslipDetail, documents, profile
    }

    private var scope: SessionScope?
    private var ownEmployeeID: UUID?
    private var grants = EmployeeSelfServiceGrants.unknown
    private var tickets: [Read: UUID] = [:]
    private let api: any EmployeeSelfServiceAPIProviding
    private let authorization: any SessionAuthorizationProviding
    private let onAuthorityConflict: @MainActor () -> Void

    public init(
        api: any EmployeeSelfServiceAPIProviding,
        authorization: any SessionAuthorizationProviding,
        onAuthorityConflict: @escaping @MainActor () -> Void = {}
    ) {
        self.api = api
        self.authorization = authorization
        self.onAuthorityConflict = onAuthorityConflict
    }

    public func setAccess(
        scope: SessionScope?, ownEmployeeID: UUID? = nil, grants: EmployeeSelfServiceGrants = .unknown
    ) {
        let subject = scope == nil ? nil : ownEmployeeID
        let grants = scope == nil ? .unknown : grants
        guard self.scope != scope || self.ownEmployeeID != subject || self.grants != grants else { return }
        self.scope = scope
        self.ownEmployeeID = subject
        self.grants = grants
        clearResults()
        accessRevision = UUID()
    }

    public func retire() {
        setAccess(scope: nil)
    }

    private struct ReadFence {
        let scope: SessionScope
        let subject: OwnEmployeeSubject?
        let revision: UUID
        let operation: Read
        let ticket: UUID
    }

    private func read<Value: Equatable & Sendable>(
        _ operation: Read,
        admission: (grant: EmployeeDomainReadGrant, needsEmployee: Bool),
        set: @MainActor (EmployeeReadState<Value>) -> Void,
        request: @MainActor (SessionScope, OwnEmployeeSubject?) async -> EmployeeReadResult<Value>,
        validate: @MainActor (Value, SessionScope, OwnEmployeeSubject?) -> EmployeeReadState<Value>
    ) async {
        guard let fence = beginRead(operation, admission: admission, set: set) else { return }
        let admitted = await authorization.prepareRead(for: fence.scope)
        guard await verify(fence), isActive(fence) else { return }
        guard admitted, !Task.isCancelled else {
            set(.unavailable)
            return
        }
        let result = await request(fence.scope, fence.subject)
        guard await verify(fence), isActive(fence) else { return }
        guard !Task.isCancelled else {
            set(.unavailable)
            return
        }
        switch result {
        case let .success(value):
            set(validate(value, fence.scope, fence.subject))
        case .denied:
            failClosed()
            set(.denied)
            onAuthorityConflict()
        case .authenticationRequired:
            failClosed()
            set(.unavailable)
            onAuthorityConflict()
        case .unavailable:
            set(.unavailable)
        }
    }

    private func beginRead<Value: Equatable & Sendable>(
        _ operation: Read,
        admission: (grant: EmployeeDomainReadGrant, needsEmployee: Bool),
        set: @MainActor (EmployeeReadState<Value>) -> Void
    ) -> ReadFence? {
        let ticket = UUID()
        tickets[operation] = ticket
        guard let scope else {
            set(.idle)
            return nil
        }
        switch admission.grant {
        case .unknown:
            set(.unavailable)
            return nil
        case .denied:
            set(.denied)
            return nil
        case .granted:
            break
        }
        let subject = ownEmployeeID.map { OwnEmployeeSubject(scope: scope, employeeID: $0) }
        guard !admission.needsEmployee || subject != nil else {
            set(.unavailable)
            return nil
        }
        set(.loading)
        return ReadFence(scope: scope, subject: subject, revision: accessRevision, operation: operation, ticket: ticket)
    }

    private func verify(_ fence: ReadFence) async -> Bool {
        let current = await authorization.isCurrent(fence.scope)
        guard isActive(fence) else { return false }
        guard current else {
            retire()
            onAuthorityConflict()
            return false
        }
        return true
    }

    private func isActive(_ fence: ReadFence) -> Bool {
        scope == fence.scope && accessRevision == fence.revision && tickets[fence.operation] == fence.ticket
    }

    private func clearResults() {
        tickets.removeAll()
        attendance = .idle
        attendanceDay = .idle
        payslips = .idle
        payslipDetail = .idle
        documents = .idle
        profile = .idle
    }

    /// A refusal invalidates every old personal read before orchestration re-admits authority.
    private func failClosed() {
        grants = .unknown
        ownEmployeeID = nil
        clearResults()
    }
}

public extension EmployeeSelfServiceModel {
    func loadAttendance(month: String) async {
        tickets[.attendanceDay] = nil
        attendanceDay = .idle
        guard EmployeeDateKey.isMonth(month) else {
            tickets[.attendance] = nil
            attendance = .unavailable
            return
        }
        await read(
            .attendance, admission: (grants.attendance, true),
            set: { attendance = $0 },
            request: { _, subject in
                guard let subject else { return .unavailable }
                return await api.attendanceMonth(subject: subject, month: month)
            },
            validate: { value, _, subject in
                guard value.subject == subject, value.month == month,
                      EmployeeSelfServiceValidation.attendance(value)
                else { return .unavailable }
                return EmployeeSelfServiceValidation.listState(value, count: value.days.count, coverage: value.coverage)
            }
        )
    }

    /// A day is opened only from the current authorized month, not an arbitrary path or deep link.
    func loadAttendanceDay(date: String) async {
        guard case let .content(window) = attendance,
              window.days.contains(where: { $0.date == date })
        else {
            tickets[.attendanceDay] = nil
            attendanceDay = .unavailable
            return
        }
        await read(
            .attendanceDay, admission: (grants.attendance, true),
            set: { attendanceDay = $0 },
            request: { _, subject in
                guard let subject else { return .unavailable }
                return await api.attendanceDay(subject: subject, date: date)
            },
            validate: { value, _, subject in
                guard value.subject == subject, value.day.date == date,
                      EmployeeSelfServiceValidation.dayDetail(value)
                else { return .unavailable }
                return .content(value)
            }
        )
    }

    func loadPayslips(year: String) async {
        tickets[.payslipDetail] = nil
        payslipDetail = .idle
        guard EmployeeDateKey.isYear(year) else {
            tickets[.payslips] = nil
            payslips = .unavailable
            return
        }
        await read(
            .payslips, admission: (grants.payslips, true),
            set: { payslips = $0 },
            request: { _, subject in
                guard let subject else { return .unavailable }
                return await api.payslips(subject: subject, year: year)
            },
            validate: { value, _, subject in
                guard value.subject == subject, value.year == year,
                      EmployeeSelfServiceValidation.payslips(value)
                else { return .unavailable }
                return EmployeeSelfServiceValidation.listState(
                    value,
                    count: value.items.count,
                    coverage: value.coverage
                )
            }
        )
    }

    func loadPayslipDetail(id: UUID) async {
        guard case let .content(window) = payslips,
              let selected = window.items.first(where: { $0.id == id })
        else {
            tickets[.payslipDetail] = nil
            payslipDetail = .unavailable
            return
        }
        await read(
            .payslipDetail, admission: (grants.payslips, true),
            set: { payslipDetail = $0 },
            request: { _, subject in
                guard let subject else { return .unavailable }
                return await api.payslipDetail(subject: subject, id: id)
            },
            validate: { value, _, subject in
                guard value.subject == subject,
                      EmployeeSelfServiceValidation.detail(value, matches: selected)
                else { return .unavailable }
                return .content(value)
            }
        )
    }

    func loadDocuments() async {
        await read(
            .documents, admission: (grants.documents, true),
            set: { documents = $0 },
            request: { _, subject in
                guard let subject else { return .unavailable }
                return await api.documents(subject: subject)
            },
            validate: { value, _, subject in
                guard value.subject == subject, EmployeeSelfServiceValidation.documents(value) else {
                    return .unavailable
                }
                return EmployeeSelfServiceValidation.listState(
                    value,
                    count: value.items.count,
                    coverage: value.coverage
                )
            }
        )
    }

    /// The contract has no separate document detail read. Only expose an exact received metadata row.
    func document(id: UUID) -> OwnDocumentValue? {
        guard case .granted = grants.documents, case let .content(window) = documents else { return nil }
        return window.items.first { $0.id == id && $0.employeeID == ownEmployeeID }
    }

    func loadProfile() async {
        let includeEmployeeDetails = grants.profile == .employeeDetails
        let grant: EmployeeDomainReadGrant = switch grants.profile {
        case .unknown: .unknown
        case .denied: .denied
        case .accountOnly, .employeeDetails: .granted
        }
        await read(
            .profile, admission: (grant, includeEmployeeDetails),
            set: { profile = $0 },
            request: { scope, _ in
                await api.profile(scope: scope, includeEmployeeDetails: includeEmployeeDetails)
            },
            validate: { value, scope, _ in
                guard value.scope == scope, includeEmployeeDetails || value.employmentDetails == nil else {
                    return .unavailable
                }
                return .content(value)
            }
        )
    }
}
