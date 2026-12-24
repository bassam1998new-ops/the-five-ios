import CoreAuth
import CoreNetwork
import Foundation
import Observation

public enum EmployeeReadState<Value: Equatable & Sendable>: Equatable, Sendable {
    case idle
    case loading
    case content(Value)
    case empty
    case denied
    case unavailable
}

public enum HomeIdentityGrant: Equatable, Sendable {
    case unknown
    case denied
    case granted
}

public enum OwnLeaveGrant: Equatable, Sendable {
    case unknown
    case denied
    /// Employee ID must come from a positively verified typed authority; person ID is not employee ID.
    case granted(employeeID: String)
}

public struct EmployeeReadGrants: Equatable, Sendable {
    public let home: HomeIdentityGrant
    public let leave: OwnLeaveGrant

    public init(home: HomeIdentityGrant, leave: OwnLeaveGrant) {
        self.home = home
        self.leave = leave
    }

    public static let unknown = EmployeeReadGrants(home: .unknown, leave: .unknown)
}

/// Scope, grants, and request generation fence each read. No persistent employee cache.
@MainActor
@Observable
public final class EmployeeReadModel {
    public private(set) var home: EmployeeReadState<OwnHomeIdentity> = .idle
    public private(set) var leave: EmployeeReadState<OwnLeaveWindow> = .idle
    public private(set) var accessRevision = UUID()
    public private(set) var searchText = ""
    public private(set) var leaveStatus: OwnLeaveStatusFilter = .all

    private let api: any EmployeeReadAPIProviding
    private let authorization: any SessionAuthorizationProviding
    private let pageSize: Int
    private var scope: SessionScope?
    private var grants = EmployeeReadGrants.unknown
    private var homeRequest = UUID()
    private var leaveRequest = UUID()
    private var revealed = 0

    public init(
        api: any EmployeeReadAPIProviding,
        authorization: any SessionAuthorizationProviding,
        pageSize: Int = 20
    ) {
        self.api = api
        self.authorization = authorization
        self.pageSize = min(100, max(1, pageSize))
    }

    /// The shell supplies grants only from the verified, current scope. Unknown remains unknown.
    public func setAccess(scope: SessionScope?, grants: EmployeeReadGrants = .unknown) {
        guard self.scope != scope || self.grants != grants else { return }
        accessRevision = UUID()
        self.scope = scope
        self.grants = scope == nil ? .unknown : grants
        homeRequest = UUID()
        leaveRequest = UUID()
        home = .idle
        leave = .idle
        searchText = ""
        leaveStatus = .all
        revealed = 0
    }

    public func loadHome() async {
        let request = UUID()
        homeRequest = request
        guard let scope else {
            home = .idle
            return
        }
        home = .loading
        switch grants.home {
        case .unknown:
            home = .unavailable
            return
        case .denied:
            home = .denied
            return
        case .granted:
            break
        }
        guard await authorization.prepareRead(for: scope), isHomeActive(scope, request) else {
            discardHomeIfCurrent(request)
            return
        }
        let result = await api.ownHomeIdentity(scope: scope)
        guard await authorization.isCurrent(scope), isHomeActive(scope, request) else {
            discardHomeIfCurrent(request)
            return
        }
        switch result {
        case let .success(identity):
            guard identity.userID == scope.userID,
                  identity.organizationID == scope.organizationID,
                  identity.personID == scope.personID
            else {
                home = .unavailable
                return
            }
            home = .content(identity)
        case .denied:
            home = .denied
        case .authenticationRequired, .unavailable:
            home = .unavailable
        }
    }

    public func loadLeave() async {
        let request = UUID()
        leaveRequest = request
        revealed = 0
        guard let scope else {
            leave = .idle
            return
        }
        leave = .loading
        let employeeID: String
        switch grants.leave {
        case .unknown:
            leave = .unavailable
            return
        case .denied:
            leave = .denied
            return
        case let .granted(subject):
            guard let identity = UUID(uuidString: subject) else {
                leave = .unavailable
                return
            }
            employeeID = identity.uuidString.lowercased()
        }
        guard await authorization.prepareRead(for: scope), isLeaveActive(scope, request) else {
            discardLeaveIfCurrent(request)
            return
        }
        let status = leaveStatus
        let result = await api.ownLeave(scope: scope, employeeID: employeeID, status: status)
        guard await authorization.isCurrent(scope), isLeaveActive(scope, request) else {
            discardLeaveIfCurrent(request)
            return
        }
        applyLeaveResult(result, employeeID: employeeID)
    }

    private func applyLeaveResult(_ result: EmployeeReadResult<OwnLeaveWindow>, employeeID: String) {
        switch result {
        case let .success(window):
            guard window.requests.allSatisfy({ UUID(uuidString: $0.employeeID) == UUID(uuidString: employeeID) }),
                  Set(window.requests.map(\.id)).count == window.requests.count
            else {
                leave = .unavailable
                return
            }
            if window.requests.isEmpty {
                // Missing completeness proof is not proof of an empty history.
                leave = window.coverage == .complete ? .empty : .unavailable
            } else {
                leave = .content(window)
                revealed = pageSize
            }
        case .denied:
            leave = .denied
        case .authenticationRequired, .unavailable:
            leave = .unavailable
        }
    }

    public func refreshLeave() async {
        await loadLeave()
    }

    public func setLeaveStatus(_ status: OwnLeaveStatusFilter) async {
        guard leaveStatus != status else { return }
        leaveStatus = status
        await loadLeave()
    }

    public func setSearch(_ query: String) {
        searchText = query
        revealed = pageSize
    }

    public func revealMoreLeaveRows() {
        // This reveals rows already received. Never invents a server cursor.
        revealed = min(filteredRows.count, revealed + pageSize)
    }

    public var canFilterLeave: Bool {
        guard scope != nil, case .granted = grants.leave else { return false }
        if case .denied = leave {
            return false
        }
        return true
    }

    public func leaveRequest(id: String) -> OwnLeaveRequest? {
        guard case let .content(window) = leave else { return nil }
        return window.requests.first { $0.id == id }
    }

    public var visibleLeaveRows: [OwnLeaveRequest] {
        Array(filteredRows.prefix(revealed))
    }

    public var canRevealMoreLeaveRows: Bool {
        revealed < filteredRows.count
    }

    private var filteredRows: [OwnLeaveRequest] {
        guard case let .content(window) = leave else { return [] }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return window.requests }
        return window.requests.filter { row in
            [row.leaveTypeName ?? "", row.status, row.startDate, row.endDate]
                .contains { $0.localizedStandardContains(query) }
        }
    }

    private func isHomeActive(_ scope: SessionScope, _ request: UUID) -> Bool {
        self.scope == scope && homeRequest == request
    }

    private func isLeaveActive(_ scope: SessionScope, _ request: UUID) -> Bool {
        self.scope == scope && leaveRequest == request
    }

    private func discardHomeIfCurrent(_ request: UUID) {
        if homeRequest == request {
            home = scope == nil ? .idle : .unavailable
        }
    }

    private func discardLeaveIfCurrent(_ request: UUID) {
        if leaveRequest == request {
            leave = scope == nil ? .idle : .unavailable
            revealed = 0
        }
    }
}
