import CoreNetwork
import DesignSystem
import Observation
import SwiftUI

/// Legacy unkeyed calls only reread. Generated once-key calls may recover only the exact original
/// reviewed request, after explicit retry, while its original scope is still admitted.
@MainActor
@Observable
final class OnceWrite {
    enum Phase: Equatable {
        case idle
        case sending
        case refused(APIProblem)
        case unconfirmed
    }

    private(set) var phase = Phase.idle
    private(set) var savedEarlier = false
    private(set) var retryReviewBlocked = false
    @ObservationIgnored private var reviewed: (@MainActor () async -> Void)?
    @ObservationIgnored private var reviewedID: UUID?
    @ObservationIgnored private var observer: UUID?

    var canRetryReviewed: Bool { phase == .unconfirmed && reviewed != nil }

    var isSending: Bool {
        phase == .sending
    }

    /// A form stays locked while its answer is unknown.
    var isLocked: Bool {
        phase == .sending || phase == .unconfirmed
    }

    var problem: APIProblem? {
        if case let .refused(problem) = phase {
            return problem
        }
        return nil
    }

    /// - Parameter reload: runs after a confirmed change and whenever the screen may now be wrong.
    @discardableResult
    func run<Receipt: Sendable>(
        _ context: HRFeatureContext, reload: @MainActor () async -> Void,
        reports: @MainActor () -> Bool = { true }, _ send: @MainActor () async -> Result<Receipt, APIProblem>
    ) async -> Receipt? {
        guard !isSending, reviewed == nil else { return nil }
        phase = .sending
        switch await send() {
        case let .success(receipt):
            phase = .idle
            await reload()
            return receipt
        case let .failure(problem):
            phase = problem.leavesWriteUnconfirmed ? .unconfirmed : .refused(problem)
            if reports() { context.noteEmployeeProblem(problem) }
            if problem.leavesWriteUnconfirmed || [.conflict, .notFound].contains(problem.kind) {
                await reload()
            }
            return nil
        }
    }

    /// Opt-in for generated once-key routes. Retain the exact immutable request and UUID,
    /// even if its form is dismissed. A new call cannot replace unresolved work.
    @discardableResult
    func runReviewed<Receipt: Sendable>(
        _ context: HRFeatureContext, reload: @escaping @MainActor () async -> Void,
        retryReview: (@MainActor () async -> Result<Bool, APIProblem>)? = nil,
        _ send: @escaping @MainActor (UUID) async -> Result<Receipt, APIProblem>
    ) async -> Receipt? {
        guard !isLocked, reviewed == nil, context.isCurrent() else { return nil }
        savedEarlier = false
        let id = UUID()
        reviewedID = id
        observer = context.onRetirement { [weak self] in self?.retireReviewed() }
        guard reviewedID == id, context.isCurrent() else {
            retireReviewed()
            return nil
        }
        reviewed = { [weak self] in
            _ = await self?.attemptReviewed(id, context, reload, retryReview, send)
        }
        return await attemptReviewed(id, context, reload, retryReview, send)
    }

    func retryReviewed() async {
        guard canRetryReviewed, let reviewed else { return }
        await reviewed()
    }

    private func attemptReviewed<Receipt: Sendable>(
        _ id: UUID, _ context: HRFeatureContext, _ reload: @MainActor () async -> Void,
        _ retryReview: (@MainActor () async -> Result<Bool, APIProblem>)?,
        _ send: @MainActor (UUID) async -> Result<Receipt, APIProblem>
    ) async -> Receipt? {
        guard reviewedID == id, !isSending, context.isCurrent() else { return nil }
        let wasUncertain = phase == .unconfirmed
        phase = .sending
        retryReviewBlocked = false
        if wasUncertain, let retryReview {
            guard await reviewedRetryAllowed(id, context, retryReview) else { return nil }
        }
        let result = await send(id)
        guard reviewedID == id, context.isCurrent(), !Task.isCancelled else {
            if reviewedID == id { phase = .unconfirmed }
            return nil
        }
        switch result {
        case let .success(receipt):
            await reload()
            guard reviewedID == id, context.isCurrent() else { return nil }
            finishReviewed(context)
            savedEarlier = wasUncertain
            return receipt
        case let .failure(problem):
            if problem.kind == .savedEarlier {
                // A stored reference confirms the old send, not a complete row or invented ID.
                await reload()
                guard reviewedID == id, context.isCurrent() else { return nil }
                finishReviewed(context)
                savedEarlier = true
            } else if remainsUnconfirmed(problem, wasUncertain: wasUncertain) {
                phase = .unconfirmed
                context.noteWorkProblem(problem)
                await reload()
            } else {
                finishReviewed(context)
                phase = .refused(problem)
                context.noteWorkProblem(problem)
                if [.conflict, .notFound].contains(problem.kind) { await reload() }
            }
            return nil
        }
    }

    private func reviewedRetryAllowed(
        _ id: UUID, _ context: HRFeatureContext, _ reviewRequest: @MainActor () async -> Result<Bool, APIProblem>
    ) async -> Bool {
        let review = await reviewRequest()
        guard reviewedID == id, context.isCurrent(), !Task.isCancelled else {
            if reviewedID == id { phase = .unconfirmed }
            return false
        }
        guard case .success(true) = review else {
            retryReviewBlocked = true
            phase = .unconfirmed
            if case let .failure(problem) = review { context.noteWorkProblem(problem) }
            return false
        }
        return true
    }

    private func remainsUnconfirmed(_ problem: APIProblem, wasUncertain: Bool) -> Bool {
        problem.leavesWriteUnconfirmed || (wasUncertain
            && [.tooMany, .signedOut, .denied, .updateRequired, .notAvailable].contains(problem.kind))
    }

    private func finishReviewed(_ context: HRFeatureContext) {
        if let observer { context.removeRetirement(observer) }
        retireReviewed()
    }

    func retireReviewed() {
        reviewed = nil
        reviewedID = nil
        observer = nil
        phase = .idle
        savedEarlier = false
        retryReviewBlocked = false
    }

    func clear() {
        if phase != .sending, reviewed == nil {
            phase = .idle
            savedEarlier = false
        }
    }
}

struct OnceWriteNotice: View {
    let write: OnceWrite
    let language: FiveAppLanguage

    private var copy: WorkCopy {
        WorkCopy(language: language, table: "WorkTools")
    }

    var body: some View {
        switch write.phase {
        case .idle, .sending:
            if write.savedEarlier {
                notice(copy("write.savedEarlier"), identifier: "write-saved-earlier")
            }
        case let .refused(problem):
            notice(
                problem.message ?? (problem.kind == .conflict
                    ? copy("write.changed")
                    : LiveCopy.title(problem, language: language)),
                identifier: "write-refused"
            )
        case .unconfirmed:
            notice(
                copy(write.retryReviewBlocked ? "write.replayHeld" : "write.unconfirmed"),
                identifier: "write-unconfirmed"
            )
            if write.canRetryReviewed {
                Button(copy("write.retrySame")) {
                    Task { await write.retryReviewed() }
                }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("write-retry-same")
            }
        }
    }

    private func notice(_ text: String, identifier: String) -> some View {
        Text(text)
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.destructive)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(identifier)
    }
}
