#if DEBUG
import CoreAuth
import Foundation
import OpenAPIRuntime

/// Compile and exercise the pinned generated operations using an injected, in-process fixture only.
/// The endpoint cannot address the intended service. No production activation path is present.
/// Responses without employee echoes may be bound ONLY to this disposable synthetic subject.
struct GeneratedEmployeeSelfServiceFixtureAPI: EmployeeSelfServiceAPIProviding {
    struct Binding: Sendable {
        let scope: SessionScope
        let employeeID: UUID?
    }

    private let binding: Binding?
    private let network: NetworkClient
    private let authorization: any SessionAuthorizationProviding
    private let transport: any ClientTransport

    init(
        network: NetworkClient,
        authorization: any SessionAuthorizationProviding,
        transport: any ClientTransport,
        binding: Binding? = nil
    ) {
        self.binding = binding
        self.network = network
        self.authorization = authorization
        self.transport = transport
    }

    func profile(scope: SessionScope, includeEmployeeDetails: Bool) async -> EmployeeReadResult<OwnSelfProfile> {
        guard binding == nil || !includeEmployeeDetails || binding?.employeeID != nil else {
            return .unavailable
        }
        return await read(scope) { client in
            switch try await client.getOwnProfile(.init()) {
            case let .ok(ok):
                try EmployeeSelfServiceProjection.profile(
                    ok.body.json, scope: scope, includeEmployeeDetails: includeEmployeeDetails
                )
            case .unauthorized: .authenticationRequired
            case .forbidden: .denied
            default: .unavailable
            }
        }
    }

    func attendanceMonth(subject: OwnEmployeeSubject, month: String) async -> EmployeeReadResult<OwnAttendanceMonth> {
        guard admitsSubject(subject), EmployeeDateKey.isMonth(month) else { return .unavailable }
        return await read(subject.scope) { client in
            switch try await client.getAttendanceMe(.init(query: .init(month: month))) {
            case let .ok(ok):
                try EmployeeSelfServiceProjection.attendanceMonth(ok.body.json, subject: subject, requestedMonth: month)
            case .unauthorized: .authenticationRequired
            case .forbidden: .denied
            default: .unavailable
            }
        }
    }

    func attendanceDay(subject: OwnEmployeeSubject, date: String) async -> EmployeeReadResult<OwnAttendanceDayDetail> {
        guard admitsSubject(subject), EmployeeDateKey.isDay(date) else { return .unavailable }
        return await read(subject.scope) { client in
            switch try await client.getAttendanceMeDay(.init(query: .init(date: date))) {
            case let .ok(ok):
                try EmployeeSelfServiceProjection.attendanceDay(ok.body.json, subject: subject, requestedDate: date)
            case .unauthorized: .authenticationRequired
            case .forbidden: .denied
            default: .unavailable
            }
        }
    }

    func payslips(subject: OwnEmployeeSubject, year: String) async -> EmployeeReadResult<OwnPayslipWindow> {
        guard admitsSubject(subject), EmployeeDateKey.isYear(year) else { return .unavailable }
        return await read(subject.scope) { client in
            switch try await client.listMyPayslips(.init(query: .init(year: year))) {
            case let .ok(ok):
                try EmployeeSelfServiceProjection.payslips(ok.body.json, subject: subject, requestedYear: year)
            case .unauthorized: .authenticationRequired
            case .forbidden: .denied
            default: .unavailable
            }
        }
    }

    func payslipDetail(subject: OwnEmployeeSubject, id: UUID) async -> EmployeeReadResult<OwnPayslipDetail> {
        guard admitsSubject(subject) else { return .unavailable }
        return await read(subject.scope) { client in
            switch try await client.getMyPayslipDetail(.init(path: .init(id: id.uuidString.lowercased()))) {
            case let .ok(ok):
                try EmployeeSelfServiceProjection.payslipDetail(ok.body.json, subject: subject, requestedID: id)
            case .unauthorized: .authenticationRequired
            case .forbidden: .denied
            default: .unavailable
            }
        }
    }

    func documents(subject: OwnEmployeeSubject) async -> EmployeeReadResult<OwnDocumentWindow> {
        guard admitsSubject(subject) else { return .unavailable }
        return await read(subject.scope) { client in
            // Never use the generic documents list without an exact own employee ID.
            let query = Operations.listDocuments.Input.Query(employeeId: subject.employeeID.uuidString.lowercased())
            switch try await client.listDocuments(.init(query: query)) {
            case let .ok(ok):
                return try EmployeeSelfServiceProjection.documents(ok.body.json, subject: subject)
            case .unauthorized: return .authenticationRequired
            case .forbidden: return .denied
            default: return .unavailable
            }
        }
    }

    private func admitsSubject(_ subject: OwnEmployeeSubject) -> Bool {
        guard let binding else { return true }
        return subject.scope == binding.scope && subject.employeeID == binding.employeeID
    }

    private func read<Value: Equatable & Sendable>(
        _ scope: SessionScope,
        operation: (Client) async throws -> EmployeeReadResult<Value>
    ) async -> EmployeeReadResult<Value> {
        guard binding == nil || binding?.scope == scope,
              [scope.userID, scope.sessionID, scope.organizationID, scope.personID].allSatisfy({
                  $0.hasPrefix("sample-")
              }),
              let serverURL = URL(string: "https://employee-self-service.example.invalid"),
              await authorization.prepareRead(for: scope)
        else { return .authenticationRequired }
        do {
            let client = network.generatedScopedClient(
                serverURL: serverURL, scope: scope, authorization: authorization, transport: transport
            )
            let value = try await operation(client)
            guard await authorization.isCurrent(scope), !Task.isCancelled else { return .authenticationRequired }
            return value
        } catch {
            let sessionError = (error as? SessionError) ?? ((error as? ClientError)?.underlyingError as? SessionError)
            if sessionError == .forbidden {
                return .denied
            }
            if sessionError == .signedOut || sessionError == .staleSession {
                return .authenticationRequired
            }
            return .unavailable
        }
    }
}
#endif
