import CoreNetwork
import DesignSystem
import Observation
import SwiftUI

/// The only replacement send allowed after an uncertain role change is its original key and body.
/// Reading the current role can observe a matching change but is not a mutation receipt.
enum RoleReviewedIntent: Equatable {
    case fields(HiringRole, HiringRoleFields)
    case action(HiringRole, RoleAction)
}

/// Retains the one reviewed mutation until a receipt or an authorized observation confirms it.
@MainActor
@Observable
final class RepeatableWrite {
    /// Reads the record again. True when it already shows the change.
    typealias Check = @MainActor () async -> Result<Bool, APIProblem>

    enum Phase: Equatable {
        case idle
        case sending
        case saved
        case refused(APIProblem)
        /// The answer was lost. This is what reading the record again showed.
        case found(Bool)
        /// The answer was lost and the record could not be read.
        case unchecked
    }

    private(set) var phase = Phase.idle
    @ObservationIgnored private var check: Check?
    @ObservationIgnored private var retryReview: Check?
    @ObservationIgnored private var reviewed: (@MainActor () async -> Void)?
    @ObservationIgnored private var context: HRFeatureContext?
    @ObservationIgnored private var observer: UUID?
    private(set) var intent: RoleReviewedIntent?
    private(set) var savedByRetry = false
    private(set) var retryReviewBlocked = false
    @ObservationIgnored private var key: UUID?

    var canRetryReviewed: Bool {
        intent != nil && !isSending && reviewed != nil && context?.isCurrent() == true
    }

    var isSending: Bool {
        phase == .sending
    }

    /// Nothing else is sent while the last change is unknown.
    var isLocked: Bool {
        phase == .sending || phase == .unchecked || intent != nil
    }

    @discardableResult
    func run<Receipt: Sendable>(
        _ context: HRFeatureContext, intent: RoleReviewedIntent, retryReview: @escaping Check,
        send: @escaping @MainActor (UUID) async -> Result<Receipt, APIProblem>, check: @escaping Check
    ) async -> Result<Receipt, APIProblem>? {
        guard context.isCurrent(), !isSending else { return nil }
        if let previous = self.intent {
            guard previous == intent, phase == .found(false), let key else { return nil }
            return await attempt(key, context, send)
        }
        guard !isLocked else { return nil }
        let key = UUID()
        self.key = key
        self.intent = intent
        self.context = context
        self.check = check
        self.retryReview = retryReview
        observer = context.onRetirement { [weak self] in self?.retire() }
        guard self.key == key, context.isCurrent() else {
            retire()
            return nil
        }
        reviewed = { [weak self] in _ = await self?.attempt(key, context, send) }
        return await attempt(key, context, send)
    }

    private func attempt<Receipt: Sendable>(
        _ key: UUID, _ context: HRFeatureContext, _ send: @MainActor (UUID) async -> Result<Receipt, APIProblem>
    ) async -> Result<Receipt, APIProblem>? {
        guard self.key == key, context.isCurrent(), !isSending else { return nil }
        let wasUncertain = phase == .unchecked || phase == .found(false)
        phase = .sending
        retryReviewBlocked = false
        if wasUncertain {
            guard await verifyRetry(key, context) else { return nil }
        }
        let result = await send(key)
        guard self.key == key, context.isCurrent(), !Task.isCancelled else {
            if self.key == key { phase = .unchecked }
            return nil
        }
        switch result {
        case .success:
            if wasUncertain, let check { _ = await check() }
            guard self.key == key, context.isCurrent() else { return nil }
            finish(.saved)
            savedByRetry = wasUncertain
        case let .failure(problem) where problem.kind == .savedEarlier:
            if let check { _ = await check() }
            guard self.key == key, context.isCurrent() else { return nil }
            finish(.saved)
            savedByRetry = true
        case let .failure(problem) where problem.leavesWriteUnconfirmed
            || (wasUncertain && [.denied, .signedOut, .tooMany, .updateRequired, .notAvailable].contains(problem.kind)):
            phase = .unchecked
            await checkAgain()
        case let .failure(problem):
            finish(.refused(problem))
        }
        return result
    }

    private func verifyRetry(_ key: UUID, _ context: HRFeatureContext) async -> Bool {
        guard let retryReview else { phase = .unchecked; return false }
        let review = await retryReview()
        guard self.key == key, context.isCurrent(), !Task.isCancelled else {
            if self.key == key { phase = .unchecked }
            return false
        }
        guard case .success(true) = review else {
            retryReviewBlocked = true
            phase = .unchecked
            if case let .failure(problem) = review { context.noteWorkProblem(problem) }
            return false
        }
        return true
    }

    func retryReviewed() async {
        guard canRetryReviewed, let reviewed else { return }
        await reviewed()
    }

    private func finish(_ answer: Phase) {
        retire()
        phase = answer
    }

    func retire() {
        if let observer { context?.removeRetirement(observer) }
        observer = nil
        context = nil
        key = nil
        intent = nil
        check = nil
        retryReview = nil
        reviewed = nil
        savedByRetry = false
        retryReviewBlocked = false
        phase = .idle
    }

    func checkAgain() async {
        guard phase == .unchecked || phase == .found(false), let check,
              let key, let context, context.isCurrent() else { return }
        phase = .sending
        let result = await check()
        guard self.key == key, context.isCurrent() else { return }
        switch result {
        case .success(true): finish(.found(true))
        case .success(false): phase = .found(false)
        case .failure: phase = .unchecked
        }
    }

    /// A new edit makes an earlier answer out of date.
    func edited() {
        if !isLocked {
            phase = .idle
        }
    }
}

struct RepeatableWriteNotice: View {
    let write: RepeatableWrite
    let language: FiveAppLanguage

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        switch write.phase {
        case .idle, .sending:
            EmptyView()
        case .saved:
            if write.savedByRetry {
                Label(
                    FiveFeatureLocalization.text("write.savedEarlier", language: language, table: "WorkTools"),
                    systemImage: "checkmark.circle"
                )
                .accessibilityIdentifier("write-saved-earlier")
            }
        case let .refused(problem):
            failure(problem.message ?? LiveCopy.title(problem, language: language))
                .accessibilityIdentifier("write-refused")
        case .found(true):
            Label(copy("recheck.saved"), systemImage: "checkmark.circle")
                .accessibilityIdentifier("write-found")
        case .found(false):
            failure(copy("recheck.notSaved"))
                .accessibilityIdentifier("write-not-found")
            if write.canRetryReviewed {
                Button(FiveFeatureLocalization.text("write.retrySame", language: language, table: "WorkTools")) {
                    Task { await write.retryReviewed() }
                }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("write-retry-same")
            }
        case .unchecked:
            failure(write.retryReviewBlocked
                ? FiveFeatureLocalization.text("write.replayHeld", language: language, table: "WorkTools")
                : copy("recheck.failed"))
                .accessibilityIdentifier("write-unchecked")
            Button(copy("recheck.action")) {
                Task { await write.checkAgain() }
            }
            .frame(minHeight: CGFloat.five.minTapTarget)
            .accessibilityIdentifier("write-check")
        }
    }

    private func failure(_ text: String) -> some View {
        Text(text)
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.destructive)
            .fixedSize(horizontal: false, vertical: true)
    }
}
