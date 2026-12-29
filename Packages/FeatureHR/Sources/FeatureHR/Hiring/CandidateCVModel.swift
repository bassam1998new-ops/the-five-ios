import CoreNetwork
import Foundation
import Observation

/// Owns only the unique protected folder for one open, even if that open is retired mid-download.
private final class CandidateCVPreviewFlight: Sendable {
    let id = UUID()
    let folder = DocumentPreviewFile.folder()

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }
}

/// One candidate's CV. No bytes or signed URL survive navigation. Scope retirement clears every registration.
@MainActor
@Observable
final class CandidateCVModel {
    let candidate: UUID
    let rights = LiveLoad<CandidateCVRights>()
    let write: SafeWrite<CandidateCVRegistration, UUID>
    @ObservationIgnored private weak var parent: CandidatesModel?
    private var registration: CandidateCVRegistration?
    private var generation = UUID()
    private var rightsEpoch = UUID()
    private var rightsGeneration: UUID?
    private var parentDetailRead: UUID?
    private var previewFlight: CandidateCVPreviewFlight?
    private var previewOwner: CandidateCVPreviewFlight?
    private var isUploading = false
    private var active = false
    private(set) var file: DocumentFile?
    private(set) var validation: String?
    private(set) var problem: APIProblem?
    private(set) var attached = false
    private(set) var checkedAfterAttach = false
    var previewURL: URL? {
        didSet {
            if oldValue != nil, oldValue != previewURL { previewOwner = nil }
        }
    }

    init(parent: CandidatesModel, candidate: UUID) {
        self.parent = parent
        self.candidate = candidate
        write = SafeWrite { [api = parent.api, scope = parent.scope] draft, key in
            await api.attachCandidateCV(scope, key: key, draft)
        }
    }

    private var isCurrentRecord: Bool {
        parentDetailRead == nil && parent?.context.isCurrent() == true && parent?.detail.problem == nil
            && parent?.detail.isLoading == false && parent?.detail.value?.candidate.id == candidate
    }

    private var isRecordVisible: Bool {
        active && isCurrentRecord
    }

    var needsRightsRefresh: Bool {
        isCurrentRecord && rights.value == nil && rights.problem == nil && !rights.isLoading
    }

    var pendingPreviewFolder: URL? {
        previewFlight?.folder
    }

    var canOpen: Bool {
        isRecordVisible && rightsGeneration == rightsEpoch && rights.problem == nil && rights.value?.canOpen == true
    }

    var canUpload: Bool {
        isRecordVisible && rightsGeneration == rightsEpoch && parent?.uploadsEnabled == true && rights.problem == nil
            && rights.value?.canUpload == true && parent?.detail.value?.candidate.isArchived == false
    }

    var canChoose: Bool {
        canUpload && !isBusy && write.unconfirmedDraft == nil
    }

    var isBusy: Bool {
        isUploading || previewFlight != nil
    }

    func activate() async {
        guard isCurrentRecord, !Task.isCancelled else { return }
        active = true
        await load()
    }

    /// A parent opening an already active candidate may already have refreshed the same CV rights.
    func activateIfNeeded() async {
        guard !rights.isLoading, rights.problem == nil else { return }
        if isRecordVisible, rightsGeneration == rightsEpoch, rights.value != nil { return }
        await activate()
    }

    func load() async {
        _ = await refreshRights()
    }

    private func ownsRightsRead(_ ticket: UUID) -> Bool {
        rightsEpoch == ticket && isRecordVisible && !Task.isCancelled
    }

    @discardableResult
    func invalidateRights() -> UUID {
        rightsEpoch = UUID()
        rightsGeneration = nil
        previewFlight = nil
        previewURL = nil
        previewOwner = nil
        rights.retire()
        return rightsEpoch
    }

    func beginParentDetailRead() -> UUID {
        let ticket = invalidateRights()
        parentDetailRead = ticket
        return ticket
    }

    @discardableResult
    func finishParentDetailRead(_ ticket: UUID) -> Bool {
        guard parentDetailRead == ticket else { return false }
        parentDetailRead = nil
        return rightsEpoch == ticket
    }

    func reloadAfterParentDetail(_ ticket: UUID) async {
        guard ownsRightsRead(ticket) else { return }
        await load()
    }

    private func refreshRights() async -> UUID? {
        // Even a refresh of the same candidate withdraws the older rights and any pending preview immediately.
        guard parentDetailRead == nil else { return nil }
        let ticket = invalidateRights()
        guard isRecordVisible, let parent, !Task.isCancelled else { return nil }
        let access = parent.api.workToolsAdmitted { [weak self] in self?.ownsRightsRead(ticket) == true }
        let failure = await rights.load(fresh: true) { [scope = parent.scope, candidate] in
            await access.candidateCVRights(scope, id: candidate)
        }
        guard ownsRightsRead(ticket) else { return nil }
        if let failure {
            await note(failure)
            return nil
        }
        guard let value = rights.value else { return nil }
        rightsGeneration = ticket
        if !value.canUpload { clearFile() }
        if attached { checkedAfterAttach = true }
        return ticket
    }

    func choose(_ url: URL) {
        guard canChoose else { return }
        clearFile()
        guard CandidateCVKind(rawValue: url.pathExtension.lowercased()) != nil else {
            validation = "cv.invalidType"
            return
        }
        switch PickedFile.read(url, limit: CandidateCVKind.limit, accepted: .register) {
        case let .success(picked):
            choose(picked)
        case .failure(.invalidType): validation = "cv.invalidType"
        case .failure(.unreadable): validation = "cv.unreadable"
        case .failure(.tooLarge): validation = "cv.tooLarge"
        }
    }

    /// Also used by synthetic tests without selecting a real personal file.
    func choose(_ picked: DocumentFile) {
        guard canChoose else { return }
        clearFile()
        guard CandidateCVKind(file: picked) != nil else {
            validation = picked.data.count > CandidateCVKind.limit ? "cv.tooLarge" : "cv.invalidType"
            return
        }
        file = picked
    }

    func cancelSelection() {
        guard !isBusy, write.unconfirmedDraft == nil else { return }
        clearFile()
    }

    /// Upload and registration are separate. After an uncertain registration the same key and
    /// storage path are retried; no new file can be selected until the answer is known.
    func upload() async {
        guard !isBusy, canUpload, !attached, let parent,
              file != nil || write.unconfirmedDraft != nil else { return }
        let ticket = generation
        isUploading = true
        defer {
            if generation == ticket { isUploading = false }
        }
        problem = nil
        validation = nil
        await load()
        guard generation == ticket, canUpload, !Task.isCancelled,
              await prepareRegistration(parent, ticket: ticket) else { return }
        // Recheck the exact current candidate again after the storage PUT.
        await load()
        guard generation == ticket, canUpload, !Task.isCancelled,
              let registration, registration.candidateID == candidate else { return }
        let receipt = await write.send(registration)
        guard generation == ticket, !Task.isCancelled else { return }
        if let failure = write.problem {
            if !failure.leavesWriteUnconfirmed, failure.kind == .invalid {
                clearFile()
                validation = "cv.serverInvalid"
            }
            await note(failure)
            return
        }
        if write.isSaved {
            attached = receipt == candidate
            self.registration = nil
            file = nil
            await load()
            guard generation == ticket else { return }
            checkedAfterAttach = rightsGeneration == rightsEpoch && rights.problem == nil && rights.value != nil
        }
    }

    private func prepareRegistration(_ parent: CandidatesModel, ticket: UUID) async -> Bool {
        guard generation == ticket, canUpload, !Task.isCancelled else { return false }
        guard registration == nil else { return true }
        guard let file else { return false }
        switch await parent.api.uploadCandidateCV(parent.scope, id: candidate, file) {
        case let .success(found) where generation == ticket && active && !Task.isCancelled:
            registration = found
            return true
        case .success:
            return false
        case let .failure(failure):
            guard generation == ticket else { return false }
            await note(failure)
            return false
        }
    }

    private func note(_ failure: APIProblem) async {
        problem = failure
        if failure.removesAccess || failure.kind == .notFound {
            retire()
            rights.retire(failure)
            problem = failure
        }
        await parent?.tell(failure)
    }

    private func clearFile() {
        file = nil
        registration = nil
        validation = nil
        problem = nil
        attached = false
        checkedAfterAttach = false
        write.retire()
    }

    /// Navigating back drops local bytes and preview. A pending attachment keeps only its
    /// same-candidate registration and key while the same workspace model is alive.
    func pause() {
        active = false
        parentDetailRead = nil
        invalidateRights()
        file = nil
        if !write.isSending, write.unconfirmedDraft == nil {
            generation = UUID()
            isUploading = false
            clearFile()
        }
    }

    func retire() {
        generation = UUID()
        active = false
        isUploading = false
        parentDetailRead = nil
        invalidateRights()
        clearFile()
    }
}

extension CandidateCVModel {
    private func admitsPreview(_ flight: UUID, rights ticket: UUID) -> Bool {
        previewFlight?.id == flight && rightsGeneration == ticket && canOpen && !Task.isCancelled
    }

    /// Explicitly requests one audited link. The short-lived address never appears in the view.
    func open() async {
        guard !isBusy, canOpen, let parent else { return }
        problem = nil
        guard let ticket = await refreshRights(), rightsGeneration == ticket, canOpen,
              !isBusy, !Task.isCancelled else { return }
        let flight = CandidateCVPreviewFlight()
        let flightID = flight.id
        previewFlight = flight
        defer {
            if previewFlight?.id == flightID { previewFlight = nil }
        }
        let access = parent.api.workToolsAdmitted { [weak self] in
            self?.admitsPreview(flightID, rights: ticket) == true
        }
        switch await access.candidateCVLink(parent.scope, id: candidate) {
        case let .success(link):
            guard admitsPreview(flightID, rights: ticket) else { return }
            await download(link, access: access, flight: flight, rights: ticket)
        case let .failure(failure):
            guard admitsPreview(flightID, rights: ticket) else { return }
            await note(failure)
        }
    }

    private func download(
        _ link: DocumentLink, access: LiveAPI, flight: CandidateCVPreviewFlight, rights ticket: UUID
    ) async {
        guard let parent, admitsPreview(flight.id, rights: ticket) else { return }
        let result = await access.candidateCVData(parent.scope, link)
        if case .success = result, await !access.documentScopeIsCurrent(parent.scope) {
            guard admitsPreview(flight.id, rights: ticket) else { return }
            await note(APIProblem(.signedOut))
            return
        }
        // No await between the last current-rights check, generation-protected write and publication.
        guard admitsPreview(flight.id, rights: ticket) else { return }
        switch result {
        case let .success(data):
            do {
                let url = try DocumentPreviewFile.write(data, named: link.filename, in: flight.folder)
                previewOwner = flight
                previewURL = url
            } catch {
                problem = APIProblem(.unreachable)
            }
        case let .failure(failure):
            await note(failure)
        }
    }
}
