import CoreNetwork
import Foundation
import Observation

/// The immutable subject, requested kind and native picker instance, not a mutable UI selection.
struct ProofSelection: Identifiable, Equatable, Sendable {
    enum Source: Equatable, Sendable {
        case camera, photos, files
    }

    let correction: UUID
    let askedAt: Date
    let kind: ProofKind
    let source: Source
    let modelLease: UUID
    let files: ProofFileLease

    var id: UUID { files.id }
}

/// One active presentation across the retained Attendance page, even with multiple correction cards.
@MainActor
@Observable
final class ProofSelectionOwner {
    private(set) var current: ProofSelection?

    func begin(
        correction: UUID, askedAt: Date, kind: ProofKind, source: ProofSelection.Source, modelLease: UUID
    ) -> ProofSelection? {
        guard current == nil else { return nil }
        let ticket = ProofSelection(
            correction: correction, askedAt: askedAt, kind: kind, source: source, modelLease: modelLease,
            files: PrivateProofCopies.owner.reserve()
        )
        current = ticket
        return ticket
    }

    func end(_ ticket: ProofSelection) {
        // Retire only this presentation's copy even if a newer one is now open.
        PrivateProofCopies.owner.retire(ticket.files)
        if current == ticket { current = nil }
    }
}
