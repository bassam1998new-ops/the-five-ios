import CoreContracts
import CoreNetwork
import Foundation
import Observation

/// One person's record and the single change that may be under way for it.
@MainActor
@Observable
public final class PersonModel {
    public let context: HRFeatureContext
    public let id: UUID
    public let record = LiveLoad<PersonRecord>()
    public let write: SafeWrite<PersonChange, UUID>
    public let access: PersonAccessModel
    public var draft = PersonDraft()
    public private(set) var original = PersonDraft()
    /// The copy key for the change the server confirmed last.
    public private(set) var savedKey: String?
    /// Kept here, so an upload whose answer is unknown survives leaving the page.
    private(set) var documentUpload: DocumentUploadModel?
    private var sent: PersonChange?
    @ObservationIgnored private let onSaved: @MainActor () async -> Void

    public init(context: HRFeatureContext, id: UUID, onSaved: @escaping @MainActor () async -> Void = {}) {
        self.context = context
        self.id = id
        self.onSaved = onSaved
        access = PersonAccessModel(context: context, id: id)
        write = SafeWrite { change, key in
            await context.api.updatePerson(context.scope, key: key, id: id, change)
        }
    }

    /// The server's answer for this record.
    public var canEdit: Bool {
        record.value?.canEdit == true
    }

    public var isLocked: Bool {
        write.isSending || write.unconfirmedDraft != nil
    }

    public var isDirty: Bool {
        draft != original
    }

    public var change: PersonChange? {
        guard PersonDraft.Field.allCases.allSatisfy({ draft.error($0, from: original) == nil }) else { return nil }
        return draft.change(from: original)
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

    /// Other pages of this space that hold more about staff.
    public var relatedPages: [HRSpaceDestination] {
        let pages: [ManagementSpaceDestination] = [.leaves, .attendance, .documents, .assets]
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

    /// Keeps the typed fields while their fate is unknown.
    public func beginEdit() {
        guard !isLocked, let person = record.value else { return }
        write.clear()
        savedKey = nil
        original = PersonDraft(person)
        draft = original
    }

    public func discardEdit() {
        guard !isLocked else { return }
        write.clear()
        draft = original
    }

    public func save() async {
        guard canEdit || write.unconfirmedDraft != nil, let next = write.unconfirmedDraft ?? change else { return }
        await send(next)
    }

    public func setStatus(_ status: PersonStatus) async {
        guard !isLocked, statusChoices.contains(status) else { return }
        await send(PersonChange(status: status))
    }

    private func send(_ change: PersonChange) async {
        savedKey = nil
        sent = change
        await write.send(change)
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
        savedKey = sent?.status.map { "saved.\(PeopleCopy.key($0))" } ?? "saved.details"
        original = draft
        await load()
        await onSaved()
    }
}
