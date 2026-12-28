import CoreAuth
import CoreNetwork
import Foundation
import Observation

/// What an employee sent for one correction, for the person who decides it. Nothing is kept longer
/// than it is looked at: a photo stays in memory, a video is a file only while its player is open.
@MainActor
@Observable
final class ProofReviewModel {
    enum Content: Equatable {
        case photo(Data)
        case video(URL)
        /// A recording the phone has no player for.
        case unplayable
    }

    struct Shown: Equatable, Identifiable {
        let id: UUID
        let content: Content
    }

    let correction: UUID
    private(set) var files = LiveLoad<[CorrectionProofFile]>()
    private(set) var shown: Shown?
    private(set) var openingID: UUID?
    private(set) var problem: APIProblem?

    @ObservationIgnored private let api: LiveAPI
    @ObservationIgnored private let scope: SessionScope
    @ObservationIgnored private let report: @MainActor (APIProblem) -> Void
    @ObservationIgnored private let isCurrent: @MainActor () -> Bool
    @ObservationIgnored private let copyFolder = ProofVideoCopy.folder.appendingPathComponent(UUID().uuidString)
    @ObservationIgnored private var retired = false
    /// Moves on when the page is left, so a late answer opens nothing.
    @ObservationIgnored private var ticket = 0

    init(
        correction: UUID, api: LiveAPI, scope: SessionScope, report: @escaping @MainActor (APIProblem) -> Void,
        isCurrent: @escaping @MainActor () -> Bool = { true }
    ) {
        self.correction = correction
        self.api = api
        self.scope = scope
        self.report = report
        self.isCurrent = isCurrent
    }

    /// The server has no file for this correction, or no longer has it.
    var isMissing: Bool {
        files.value?.isEmpty == true || files.problem?.kind == .notFound || problem?.kind == .notFound
    }

    func load() async {
        guard !retired, isCurrent() else { return }
        close()
        await note(files.load(fresh: true) { await api.correctionProof(scope, correction: correction) })
    }

    func open(_ file: CorrectionProofFile) async {
        guard !retired, isCurrent(), openingID == nil, files.problem == nil,
              files.value?.contains(where: { $0.id == file.id && $0.kind == file.kind }) == true
        else { return }
        close()
        let current = ticket
        openingID = file.id
        defer { if current == ticket { openingID = nil } }
        let result = await api.correctionProofData(scope, correction: correction, file: file.id)
        guard current == ticket, !retired, isCurrent(), !Task.isCancelled else { return }
        switch result {
        case let .success(data):
            do {
                shown = try Shown(id: file.id, content: content(data, of: file.kind))
            } catch {
                problem = APIProblem(.unreachable)
            }
        case let .failure(failure):
            problem = failure
            note(failure)
        }
    }

    func close() {
        ticket += 1
        shown = nil
        openingID = nil
        problem = nil
        ProofVideoCopy.remove(copyFolder)
    }

    func retire() {
        retired = true
        close()
        files = LiveLoad()
    }

    /// A company may keep photos from someone who decides, so a refusal here is not lost access.
    private func note(_ failure: APIProblem?) {
        if isCurrent(), let failure, [.signedOut, .updateRequired].contains(failure.kind) {
            report(failure)
        }
    }

    private func content(_ data: Data, of kind: CorrectionProofFile.Kind) throws -> Content {
        guard kind == .video else { return .photo(data) }
        // A WebM file, as a browser records it. iPhone's player does not open it.
        if data.starts(with: [0x1A, 0x45, 0xDF, 0xA3]) {
            return .unplayable
        }
        return try .video(ProofVideoCopy.write(data, in: copyFolder))
    }
}
