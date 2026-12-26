import CoreNetwork
import Foundation
import Observation

/// One candidate's CV. No bytes or signed URL survive navigation. Scope retirement clears every registration.
@MainActor
@Observable
final class CandidateCVModel {
    let candidate: UUID
    let rights = LiveLoad<CandidateCVRights>()
    let write: SafeWrite<CandidateCVRegistration, UUID>
    @ObservationIgnored private weak var parent: CandidatesModel?
    private let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("five-cv-" + UUID().uuidString, isDirectory: true)
    private var registration: CandidateCVRegistration?
    private var generation = UUID()
    private var rightsGeneration: UUID?
    private var active = false
    private(set) var file: DocumentFile?
    private(set) var validation: String?
    private(set) var problem: APIProblem?
    private(set) var isBusy = false
    private(set) var attached = false
    private(set) var checkedAfterAttach = false
    var previewURL: URL? {
        didSet {
            if let oldValue, oldValue != previewURL {
                try? FileManager.default.removeItem(at: oldValue)
            }
        }
    }

    init(parent: CandidatesModel, candidate: UUID) {
        self.parent = parent
        self.candidate = candidate
        write = SafeWrite { [api = parent.api, scope = parent.scope] draft, key in
            await api.attachCandidateCV(scope, key: key, draft)
        }
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private var isRecordVisible: Bool {
        active && parent?.detail.problem == nil && parent?.detail.value?.candidate.id == candidate
    }

    var canOpen: Bool {
        isRecordVisible && rightsGeneration == generation && rights.problem == nil && rights.value?.canOpen == true
    }

    var canUpload: Bool {
        isRecordVisible && rightsGeneration == generation && parent?.uploadsEnabled == true && rights.problem == nil
            && rights.value?.canUpload == true && parent?.detail.value?.candidate.isArchived == false
    }

    var canChoose: Bool {
        canUpload && !isBusy && write.unconfirmedDraft == nil
    }

    func activate() async {
        active = true
        await load()
    }

    func load() async {
        guard isRecordVisible, let parent else { return }
        rightsGeneration = nil
        let ticket = generation
        let failure = await rights.load(fresh: true) { [api = parent.api, scope = parent.scope, candidate] in
            await api.candidateCVRights(scope, id: candidate)
        }
        guard generation == ticket, active, !Task.isCancelled else { return }
        if let failure {
            await note(failure)
        } else {
            rightsGeneration = generation
            if rights.value?.canUpload != true { clearFile() }
            if attached, rights.value != nil { checkedAfterAttach = true }
        }
        if rights.value?.canOpen != true {
            previewURL = nil
        }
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
        isBusy = true
        defer {
            if generation == ticket { isBusy = false }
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
            checkedAfterAttach = rightsGeneration == generation && rights.problem == nil && rights.value != nil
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

    /// Explicitly requests one audited link. The short-lived address never appears in the view.
    func open() async {
        guard !isBusy, canOpen, let parent else { return }
        let ticket = generation
        isBusy = true
        problem = nil
        previewURL = nil
        defer {
            if generation == ticket { isBusy = false }
        }
        await load()
        guard generation == ticket, canOpen, !Task.isCancelled else { return }
        switch await parent.api.candidateCVLink(parent.scope, id: candidate) {
        case let .success(link):
            guard generation == ticket, canOpen, !Task.isCancelled else { return }
            await download(link, ticket: ticket)
        case let .failure(failure):
            guard generation == ticket else { return }
            await note(failure)
        }
    }

    private func download(_ link: DocumentLink, ticket: UUID) async {
        guard let parent else { return }
        switch await parent.api.candidateCVData(parent.scope, link) {
        case let .success(data):
            guard generation == ticket, isRecordVisible, !Task.isCancelled else { return }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let url = folder.appendingPathComponent(DocumentPreviewFile.safeName(link.filename))
                var options: Data.WritingOptions = [.atomic]
                #if canImport(Darwin)
                options.insert(.completeFileProtection)
                #endif
                try data.write(to: url, options: options)
                previewURL = url
            } catch {
                problem = APIProblem(.unreachable)
            }
        case let .failure(failure):
            guard generation == ticket else { return }
            await note(failure)
        }
    }

    private func note(_ failure: APIProblem) async {
        problem = failure
        if failure.removesAccess || failure.kind == .notFound {
            retire()
            await rights.refuse(failure)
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
        rightsGeneration = nil
        previewURL = nil
        file = nil
        if !write.isSending, write.unconfirmedDraft == nil {
            generation = UUID()
            isBusy = false
            clearFile()
        }
    }

    func retire() {
        generation = UUID()
        rightsGeneration = nil
        active = false
        isBusy = false
        clearFile()
        previewURL = nil
    }
}
