import Foundation
import Observation

/// One user action that changes something on the server, from first tap to a confirmed answer.
///
/// The same key is sent until the server confirms the action or the person changes the draft.
/// Success is only ever the server's receipt. When the answer is lost, the draft is locked and
/// only the same request can be sent again, so nothing is saved twice.
@MainActor
@Observable
public final class SafeWrite<Draft: Equatable & Sendable, Receipt: Sendable> {
    public enum Phase {
        case idle
        case sending
        case confirmed(Receipt)
        /// Confirmed by a repeated send, which carries no receipt.
        case savedEarlier
        case refused(APIProblem)
        /// It may have been saved. Offer `retry`, not a new send.
        case unconfirmed(APIProblem)
    }

    public private(set) var phase: Phase = .idle
    @ObservationIgnored private var pending: (draft: Draft, key: UUID)?
    @ObservationIgnored private var flight: UUID?
    @ObservationIgnored private let operation: @MainActor (Draft, UUID) async -> Result<Receipt, APIProblem>

    public init(_ operation: @escaping @MainActor (Draft, UUID) async -> Result<Receipt, APIProblem>) {
        self.operation = operation
    }

    public var isSending: Bool {
        if case .sending = phase {
            return true
        }
        return false
    }

    /// The server has confirmed the change, with or without a receipt.
    public var isSaved: Bool {
        switch phase {
        case .confirmed, .savedEarlier: true
        default: false
        }
    }

    /// The draft that must be checked before anything else is sent.
    public var unconfirmedDraft: Draft? {
        guard case .unconfirmed = phase else { return nil }
        return pending?.draft
    }

    public var problem: APIProblem? {
        switch phase {
        case let .refused(problem), let .unconfirmed(problem): problem
        default: nil
        }
    }

    /// Returns the receipt. Use `isSaved` to learn whether the change was saved.
    @discardableResult
    public func send(_ draft: Draft) async -> Receipt? {
        guard !isSending else { return nil }
        if let unconfirmedDraft, unconfirmedDraft != draft {
            return nil
        }
        if pending?.draft != draft {
            pending = (draft, UUID())
        }
        guard let pending else { return nil }
        let wasUnconfirmed = unconfirmedDraft != nil
        let id = UUID()
        flight = id
        phase = .sending
        let result = await operation(pending.draft, pending.key)
        guard flight == id else { return nil }
        flight = nil
        switch result {
        case let .success(receipt):
            self.pending = nil
            phase = .confirmed(receipt)
            return receipt
        case let .failure(problem):
            if problem.kind == .savedEarlier {
                self.pending = nil
                phase = .savedEarlier
            } else if problem.leavesWriteUnconfirmed || (wasUnconfirmed && problem.saysNothingAboutEarlierSend) {
                phase = .unconfirmed(problem)
            } else {
                // The server keeps a refusal under its key, so the next send needs a new one.
                self.pending = nil
                phase = .refused(problem)
            }
            return nil
        }
    }

    /// Sends the identical request again, with the same key, to learn what happened to it.
    @discardableResult
    public func retry() async -> Receipt? {
        guard let draft = unconfirmedDraft else { return nil }
        return await send(draft)
    }

    /// Clears a finished or refused action. An action still waiting for its answer stays.
    public func clear() {
        switch phase {
        case .sending, .unconfirmed: return
        default: phase = .idle
        }
    }

    /// The account changed or signed out. Nothing from this action may be shown again.
    public func retire() {
        flight = nil
        pending = nil
        phase = .idle
    }
}
