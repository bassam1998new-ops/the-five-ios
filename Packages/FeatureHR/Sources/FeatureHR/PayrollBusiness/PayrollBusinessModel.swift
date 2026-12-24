import CoreAuth
import CoreNetwork
import Foundation
import Observation

/// A per-destination organization read grant from verified authority, never a role label.
/// Amount visibility is independent of the ability to open a list.
public enum PayrollBusinessGrant: Equatable, Sendable {
    case unknown
    case denied
    case organizationRead(aggregateAmounts: Bool)
}

public struct PayrollBusinessGrants: Equatable, Sendable {
    private let decisions: [PayrollBusinessArea: PayrollBusinessGrant]

    public init(_ decisions: [PayrollBusinessArea: PayrollBusinessGrant] = [:]) {
        self.decisions = decisions
    }

    public static let unknown = PayrollBusinessGrants()

    public subscript(area: PayrollBusinessArea) -> PayrollBusinessGrant {
        decisions[area] ?? .unknown
    }
}

public enum PayrollBusinessReadState: Equatable, Sendable {
    case idle, loading, empty, denied, unavailable
    case content(PayrollBusinessPayload)
}

public enum PayrollBusinessRow: Identifiable, Equatable, Sendable, CustomStringConvertible,
    CustomDebugStringConvertible
{
    case run(PayrollBusinessRun)
    case employee(PayrollBusinessEmployee)
    case report(PayrollBusinessReport)
    case invoice(PayrollBusinessInvoice)
    case audit(PayrollBusinessAuditEvent)

    public var id: String {
        switch self {
        case let .run(row): row.id
        case let .employee(row): row.id
        case let .report(row): row.id
        case let .invoice(row): row.id
        case let .audit(row): row.id
        }
    }

    var searchText: String {
        switch self {
        case let .run(row): row.period
        case let .employee(row): [row.displayName, row.jobTitle, row.teamLabel].compactMap(\.self)
            .joined(separator: " ")
        case let .report(row): row.key.rawValue
        case let .invoice(row): [row.number, row.status, row.issuedDate].compactMap(\.self).joined(separator: " ")
        case let .audit(row): [row.actionLabel, row.date].compactMap(\.self).joined(separator: " ")
        }
    }

    public var description: String {
        "PayrollBusinessRow(redacted)"
    }

    public var debugDescription: String {
        description
    }
}

/// One active read screen. All rows, search and selection retire synchronously when authority changes.
@MainActor
@Observable
public final class PayrollBusinessModel {
    public private(set) var state: PayrollBusinessReadState = .idle
    public private(set) var area: PayrollBusinessArea?
    public private(set) var accessRevision = UUID()
    public private(set) var searchText = ""
    public private(set) var runFilter: PayrollBusinessRunStatus?
    public private(set) var isReviewData = false

    private let api: any PayrollBusinessReadProviding
    private let authorization: any SessionAuthorizationProviding
    private let pageSize: Int
    private var scope: SessionScope?
    private var authorityRevision: UUID?
    private var grants = PayrollBusinessGrants.unknown
    private var serverDeniedAreas = Set<PayrollBusinessArea>()
    private var request = UUID()
    private var revealed = 0

    public init(api: any PayrollBusinessReadProviding, authorization: any SessionAuthorizationProviding,
                pageSize: Int = 20)
    {
        self.api = api
        self.authorization = authorization
        self.pageSize = min(100, max(1, pageSize))
    }

    public func setAccess(scope: SessionScope?, grants: PayrollBusinessGrants = .unknown,
                          authorityRevision: UUID? = nil)
    {
        let revision = scope == nil ? nil : authorityRevision
        let effective = scope == nil || revision == nil ? .unknown : grants
        guard self.scope != scope || self.grants != effective || self.authorityRevision != revision else { return }
        self.scope = scope
        self.grants = effective
        serverDeniedAreas.removeAll()
        self.authorityRevision = revision
        accessRevision = UUID()
        request = UUID()
        area = nil
        state = .idle
        isReviewData = false
        searchText = ""
        runFilter = nil
        revealed = 0
    }

    public func canOpen(_ area: PayrollBusinessArea) -> Bool {
        guard scope != nil, authorityRevision != nil, !serverDeniedAreas.contains(area),
              case .organizationRead = grants[area] else { return false }
        return true
    }

    public func load(_ destination: PayrollBusinessArea) async {
        let current = UUID()
        request = current
        if area != destination {
            searchText = ""
            runFilter = nil
        }
        area = destination
        revealed = 0
        isReviewData = false
        guard let lease = readLease(destination) else { return }
        let scope = lease.scope
        let revision = lease.revision
        let amounts = lease.amounts
        guard await authorization.prepareRead(for: scope), active(current, scope, revision, destination) else {
            discard(current)
            return
        }
        let result = await api.read(area: destination, scope: scope, authorityRevision: revision,
                                    aggregateAmountsAllowed: amounts)
        guard await authorization.isCurrent(scope), active(current, scope, revision, destination) else {
            discard(current)
            return
        }
        apply(result, scope: scope, revision: revision, destination: destination, amounts: amounts)
    }

    private struct ReadLease {
        let scope: SessionScope
        let revision: UUID
        let amounts: Bool
    }

    private func readLease(_ destination: PayrollBusinessArea) -> ReadLease? {
        guard let scope else { state = .idle; return nil }
        if serverDeniedAreas.contains(destination) {
            state = .denied; return nil
        }
        state = .loading
        switch grants[destination] {
        case .unknown:
            state = .unavailable
            return nil
        case .denied:
            state = .denied
            return nil
        case let .organizationRead(aggregateAmounts):
            guard let revision = authorityRevision else { state = .unavailable; return nil }
            return ReadLease(scope: scope, revision: revision, amounts: aggregateAmounts)
        }
    }

    private func apply(_ result: PayrollBusinessResult, scope: SessionScope, revision: UUID,
                       destination: PayrollBusinessArea, amounts: Bool)
    {
        switch result {
        case .denied:
            serverDeniedAreas.insert(destination)
            state = .denied
        case .authenticationRequired, .unavailable:
            state = .unavailable
        case let .success(snapshot):
            #if !DEBUG
            guard snapshot.provenance == .verifiedSource else {
                state = .unavailable
                return
            }
            #endif
            guard snapshot.scope == scope, snapshot.authorityRevision == revision,
                  snapshot.payload.isValid(for: destination)
            else {
                state = .unavailable
                return
            }
            let payload = amounts ? snapshot.payload : snapshot.payload.withoutAmounts
            isReviewData = snapshot.provenance == .syntheticReview
            if let window = listWindow(payload), window.rows.isEmpty, destination != .billing {
                state = window.coverage == .complete ? .empty : .unavailable
            } else {
                state = .content(payload)
                revealed = pageSize
            }
        }
    }

    private func active(_ id: UUID, _ scope: SessionScope, _ revision: UUID,
                        _ destination: PayrollBusinessArea) -> Bool
    {
        !Task.isCancelled && request == id && self
            .scope == scope && authorityRevision == revision && area == destination
    }

    private func discard(_ id: UUID) {
        if request == id {
            state = .unavailable
        }
    }

    public func setSearch(_ value: String) {
        searchText = value
        revealed = pageSize
    }

    public func setRunFilter(_ value: PayrollBusinessRunStatus?) {
        runFilter = value
        revealed = pageSize
    }

    public var visibleRows: [PayrollBusinessRow] {
        Array(filteredRows.prefix(revealed))
    }

    public var canRevealMore: Bool {
        filteredRows.count > revealed
    }

    public func revealMore() {
        revealed = min(filteredRows.count, revealed + pageSize)
    }

    public var coverage: PayrollBusinessCoverage? {
        guard case let .content(payload) = state else { return nil }
        return listWindow(payload)?.coverage
    }

    public func row(id: String) -> PayrollBusinessRow? {
        guard case let .content(payload) = state else { return nil }
        // A detail sheet never retains a previously selected row across an authority change.
        return listWindow(payload)?.rows.first { $0.id == id }
    }

    private var filteredRows: [PayrollBusinessRow] {
        guard case let .content(payload) = state, let window = listWindow(payload) else { return [] }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return window.rows.filter { row in
            if let runFilter, case let .run(run) = row, run.status != runFilter {
                return false
            }
            return query.isEmpty || row.searchText.localizedCaseInsensitiveContains(query)
        }
    }

    private func listWindow(_ payload: PayrollBusinessPayload) -> (rows: [PayrollBusinessRow],
                                                                   coverage: PayrollBusinessCoverage)?
    {
        switch payload {
        case let .runs(page): (page.rows.map(PayrollBusinessRow.run), page.coverage)
        case let .employees(page): (page.rows.map(PayrollBusinessRow.employee), page.coverage)
        case let .reports(page): (page.rows.map(PayrollBusinessRow.report), page.coverage)
        case let .billing(data): data.invoices.map { ($0.rows.map(PayrollBusinessRow.invoice), $0.coverage) }
        case let .audit(page): (page.rows.map(PayrollBusinessRow.audit), page.coverage)
        default: nil
        }
    }
}
