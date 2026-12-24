import CoreAuth
import Foundation
import Observation

public enum HiringWorkToolsReadState: Equatable, Sendable {
    case idle, loading, denied, unavailable, empty
    case content(HiringWorkToolsWindow)
}

public enum HiringWorkToolsDetailState: Equatable, Sendable {
    case idle, loading, denied, unavailable
    /// Snapshot is the already authorized list row, not a separately fetched record.
    case snapshot(HiringWorkToolsRecord)
    case content(HiringWorkToolsDetail)
}

/// No local cache or authority inferred from the screen. Retire synchronously before transitions.
@MainActor
@Observable
public final class HiringWorkToolsReadModel {
    public private(set) var access: HiringWorkToolsAccess?
    public private(set) var accessRevision = UUID()
    public private(set) var state = HiringWorkToolsReadState.idle
    public private(set) var detailState = HiringWorkToolsDetailState.idle
    public private(set) var selectedID: UUID?
    public private(set) var searchText = ""
    public private(set) var filter = HiringWorkToolsStatus.all

    private let api: any HiringWorkToolsReadProviding
    private let authorization: any SessionAuthorizationProviding
    private let pageSize: Int
    private var listRequest = UUID()
    private var detailRequest = UUID()
    private var revealed = 0

    public init(
        api: any HiringWorkToolsReadProviding = HiringWorkToolsUnavailableReadAPI(),
        authorization: any SessionAuthorizationProviding,
        pageSize: Int = 20
    ) {
        self.api = api
        self.authorization = authorization
        self.pageSize = max(1, min(100, pageSize))
    }

    public func setAccess(_ access: HiringWorkToolsAccess?) {
        guard self.access != access else { return }
        self.access = access
        accessRevision = UUID()
        listRequest = UUID()
        closeDetail()
        state = .idle
        searchText = ""
        filter = .all
        revealed = 0
    }

    public func load() async {
        let request = UUID()
        listRequest = request
        closeDetail()
        revealed = 0
        guard let access else {
            state = .idle
            return
        }
        switch access.permission {
        case .unknown:
            state = .unavailable
            return
        case .denied:
            state = .denied
            return
        case .granted:
            break
        }
        guard access.surface != .pipeline else {
            state = .unavailable
            return
        }
        state = .loading
        guard await authorization.prepareRead(for: access.scope), listIsCurrent(request, access) else {
            discardList(request)
            return
        }
        let result = await api.list(access)
        guard await authorization.isCurrent(access.scope), listIsCurrent(request, access) else {
            discardList(request)
            return
        }
        applyListResult(result, access: access)
    }

    public func openDetail(_ id: UUID) async {
        let request = UUID()
        detailRequest = request
        selectedID = nil
        detailState = .idle
        guard let access, case let .granted(grant) = access.permission,
              case let .content(window) = state, let row = window.records.first(where: { $0.id == id }),
              grant.detailIDs.contains(id)
        else { return }
        selectedID = id
        detailState = .loading
        guard await authorization.prepareRead(for: access.scope), detailIsCurrent(request, access, id) else {
            discardDetail(request)
            return
        }
        if !access.surface.hasSeparateDetail {
            // No GET detail operation for these surfaces in the pinned contract.
            guard await authorization.isCurrent(access.scope), detailIsCurrent(request, access, id) else {
                discardDetail(request)
                return
            }
            detailState = .snapshot(window.snapshotDetails.first { $0.id == id } ?? row)
            return
        }
        let result = await api.detail(id, access: access)
        guard await authorization.isCurrent(access.scope), detailIsCurrent(request, access, id) else {
            discardDetail(request)
            return
        }
        applyDetailResult(result, access: access, grant: grant, id: id, request: request)
    }

    public func closeDetail() {
        detailRequest = UUID()
        selectedID = nil
        detailState = .idle
    }

    public func canOpen(_ id: UUID) -> Bool {
        guard let access, case let .granted(grant) = access.permission, case let .content(window) = state else {
            return false
        }
        return grant.detailIDs.contains(id) && window.records.contains { $0.id == id }
    }

    public var filters: [HiringWorkToolsStatus] {
        access.map { HiringWorkToolsStatus.filters(for: $0.surface) } ?? []
    }

    public func search(_ value: String) {
        searchText = value
        revealed = pageSize
    }

    public func selectFilter(_ value: HiringWorkToolsStatus) {
        guard filters.contains(value) else { return }
        filter = value
        revealed = pageSize
    }

    public var visibleRows: [HiringWorkToolsRecord] {
        Array(filteredRows.prefix(revealed))
    }

    public var canRevealMore: Bool {
        revealed < filteredRows.count
    }

    public func revealMore() {
        revealed = min(filteredRows.count, revealed + pageSize)
    }

    private var filteredRows: [HiringWorkToolsRecord] {
        guard case let .content(window) = state else { return [] }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return window.records.filter { row in
            guard filter == .all || row.status == filter || row.additionalStatuses.contains(filter)
            else { return false }
            return query.isEmpty || ([row.title, row.subtitle ?? ""] + row.facts.map(\.value))
                .contains { $0.localizedStandardContains(query) }
        }
    }

    private func applyListResult(
        _ result: HiringWorkToolsReadResult<HiringWorkToolsWindow>, access: HiringWorkToolsAccess
    ) {
        if case let .success(window, returnedAccess) = result {
            guard returnedAccess == access, case let .granted(grant) = access.permission,
                  Set(window.records.map(\.id)).count == window.records.count,
                  window.records.allSatisfy({
                      grant.listIDs.contains($0.id) && $0.isValid(for: access.surface, detailed: false)
                  }), validSnapshots(window, surface: access.surface, grant: grant)
            else {
                state = .unavailable
                return
            }
            if window.records.isEmpty {
                state = window.coverage == .complete ? .empty : .unavailable
            } else {
                state = .content(window)
                revealed = pageSize
            }
        } else {
            state = result == .denied ? .denied : .unavailable
        }
    }

    private func applyDetailResult(
        _ result: HiringWorkToolsReadResult<HiringWorkToolsDetail>, access: HiringWorkToolsAccess,
        grant: HiringWorkToolsGrant, id: UUID, request: UUID
    ) {
        switch result {
        case let .success(detail, returnedAccess):
            guard returnedAccess == access, detail.record.id == id,
                  detail.record.isValid(for: access.surface, detailed: true),
                  validRelated(detail, surface: access.surface, grant: grant)
            else {
                detailState = .unavailable
                return
            }
            detailState = .content(detail)
        case .denied:
            detailState = .denied
        case .authenticationRequired:
            discardDetail(request)
        case .unavailable:
            detailState = .unavailable
        }
    }

    private func listIsCurrent(_ request: UUID, _ access: HiringWorkToolsAccess) -> Bool {
        request == listRequest && access == self.access
    }

    private func detailIsCurrent(_ request: UUID, _ access: HiringWorkToolsAccess, _ id: UUID) -> Bool {
        request == detailRequest && access == self.access && selectedID == id && canOpen(id)
    }

    private func discardList(_ request: UUID) {
        if listRequest == request {
            state = access == nil ? .idle : .unavailable
        }
    }

    private func discardDetail(_ request: UUID) {
        if detailRequest == request {
            state = .unavailable
            detailState = .unavailable
            revealed = 0
        }
    }

    private func validSnapshots(
        _ window: HiringWorkToolsWindow, surface: HiringWorkToolsSurface, grant: HiringWorkToolsGrant
    ) -> Bool {
        if surface.hasSeparateDetail {
            return window.snapshotDetails.isEmpty
        }
        return Set(window.snapshotDetails.map(\.id)).count == window.snapshotDetails.count
            && window.snapshotDetails.allSatisfy { expanded in
                guard let row = window.records.first(where: { $0.id == expanded.id }) else { return false }
                return grant.detailIDs.contains(expanded.id) && expanded.isValid(for: surface, detailed: true)
                    && expanded.title == row.title && expanded.subtitle == row.subtitle
                    && expanded.status == row.status && expanded.additionalStatuses == row.additionalStatuses
                    && row.facts.allSatisfy { expanded.facts.contains($0) }
            }
    }

    private func validRelated(
        _ detail: HiringWorkToolsDetail, surface: HiringWorkToolsSurface, grant: HiringWorkToolsGrant
    ) -> Bool {
        guard Set(detail.related.map(\.id)).count == detail.related.count else { return false }
        if detail.record.facts.contains(where: { $0.field == .applications }), !grant.allowsRelatedSummary {
            return false
        }
        let permitted: Set<HiringWorkToolsField> = switch surface {
        case .projects: [.memberRole, .starts, .ends]
        case .candidates: [.stage, .enteredStage]
        default: []
        }
        return detail.related.allSatisfy { row in
            !permitted.isEmpty && grant.relatedSubjectIDs.contains(row.subjectID)
                && Set(row.facts.map(\.id)).count == row.facts.count
                && !row.facts.isEmpty && row.facts.allSatisfy { $0.validValue && permitted.contains($0.field) }
        }
    }
}
