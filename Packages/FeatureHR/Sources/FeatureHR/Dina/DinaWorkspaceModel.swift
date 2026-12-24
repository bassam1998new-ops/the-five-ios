import CoreAuth
import Foundation
import Observation

/// All received content and drafts are ephemeral and retired with the exact route/authority revision.
/// A production instance has no transport until the scope, completeness and receipt contracts are verified.
@MainActor
@Observable
public final class DinaWorkspaceModel {
    public private(set) var history: DinaReadState<[DinaThreadSummary]> = .idle
    public private(set) var thread: DinaReadState<DinaThreadSnapshot> = .idle
    public private(set) var artifacts: DinaReadState<[DinaArtifactMetadata]> = .idle
    public private(set) var approvals: DinaReadState<[DinaApprovalRecord]> = .idle
    public private(set) var accessRevision = UUID()
    public private(set) var selectedThreadID: UUID?
    public private(set) var searchText = ""
    public private(set) var draft = ""

    private let authorization: any SessionAuthorizationProviding
    private let source: (any DinaFixtureReading)?
    private var admission: DinaReadAdmission?
    private var requests: [Channel: UUID] = [:]

    public init(authorization: any SessionAuthorizationProviding) {
        self.authorization = authorization
        source = nil
    }

    #if DEBUG
    init(authorization: any SessionAuthorizationProviding, fixture: any DinaFixtureReading) {
        self.authorization = authorization
        source = fixture
    }
    #endif

    enum ReadSection: String, CaseIterable, Hashable, Sendable {
        case chat
        case files
        case approvals
    }

    var admittedSections: [ReadSection] {
        guard let grants = admission?.grants else { return [] }
        return ReadSection.allCases.filter { section in
            switch section {
            case .chat: grants.history == .granted
            case .files: grants.artifacts == .granted
            case .approvals: grants.approvalRecords == .granted
            }
        }
    }

    var allSectionsDenied: Bool {
        guard let grants = admission?.grants else { return false }
        return grants.history == .denied && grants.artifacts == .denied && grants.approvalRecords == .denied
    }

    public var isFixture: Bool {
        source != nil
    }

    public var visibleHistory: [DinaThreadSummary] {
        guard case let .received(entries) = history else { return [] }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? entries : entries.filter { $0.title.localizedCaseInsensitiveContains(query) }
    }

    /// The integrating shell must supply nil synchronously before leaving an admitted route.
    public func setAccess(_ next: DinaReadAdmission?) {
        guard admission != next else { return }
        admission = next
        accessRevision = UUID()
        requests.removeAll()
        history = .idle
        thread = .idle
        artifacts = .idle
        approvals = .idle
        selectedThreadID = nil
        searchText = ""
        draft = ""
    }

    public func setSearch(_ value: String) {
        guard admission?.grants.history == .granted else { return }
        searchText = value
    }

    /// Input is local only; generated stream/cancel operations and unverified temporary behavior are not connected.
    public func setDraft(_ value: String) {
        guard admission?.grants.history == .granted, source != nil else { return }
        draft = String(value.prefix(8000))
    }

    public func closeThread() {
        requests[.thread] = nil
        selectedThreadID = nil
        thread = .idle
        draft = ""
    }

    public func loadHistory() async {
        await read(
            .history, grant: admission?.grants.history,
            operation: { source, admission in try await source.history(admission) },
            publish: { self.applyHistory($0) }
        )
    }

    public func openThread(_ id: UUID) async {
        guard admission?.grants.history == .granted,
              case let .received(entries) = history,
              entries.contains(where: { $0.id == id })
        else { return }
        if selectedThreadID != id {
            closeThread()
            selectedThreadID = id
        }
        await read(
            .thread, grant: admission?.grants.history,
            operation: { source, admission in
                let receipt = try await source.thread(id: id, admission)
                guard receipt.value.conversation.id == id else { throw DinaFixtureError.mismatchedThread }
                return receipt
            },
            publish: { self.thread = $0 }
        )
    }

    public func loadArtifacts() async {
        await read(
            .artifacts, grant: admission?.grants.artifacts,
            operation: { source, admission in try await source.artifacts(admission) },
            publish: { self.artifacts = $0 }
        )
    }

    public func loadApprovalRecords() async {
        await read(
            .approvals, grant: admission?.grants.approvalRecords,
            operation: { source, admission in try await source.approvalRecords(admission) },
            publish: { self.approvals = $0 }
        )
    }

    private func applyHistory(_ state: DinaReadState<[DinaThreadSummary]>) {
        history = state
        switch state {
        case let .received(entries):
            if let selected = selectedThreadID, !entries.contains(where: { $0.id == selected }) {
                closeThread()
            }
        case .denied, .unavailable:
            closeThread()
            searchText = ""
        default:
            break
        }
    }

    private enum Channel: Hashable {
        case history
        case thread
        case artifacts
        case approvals
    }

    private func active(_ initial: DinaReadAdmission, _ channel: Channel, _ ticket: UUID) -> Bool {
        admission == initial && requests[channel] == ticket && !Task.isCancelled
    }

    private func current(_ initial: DinaReadAdmission, _ channel: Channel, _ ticket: UUID) async -> Bool {
        let authorized = await authorization.isCurrent(initial.scope)
        guard active(initial, channel, ticket) else { return false }
        guard authorized else {
            setAccess(nil)
            return false
        }
        return true
    }

    private func grantedSource<Value: Equatable & Sendable>(
        _ grant: DinaReadGrant?,
        publish: (DinaReadState<Value>) -> Void
    ) -> (any DinaFixtureReading)? {
        switch grant {
        case .denied:
            publish(.denied)
            return nil
        case .unknown, .none:
            publish(.unavailable)
            return nil
        case .granted:
            guard let source else {
                publish(.unavailable)
                return nil
            }
            return source
        }
    }

    private func read<Value: Equatable & Sendable>(
        _ channel: Channel,
        grant: DinaReadGrant?,
        operation: @Sendable (any DinaFixtureReading, DinaReadAdmission) async throws -> DinaFixtureReceipt<Value>,
        publish: (DinaReadState<Value>) -> Void
    ) async {
        let ticket = UUID()
        requests[channel] = ticket
        guard let initial = admission else {
            publish(.idle)
            return
        }
        guard let source = grantedSource(grant, publish: publish) else { return }
        publish(.loading)
        guard await current(initial, channel, ticket), active(initial, channel, ticket) else { return }
        do {
            let receipt = try await operation(source, initial)
            // A response carrying a different authority revision, epoch or identity never publishes values.
            guard await current(initial, channel, ticket), active(initial, channel, ticket) else { return }
            guard receipt.admission == initial else {
                publish(.unavailable)
                return
            }
            publish(.received(receipt.value))
        } catch {
            guard await current(initial, channel, ticket), active(initial, channel, ticket) else { return }
            publish(.unavailable)
        }
    }
}
