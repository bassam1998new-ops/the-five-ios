import CoreContracts
import CoreNetwork
import Foundation
import Observation

/// The native record sections that have a genuinely supported, individually scoped read.
enum PersonRecordArea: String, CaseIterable {
    case overview, leaves, documents
}

/// One person's record and the single change that may be under way for it.
@MainActor
@Observable
public final class PersonModel: PersonDossierRetiring {
    public let context: HRFeatureContext
    public let id: UUID
    public private(set) var record = LiveLoad<PersonRecord>()
    public let access: PersonAccessModel
    let dossier: PersonDossierAdmission?
    private(set) var recordAdmission: PersonDossierAdmission?
    @ObservationIgnored private var recordTicket = UUID()
    @ObservationIgnored private lazy var statusWrite = makeStatusWrite()
    public var write: SafeWrite<PersonStatus, UUID> { statusWrite }
    @ObservationIgnored private var statusRecord: PersonRecord?
    /// The copy key for the change the server confirmed last.
    public private(set) var savedKey: String?
    /// Kept here, so an edit whose answer is unknown survives leaving the page.
    private(set) var form: PersonFormModel?
    /// Kept here, so an upload whose answer is unknown survives leaving the page.
    private(set) var documentUpload: DocumentUploadModel?
    private var sent: PersonStatus?
    @ObservationIgnored private let onSaved: @MainActor () async -> Void

    public init(
        context: HRFeatureContext, id: UUID, dossier: PersonDossierAdmission? = nil,
        onSaved: @escaping @MainActor () async -> Void = {}
    ) {
        self.context = context
        self.id = id
        self.dossier = dossier
        self.onSaved = onSaved
        access = PersonAccessModel(context: context, id: id, requiresDossier: dossier != nil)
        dossier?.follow(self)
        context.onRetirement { [weak self] in self?.retireDossier() }
    }

    func retireDossier() {
        recordTicket = UUID()
        recordAdmission?.retireDossier()
        recordAdmission = nil
        record = LiveLoad()
        write.retire()
        form = nil
        // The child retires its protected draft, but an already-started or unknown original
        // registration retains its exact handle and receipt rather than becoming a false refusal.
        if let documentUpload, !documentUpload.isBusy, documentUpload.write.unconfirmedDraft == nil {
            self.documentUpload = nil
        }
        savedKey = nil
        statusRecord = nil
        access.retireDossier()
    }

    private func makeStatusWrite() -> SafeWrite<PersonStatus, UUID> {
        SafeWrite { [weak self] status, key in
            guard let self, canEdit, let statusRecord, record.value == statusRecord,
                  sent == status else { return .failure(APIProblem(.denied)) }
            return await context.managementAPI.setPersonStatus(context.scope, key: key, id: id, status)
        }
    }

    /// The server's answer for this record.
    public var canEdit: Bool {
        context.isCurrent() && record.problem == nil && !record.isLoading && record.value?.id == id
            && record.value?.canEdit == true
    }

    public var isLocked: Bool {
        write.isSending || write.unconfirmedDraft != nil
    }

    public var statusChoices: [PersonStatus] {
        guard canEdit else { return [] }
        return switch record.value?.status {
        case .active: [.onLeave, .offboarded]
        case .onLeave: [.active, .offboarded]
        case .offboarded: [.active]
        case .other, nil: []
        }
    }

    /// The record itself admits only its verified subject and the independently allowed page.
    var recordAreas: [PersonRecordArea] {
        guard let admission = recordAdmission, verifiedRecord else { return [.overview] }
        var areas: [PersonRecordArea] = [.overview]
        if admission.allows(.leave) { areas.append(.leaves) }
        if admission.allows(.documents) { areas.append(.documents) }
        return areas
    }

    /// The remaining links are to other modules, not the person's Leave and Documents sections.
    public var relatedPages: [HRSpaceDestination] {
        let pages: [ManagementSpaceDestination] = [.attendance, .assets]
        return pages.map(HRSpaceDestination.management).filter(context.can)
    }

    private var verifiedRecord: Bool {
        record.value?.id == id && record.problem == nil && !record.isLoading
            && recordAdmission?.isCurrent == true
    }

    var canUploadDocument: Bool {
        verifiedRecord && recordAdmission?.allows(.upload) == true
    }

    func beginDocumentUpload() {
        guard dossier?.checkCurrent() == true, canUploadDocument, let recordAdmission,
              documentUpload == nil else { return }
        documentUpload = DocumentUploadModel(context: context, for: id, admission: recordAdmission)
    }

    func endDocumentUpload() {
        if let documentUpload, !documentUpload.isBusy, documentUpload.write.unconfirmedDraft == nil {
            self.documentUpload = nil
        }
    }

    public func load() async {
        // Older non-dossier callers keep the original Overview read, but cannot admit the new sections.
        guard context.isCurrent() else { return }
        guard let dossier else {
            await context
                .reportManagementProblem(record.load { await context.managementAPI.person(context.scope, id: id) })
            if record.value != nil { await access.load() }
            return
        }
        let current = UUID()
        recordTicket = current
        recordAdmission?.retireDossier()
        recordAdmission = nil
        guard dossier.checkCurrent() else {
            await record.load(fresh: true) { .failure(APIProblem(.denied)) }
            return
        }
        let scoped = context.api.personDossier(context.scope, employee: id) { [weak self] area in
            guard let self else { return false }
            return context.isCurrent() && recordTicket == current && dossier.allows(area)
        }
        let problem = await record.load(fresh: true) {
            let answer = await scoped.person()
            guard self.context.isCurrent(), dossier.checkCurrent(), self.recordTicket == current,
                  !Task.isCancelled
            else {
                return .failure(APIProblem(.denied))
            }
            return answer
        }
        guard context.isCurrent(), dossier.checkCurrent(), recordTicket == current, !Task.isCancelled else { return }
        context.noteEmployeeProblem(problem)
        if record.value?.id == id, problem == nil, dossier.isCurrent {
            let selected = dossier.selected(id)
            recordAdmission = selected
            await access.read(admission: selected)
        }
    }

    /// An edit still waiting for its answer is kept, with what was typed.
    public func beginEdit() {
        guard canEdit, !isLocked, let person = record.value, form?.isLocked != true else { return }
        write.clear()
        savedKey = nil
        form = PersonFormModel(
            context: context, person: person,
            stillCurrent: { [weak self] in self?.canEdit == true && self?.record.value == person },
            onSaved: { [weak self] in await self?.detailsSaved() }
        )
    }

    public func setStatus(_ status: PersonStatus) async {
        guard !isLocked, statusChoices.contains(status) else { return }
        savedKey = nil
        sent = status
        statusRecord = record.value
        await write.send(status)
        if write.isSaved {
            await confirmed()
        } else if case let .refused(problem) = write.phase {
            context.noteEmployeeProblem(problem)
            if [.conflict, .notFound, .denied].contains(problem.kind) {
                await load()
            }
        }
    }

    /// After the server's receipt, including one reached by checking again.
    public func confirmed() async {
        guard context.isCurrent() else { return }
        savedKey = sent.map { "saved.\(PeopleCopy.key($0))" }
        await load()
        await onSaved()
    }

    private func detailsSaved() async {
        guard context.isCurrent() else { return }
        savedKey = "saved.details"
        await load()
        await onSaved()
    }
}
