import CoreContracts
import CoreNetwork
import Foundation
import Observation

/// Sends the proof HR asked for on one of the person's own corrections.
///
/// A file goes to storage and is then handed over. The server keeps nothing before the hand-over, so a
/// failed upload is simply chosen again. A hand-over with a lost answer is read first.
@MainActor
@Observable
final class CorrectionProofModel {
    enum Phase: Equatable {
        case idle
        /// Being made into a file the server takes.
        case preparing(ProofKind)
        case sending(ProofKind)
        /// A copy key for something the app will not send.
        case rejected(String)
        case failed(APIProblem)
        /// The file is up, and it may or may not have been kept.
        case unconfirmed(ProofKind, evidence: UUID)
    }

    private(set) var phase = Phase.idle
    let location: SafeWrite<DeviceFix, UUID>
    private(set) var isLocating = false

    @ObservationIgnored let correction: UUID
    let askedAt: Date?
    @ObservationIgnored private let current: @MainActor @Sendable () -> AttendanceCorrection?
    private var isRetired = false
    @ObservationIgnored private let context: HRFeatureContext
    @ObservationIgnored private let reload: @MainActor () async -> Void
    @ObservationIgnored private let media: any ProofConverting
    private let selections: ProofSelectionOwner
    private let modelLease = UUID()
    @ObservationIgnored private var consuming: UUID?
    @ObservationIgnored private var conversionTask: Task<Result<Data, ProofFault>, Never>?

    init(
        context: HRFeatureContext, correction: UUID, askedAt: Date?, media: any ProofConverting,
        selections: ProofSelectionOwner,
        current: @escaping @MainActor @Sendable () -> AttendanceCorrection?,
        reload: @escaping @MainActor () async -> Void
    ) {
        self.media = media
        self.selections = selections
        self.context = context
        self.correction = correction
        self.askedAt = askedAt
        self.current = current
        self.reload = reload
        let api = context.ownAPI(.attendance, requiring: [.correctionProof]) {
            guard let row = current(), row.id == correction, row.status == .pending,
                  askedAt != nil else { return false }
            return row.evidence?.askedAt == askedAt
        }
        location = SafeWrite.readingFirst(
            landed: { _ in
                switch await api.myCorrections(context.scope) {
                case let .success(rows):
                    guard let row = rows.first(where: { $0.id == correction }), let evidence = row.evidence,
                          evidence.askedAt == askedAt else { return .failure(APIProblem(.conflict)) }
                    if evidence.received.contains(.location) { return .success(correction) }
                    return row.status == .pending && evidence.missing.contains(.location)
                        ? .success(nil) : .failure(APIProblem(.conflict))
                case let .failure(problem): return .failure(problem)
                }
            },
            send: { fix, key in
                await api.sendCorrectionLocation(context.scope, key: key, id: correction, fix: fix)
            }
        )
        _ = context.onRetirement { [weak self] in self?.retire() }
    }

    var isCurrentRequest: Bool {
        guard !isRetired, context.admitsOwn(.attendance, requiring: [.correctionProof]), let row = current(),
              row.id == correction, row.status == .pending, askedAt != nil else { return false }
        return row.evidence?.askedAt == askedAt
    }

    func retire() {
        isRetired = true
        invalidateSelection()
        location.retire()
        phase = .idle
        isLocating = false
    }

    private var api: LiveAPI {
        context.ownAPI(.attendance, requiring: [.correctionProof]) { [weak self] in self?.isCurrentRequest == true }
    }

    /// False while the server takes no proof, or this device cannot read its location.
    func canSend(_ proof: ProofKind) -> Bool {
        isCurrentRequest && current()?.evidence?.missing.contains(proof) == true
            && (proof != .location || context.checkin != nil)
    }

    var selection: ProofSelection? {
        guard selections.current?.modelLease == modelLease else { return nil }
        return selections.current
    }

    var isBusy: Bool {
        if selection != nil { return true }
        switch phase {
        case .preparing, .sending: return true
        default: break
        }
        return isLocating || location.isSending
    }

    /// Nothing else is sent while an earlier send is not settled.
    var isBlocked: Bool {
        if case .unconfirmed = phase {
            return true
        }
        return isBusy || selections.current != nil || location.unconfirmedDraft != nil
    }

    /// Reads first: the file is handed over again only when the records do not show this kind.
    func check() async {
        guard isCurrentRequest, case let .unconfirmed(proof, evidence) = phase else { return }
        phase = .sending(proof)
        let result = await api.myCorrections(context.scope)
        guard isCurrentRequest, !Task.isCancelled else { return }
        switch result {
        case let .success(rows):
            guard let row = rows.first(where: { $0.id == correction }), let request = row.evidence,
                  request.askedAt == askedAt else { await stop(.init(.conflict)); return }
            if request.received.contains(proof) {
                phase = .idle
                await reload()
            } else if row.status == .pending, request.missing.contains(proof) {
                await finish(proof, evidence)
            } else {
                await stop(.init(.conflict))
            }
        case let .failure(problem):
            phase = .unconfirmed(proof, evidence: evidence)
            note(problem)
        }
    }

    func sendLocation() async {
        guard canSend(.location), !isBlocked, let reader = context.checkin?.location else { return }
        phase = .idle
        location.clear()
        isLocating = true
        let answer = await reader.current()
        isLocating = false
        guard canSend(.location), !Task.isCancelled else { return }
        switch answer {
        case let .success(fix):
            await location.send(fix)
            guard isCurrentRequest, !Task.isCancelled else { return }
            if location.isSaved {
                await reload()
            } else if let problem = location.problem {
                note(problem)
                if problem.kind == .conflict {
                    await reload()
                }
            }
        case .failure(.denied): phase = .rejected("proof.location.denied")
        case .failure(.approximateOnly): phase = .rejected("proof.location.approximate")
        case .failure(.unavailable): phase = .rejected("proof.location.unavailable")
        }
    }

    func locationConfirmed() async {
        await reload()
    }

    private func stillAdmitted(_ selected: ProofSelection?) -> Bool {
        if let selected { return admits(selected) }
        return isCurrentRequest
    }

    private func finish(_ proof: ProofKind, _ evidence: UUID, selected: ProofSelection? = nil) async {
        guard stillAdmitted(selected) else { return }
        let client = selected.map { selectedAPI($0) } ?? api
        let result = await client.finishEvidence(context.scope, correction: correction, evidence: evidence)
        guard stillAdmitted(selected), !Task.isCancelled else {
            // A still-retained model may be waiting for a fresh record during this already
            // dispatched hand-over. Keep only its exact recovery handle, never another selection.
            if let selected, selection == selected, context.isCurrent(), !isRetired {
                phase = .unconfirmed(proof, evidence: evidence)
            }
            return
        }
        switch result {
        case .success:
            phase = .idle
            if let selected { endSelection(selected) }
            await reload()
        case let .failure(problem) where problem.leavesWriteUnconfirmed:
            phase = .unconfirmed(proof, evidence: evidence)
            note(problem)
        case let .failure(problem):
            await stop(problem)
        }
    }

    private func stop(_ problem: APIProblem) async {
        phase = .failed(problem)
        note(problem)
        if [.conflict, .notFound].contains(problem.kind) {
            await reload()
        }
    }

    private func note(_ problem: APIProblem) {
        context.noteEmployeeProblem(problem)
    }
}

extension CorrectionProofModel {
    /// Acquire before permission or presentation; even another correction card cannot begin now.
    func beginSelection(_ proof: ProofKind, source: ProofSelection.Source) -> ProofSelection? {
        guard canSend(proof), !isBlocked, proof != .location, let askedAt else { return nil }
        phase = .idle
        return selections.begin(
            correction: correction, askedAt: askedAt, kind: proof, source: source, modelLease: modelLease
        )
    }

    func admits(_ ticket: ProofSelection) -> Bool {
        selection == ticket && ticket.correction == correction && ticket.askedAt == askedAt
            && canSend(ticket.kind) && PrivateProofCopies.owner.isCurrent(ticket.files)
    }

    func mayPresent(_ ticket: ProofSelection) -> Bool {
        admits(ticket) && phase == .idle
    }

    /// Exactly one native delegate can claim a presentation, before reading its selected input.
    func claim(_ ticket: ProofSelection) -> Bool {
        guard mayPresent(ticket) else { return false }
        phase = .preparing(ticket.kind)
        return true
    }

    func presentationEnded(_ ticket: ProofSelection) {
        if selection == ticket, phase == .idle { endSelection(ticket) }
    }

    /// A refresh invalidates a picker or converter before the request is read again, not an already
    /// dispatched upload/hand-over whose result still has to settle.
    func invalidatePresentation() {
        if case .sending = phase { return }
        invalidateSelection()
    }

    private func invalidateSelection() {
        if let selection { endSelection(selection) }
    }

    private func endSelection(_ ticket: ProofSelection) {
        let wasCurrent = selection == ticket
        if wasCurrent {
            conversionTask?.cancel()
            conversionTask = nil
            consuming = nil
        }
        selections.end(ticket)
        guard wasCurrent else { return }
        switch phase {
        case .preparing, .sending: phase = .idle
        default: break
        }
    }

    func cameraRefused(_ ticket: ProofSelection) {
        guard admits(ticket), ticket.source == .camera, phase == .idle else { return }
        phase = .rejected("proof.camera.denied")
        endSelection(ticket)
    }

    /// A provider callback has only the immutable selection it started with.
    func choose(_ input: Result<SelectedProofInput, ProofFault>, for ticket: ProofSelection) async {
        guard selection == ticket else { selections.end(ticket); return }
        guard phase == .preparing(ticket.kind), consuming == nil else { return }
        defer { endSelection(ticket) }
        guard admits(ticket), !Task.isCancelled else { return }
        consuming = ticket.id
        switch input {
        case let .failure(fault):
            phase = .rejected(fault.rawValue)
        case let .success(file):
            guard file.lease == ticket.files, PrivateProofCopies.owner.admits(file) else {
                phase = .rejected(ProofFault.unreadable.rawValue)
                return
            }
            await convert(file, for: ticket)
        }
    }

    private func convert(_ input: SelectedProofInput, for ticket: ProofSelection) async {
        let isVideo = ticket.kind == .video
        let conversion = Task { [media] in
            isVideo ? await media.mp4(at: input.url, using: ticket.files) : await media.jpeg(at: input.url)
        }
        conversionTask = conversion
        let answer = await conversion.value
        guard admits(ticket), !Task.isCancelled else { return }
        conversionTask = nil
        switch answer {
        case let .success(data):
            let file = isVideo
                ? DocumentFile(name: "proof.mp4", contentType: "video/mp4", data: data)
                : DocumentFile(name: "proof.jpg", contentType: "image/jpeg", data: data)
            await sendPrepared(file, for: ticket)
        case let .failure(fault):
            phase = .rejected(fault.rawValue)
        }
    }

    private func selectedAPI(_ ticket: ProofSelection) -> LiveAPI {
        context.ownAPI(.attendance, requiring: [.correctionProof]) { [weak self] in self?.admits(ticket) == true }
    }

    func sendPrepared(_ file: DocumentFile, for ticket: ProofSelection) async {
        guard admits(ticket), phase == .preparing(ticket.kind), !Task.isCancelled else { return }
        defer { endSelection(ticket) }
        location.clear()
        phase = .sending(ticket.kind)
        let result = await selectedAPI(ticket).uploadEvidence(
            context.scope, correction: correction, proof: ticket.kind, file
        )
        guard admits(ticket), !Task.isCancelled else { return }
        switch result {
        case let .success(evidence): await finish(ticket.kind, evidence, selected: ticket)
        case let .failure(problem): await stop(problem)
        }
    }
}
