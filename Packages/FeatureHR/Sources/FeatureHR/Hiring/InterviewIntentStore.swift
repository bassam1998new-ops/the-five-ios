import CoreAuth
import CoreContracts
import CoreNetwork
import Foundation
import Observation

/// One original reviewed PATCH per interview in the shell's current verified space.
@MainActor
@Observable
public final class InterviewIntentStore {
    public let id = UUID()
    private let scope: SessionScope
    private let revision: Int
    private let space: HRSpace
    private var entries: [UUID: InterviewIntent] = [:]
    public private(set) var isRetired = false

    public init(scope: SessionScope, authorityRevision: Int, space: HRSpace) {
        self.scope = scope
        revision = authorityRevision
        self.space = space
    }

    public func matches(scope: SessionScope, authorityRevision: Int, space: HRSpace) -> Bool {
        !isRetired && self.scope == scope && revision == authorityRevision && self.space == space
    }

    func admits(_ context: HRFeatureContext) -> Bool {
        !isRetired && context.isCurrent() && scope == context.scope && space == .management && context
            .space == .management
            && context.has(.hiring)
            && (context.can(.management(.candidates)) || context.can(.management(.hiringPipeline)))
    }

    func existing(_ id: UUID, context: HRFeatureContext) -> InterviewIntent? {
        admits(context) ? entries[id] : nil
    }

    func entry(_ id: UUID, context: HRFeatureContext) -> InterviewIntent? {
        guard admits(context) else { return nil }
        if let existing = entries[id] { return existing }
        let entry = InterviewIntent(id: id, api: context.api, scope: context.scope)
        entries[id] = entry
        return entry
    }

    func hasUnloadedIntent(application: UUID, loaded: Set<UUID>, context: HRFeatureContext) -> Bool {
        admits(context) && entries.values.contains {
            $0.pendingApplication == application && $0.isLocked && !loaded.contains($0.id)
        }
    }

    public func retire() {
        isRetired = true
        entries.values.forEach { $0.retire() }
        entries = [:]
    }
}

@MainActor
public final class InterviewIntentStoreOwner {
    private var current: InterviewIntentStore?

    public init() {}

    public func store(
        scope: SessionScope, authorityRevision: Int, space: HRSpace, isCurrent: Bool
    ) -> InterviewIntentStore {
        guard isCurrent else {
            let stale = InterviewIntentStore(scope: scope, authorityRevision: authorityRevision, space: space)
            stale.retire()
            return stale
        }
        if let current, current.matches(scope: scope, authorityRevision: authorityRevision, space: space) {
            return current
        }
        retire()
        let next = InterviewIntentStore(scope: scope, authorityRevision: authorityRevision, space: space)
        current = next
        return next
    }

    public func retire() {
        current?.retire()
        current = nil
    }
}

/// The application identity and verified action are checked before storing this content-free receipt.
struct InterviewIntentReceipt: Sendable {
    let id: UUID
}

@MainActor
private final class InterviewIntentLifetime {
    var retired = false
    var admits: (@MainActor () -> Bool)?
}

@MainActor
@Observable
final class InterviewIntent {
    enum Notice: Equatable {
        case confirmed, earlierReceipt, changed, observed, unavailable
    }

    typealias Verify = @MainActor (ApplicationInterviewDraft) async -> Result<HiringInterview, APIProblem>
    let id: UUID
    let write: SafeWrite<ApplicationInterviewDraft, InterviewIntentReceipt>
    @ObservationIgnored private let lifetime: InterviewIntentLifetime
    private(set) var notice: Notice?
    private(set) var isChecking = false
    private(set) var pendingApplication: UUID?
    /// Contextual intents must not lose their candidate/role admission when retried from the global list.
    private(set) var requiredSelection: ApplicationInterviewSelection?
    private(set) var isRetired = false

    init(id: UUID, api: LiveAPI, scope: SessionScope) {
        self.id = id
        let lifetime = InterviewIntentLifetime()
        self.lifetime = lifetime
        write = SafeWrite { draft, key in
            guard !lifetime.retired else { return .failure(APIProblem(.signedOut)) }
            let guarded = api.workToolsAdmitted { !lifetime.retired && lifetime.admits?() == true }
            let result = await guarded.updateHiringInterview(
                scope, key: key, id: id, application: draft.applicationID, draft.change
            )
            return result.flatMap { row in
                guard row.id == id, row.applicationID == draft.applicationID, draft.change.isApplied(to: row) else {
                    return .failure(APIProblem(.unreachable))
                }
                return .success(InterviewIntentReceipt(id: id))
            }
        }
    }

    var isSending: Bool { isChecking || write.isSending }
    var isLocked: Bool { isRetired || isSending || write.unconfirmedDraft != nil }

    /// The lock is claimed before awaiting a read, so another entry path cannot start a competing PATCH.
    @discardableResult
    func submit(
        _ draft: ApplicationInterviewDraft, selection: ApplicationInterviewSelection? = nil,
        context: HRFeatureContext, verify: Verify
    ) async -> Bool {
        guard context.isCurrent(), draft.id == id, !isLocked,
              selection == nil || selection?.applicationID == draft.applicationID
        else {
            return false
        }
        requiredSelection = selection
        lifetime.admits = { context.isCurrent() }
        write.clear()
        await attempt(draft, retry: false, verify: verify)
        return !isRetired && write.isSaved
    }

    /// Same key/body only, and only when the newly read row is still the exact original review.
    @discardableResult
    func retry(context: HRFeatureContext, verify: Verify) async -> Bool {
        guard context.isCurrent(), let draft = write.unconfirmedDraft, !isRetired, !isSending else { return false }
        lifetime.admits = { context.isCurrent() }
        await attempt(draft, retry: true, verify: verify)
        return !isRetired && write.isSaved
    }

    private func attempt(_ draft: ApplicationInterviewDraft, retry: Bool, verify: Verify) async {
        isChecking = true
        notice = nil
        pendingApplication = draft.applicationID
        defer {
            isChecking = false
            if write.unconfirmedDraft == nil {
                pendingApplication = nil
                requiredSelection = nil
            }
        }
        let result = await verify(draft)
        guard !isRetired, lifetime.admits?() == true, !Task.isCancelled else { return }
        guard case let .success(row) = result, row.id == id, row.applicationID == draft.applicationID else {
            notice = .unavailable
            return
        }
        if retry, draft.change.isApplied(to: row) {
            // A matching authorized observation is not a receipt; keep this interview's unresolved key.
            notice = .observed
            return
        }
        guard draft.matches(row), draft.canApply(to: row) else {
            notice = .changed
            return
        }
        let receipt = retry ? await write.retry() : await write.send(draft)
        guard !isRetired else { return }
        if receipt != nil {
            notice = .confirmed
        } else if write.isSaved {
            notice = .earlierReceipt
        }
    }

    func retire() {
        lifetime.retired = true
        lifetime.admits = nil
        isRetired = true
        isChecking = false
        pendingApplication = nil
        requiredSelection = nil
        notice = nil
        write.retire()
    }
}
