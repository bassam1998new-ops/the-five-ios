import CoreAuth
import Foundation
import OpenAPIRuntime
import OpenAPIURLSession

public protocol EmployeeReadAPIProviding: Sendable {
    func ownHomeIdentity(scope: SessionScope) async -> EmployeeReadResult<OwnHomeIdentity>

    func ownLeave(
        scope: SessionScope,
        employeeID: String,
        status: OwnLeaveStatusFilter
    ) async -> EmployeeReadResult<OwnLeaveWindow>
}

/// Scope-bound generated operations only. Session middleware owns bearer, retry and fencing.
public struct EmployeeReadAPI: EmployeeReadAPIProviding {
    private let serverURL: URL
    private let network: NetworkClient
    private let authorization: any SessionAuthorizationProviding
    private let transport: any ClientTransport

    public init(
        serverURL: URL,
        network: NetworkClient,
        authorization: any SessionAuthorizationProviding
    ) {
        self.init(
            serverURL: serverURL,
            network: network,
            authorization: authorization,
            transport: URLSessionTransport()
        )
    }

    init(
        serverURL: URL,
        network: NetworkClient,
        authorization: any SessionAuthorizationProviding,
        transport: any ClientTransport
    ) {
        self.serverURL = serverURL
        self.network = network
        self.authorization = authorization
        self.transport = transport
    }

    public func ownHomeIdentity(scope: SessionScope) async -> EmployeeReadResult<OwnHomeIdentity> {
        guard await authorization.prepareRead(for: scope) else { return .authenticationRequired }
        do {
            let response = try await client(scope).getOwnProfile(.init())
            guard await authorization.isCurrent(scope) else { return .authenticationRequired }
            switch response {
            case let .ok(ok):
                return try EmployeeReadProjection.identity(ok.body.json, scope: scope)
            case .unauthorized:
                return .authenticationRequired
            case .forbidden:
                return .denied
            default:
                return .unavailable
            }
        } catch {
            return failure(error)
        }
    }

    public func ownLeave(
        scope: SessionScope,
        employeeID: String,
        status: OwnLeaveStatusFilter
    ) async -> EmployeeReadResult<OwnLeaveWindow> {
        guard await authorization.isCurrent(scope) else { return .authenticationRequired }
        // Held: this contract cannot certify completeness, strict source values, or subject identity.
        // No live call is made until the reviewed replacement contract is available.
        return .unavailable
    }

    #if DEBUG
    /// Explicit test seam for a synthetic transport, not a production activation path.
    func ownLeaveCandidate(
        scope: SessionScope,
        employeeID: String,
        status: OwnLeaveStatusFilter
    ) async -> EmployeeReadResult<OwnLeaveWindow> {
        guard UUID(uuidString: employeeID) != nil else { return .unavailable }
        guard await authorization.prepareRead(for: scope) else { return .authenticationRequired }
        do {
            let response = try await client(scope).listLeaveRequests(Self.leaveInput(status))
            guard await authorization.isCurrent(scope) else { return .authenticationRequired }
            switch response {
            case let .ok(ok):
                return try EmployeeReadProjection.leave(ok.body.json, employeeID: employeeID)
            case .unauthorized:
                return .authenticationRequired
            case .forbidden:
                return .denied
            default:
                return .unavailable
            }
        } catch {
            return failure(error)
        }
    }

    #endif

    private func client(_ scope: SessionScope) -> Client {
        network.generatedScopedClient(
            serverURL: serverURL, scope: scope, authorization: authorization, transport: transport
        )
    }

    static func leaveInput(_ status: OwnLeaveStatusFilter) -> Operations.listLeaveRequests.Input {
        switch status {
        case .all: .init(query: .init(scope: .me, status: .all))
        case .pending: .init(query: .init(scope: .me, status: .pending))
        case .approved: .init(query: .init(scope: .me, status: .approved))
        case .rejected: .init(query: .init(scope: .me, status: .rejected))
        case .cancelled: .init(query: .init(scope: .me, status: .cancelled))
        }
    }

    private func failure<Value: Equatable & Sendable>(_ error: any Error) -> EmployeeReadResult<Value> {
        let sessionError = (error as? SessionError) ?? ((error as? ClientError)?.underlyingError as? SessionError)
        guard let sessionError else { return .unavailable }
        switch sessionError {
        case .signedOut, .staleSession, .needsMFA, .needsTerms:
            return .authenticationRequired
        case .forbidden:
            return .denied
        default:
            return .unavailable
        }
    }
}

enum EmployeeReadProjection {
    static func identity(
        _ payload: Components.Schemas.ProfileResponse,
        scope: SessionScope
    ) -> EmployeeReadResult<OwnHomeIdentity> {
        let profile = payload.data
        guard payload.ok, profile.userId == scope.userID,
              profile.orgId == scope.organizationID, profile.personId == scope.personID
        else {
            return .unavailable
        }
        return .success(
            OwnHomeIdentity(
                userID: scope.userID,
                organizationID: scope.organizationID,
                personID: scope.personID,
                displayName: profile.fullName,
                roleLabel: profile.role,
                jobTitle: profile.jobTitle
            )
        )
    }

    static func leave(
        _ payload: Components.Schemas.LeaveRequestsResponse,
        employeeID: String
    ) -> EmployeeReadResult<OwnLeaveWindow> {
        guard payload.ok, let subject = UUID(uuidString: employeeID) else { return .unavailable }
        var rows: [OwnLeaveRequest] = []
        var visited = Set<UUID>()
        for item in payload.data.items {
            guard let id = UUID(uuidString: String(describing: item.id)),
                  let employee = UUID(uuidString: String(describing: item.employeeId)),
                  employee == subject,
                  let typeID = UUID(uuidString: String(describing: item.leaveTypeId)),
                  visited.insert(id).inserted,
                  validDate(item.startDate), validDate(item.endDate),
                  item.startDate <= item.endDate,
                  !item.status.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                // Fail the entire response on a subject mismatch or invalid row.
                return .unavailable
            }
            rows.append(
                OwnLeaveRequest(
                    id: id.uuidString.lowercased(),
                    employeeID: subject.uuidString.lowercased(),
                    leaveTypeID: typeID.uuidString.lowercased(),
                    leaveTypeName: item.leaveTypeName,
                    startDate: item.startDate,
                    endDate: item.endDate,
                    status: item.status,
                    workdays: .unavailable,
                    reason: item.reason,
                    decisionNote: item.decisionNote
                )
            )
        }
        // The pinned contract does not certify complete history or source numeric truth.
        return .success(OwnLeaveWindow(requests: rows, coverage: .limited))
    }

    private static func validDate(_ value: String) -> Bool {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .gmt
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        guard let parsed = formatter.date(from: value) else { return false }
        return formatter.string(from: parsed) == value
    }
}
