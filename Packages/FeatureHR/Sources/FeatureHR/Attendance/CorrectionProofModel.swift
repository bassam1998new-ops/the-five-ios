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
    @ObservationIgnored private let context: HRFeatureContext
    @ObservationIgnored private let reload: @MainActor () async -> Void
    @ObservationIgnored private let media: any ProofConverting

    init(
        context: HRFeatureContext, correction: UUID, media: any ProofConverting,
        reload: @escaping @MainActor () async -> Void
    ) {
        self.media = media
        self.context = context
        self.correction = correction
        self.reload = reload
        location = SafeWrite.readingFirst(
            landed: { _ in
                await context.api.myCorrections(context.scope).map { rows in
                    let received = rows.first { $0.id == correction }?.evidence?.received ?? []
                    return received.contains(.location) ? correction : nil
                }
            },
            send: { fix, key in
                await context.api.sendCorrectionLocation(context.scope, key: key, id: correction, fix: fix)
            }
        )
    }

    /// False while the server takes no proof, or this device cannot read its location.
    func canSend(_ proof: ProofKind) -> Bool {
        context.has(.correctionProof) && (proof != .location || context.checkin != nil)
    }

    var isBusy: Bool {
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
        return isBusy || location.unconfirmedDraft != nil
    }

    /// Takes a photo or video from the camera, Photos or Files, makes it fit, then sends it.
    func choose(_ url: URL, for proof: ProofKind) async {
        guard !isBlocked, proof != .location else { return }
        phase = .preparing(proof)
        #if canImport(Darwin)
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped {
                url.stopAccessingSecurityScopedResource()
            }
        }
        #endif
        let isVideo = proof == .video
        switch isVideo ? await media.mp4(at: url) : await media.jpeg(at: url) {
        case let .success(data):
            phase = .idle
            let file = isVideo
                ? DocumentFile(name: "proof.mp4", contentType: "video/mp4", data: data)
                : DocumentFile(name: "proof.jpg", contentType: "image/jpeg", data: data)
            await send(file, for: proof)
        case let .failure(fault):
            phase = .rejected(fault.rawValue)
        }
    }

    func cameraRefused() {
        phase = .rejected("proof.camera.denied")
    }

    func send(_ file: DocumentFile, for proof: ProofKind) async {
        guard !isBlocked else { return }
        location.clear()
        phase = .sending(proof)
        switch await context.api.uploadEvidence(context.scope, correction: correction, proof: proof, file) {
        case let .success(evidence): await finish(proof, evidence)
        case let .failure(problem): await stop(problem)
        }
    }

    /// Reads first: the file is handed over again only when the records do not show this kind.
    func check() async {
        guard case let .unconfirmed(proof, evidence) = phase else { return }
        phase = .sending(proof)
        switch await context.api.myCorrections(context.scope) {
        case let .success(rows):
            let received = rows.first { $0.id == correction }?.evidence?.received ?? []
            if received.contains(proof) {
                phase = .idle
                await reload()
            } else {
                await finish(proof, evidence)
            }
        case let .failure(problem):
            phase = .unconfirmed(proof, evidence: evidence)
            note(problem)
        }
    }

    func sendLocation() async {
        guard !isBlocked, let reader = context.checkin?.location else { return }
        phase = .idle
        location.clear()
        isLocating = true
        let answer = await reader.current()
        isLocating = false
        switch answer {
        case let .success(fix):
            await location.send(fix)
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

    private func finish(_ proof: ProofKind, _ evidence: UUID) async {
        switch await context.api.finishEvidence(context.scope, correction: correction, evidence: evidence) {
        case .success:
            phase = .idle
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
