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
public final class PersonModel {
    public let context: HRFeatureContext
    public let id: UUID
    public let record = LiveLoad<PersonRecord>()
    public let access: PersonAccessModel
    public let write: SafeWrite<PersonStatus, UUID>
    /// The copy key for the change the server confirmed last.
    public private(set) var savedKey: String?
    /// Kept here, so an edit whose answer is unknown survives leaving the page.
    private(set) var form: PersonFormModel?
    /// Kept here, so an upload whose answer is unknown survives leaving the page.
    private(set) var documentUpload: DocumentUploadModel?
    private var sent: PersonStatus?
    @ObservationIgnored private let onSaved: @MainActor () async -> Void

    public init(context: HRFeatureContext, id: UUID, onSaved: @escaping @MainActor () async -> Void = {}) {
        self.context = context
        self.id = id
        self.onSaved = onSaved
        access = PersonAccessModel(context: context, id: id)
        write = SafeWrite { status, key in
            await context.api.setPersonStatus(context.scope, key: key, id: id, status)
        }
    }

    /// The server's answer for this record.
    public var canEdit: Bool {
        record.value?.canEdit == true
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
        guard context.space == .management, context.can(.management(.people)),
              record.value?.id == id, record.problem == nil
        else { return [.overview] }
        var areas: [PersonRecordArea] = [.overview]
        if context.has(.leave), context.can(.management(.leaves)) { areas.append(.leaves) }
        if context.has(.documents), context.can(.management(.documents)) { areas.append(.documents) }
        return areas
    }

    /// The remaining links are to other modules, not the person's Leave and Documents sections.
    public var relatedPages: [HRSpaceDestination] {
        let pages: [ManagementSpaceDestination] = [.attendance, .assets]
        return pages.map(HRSpaceDestination.management).filter(context.can)
    }

    var canUploadDocument: Bool {
        context.may(.uploadEmployeeDocuments)
    }

    func beginDocumentUpload() {
        guard canUploadDocument, documentUpload == nil else { return }
        documentUpload = DocumentUploadModel(context: context, for: id)
    }

    func endDocumentUpload() {
        if documentUpload?.write.unconfirmedDraft == nil {
            documentUpload = nil
        }
    }

    public func load() async {
        await context.noteEmployeeProblem(record.load { await context.api.person(context.scope, id: id) })
        if record.value != nil {
            await access.load()
        }
    }

    /// An edit still waiting for its answer is kept, with what was typed.
    public func beginEdit() {
        guard canEdit, !isLocked, let person = record.value, form?.isLocked != true else { return }
        write.clear()
        savedKey = nil
        form = PersonFormModel(context: context, person: person) { [weak self] in await self?.detailsSaved() }
    }

    public func setStatus(_ status: PersonStatus) async {
        guard !isLocked, statusChoices.contains(status) else { return }
        savedKey = nil
        sent = status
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
        savedKey = sent.map { "saved.\(PeopleCopy.key($0))" }
        await load()
        await onSaved()
    }

    private func detailsSaved() async {
        savedKey = "saved.details"
        await load()
        await onSaved()
    }
}
