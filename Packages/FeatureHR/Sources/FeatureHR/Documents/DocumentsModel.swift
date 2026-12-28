import CoreNetwork
import Foundation
import Observation

/// Whose documents a page lists.
enum DocumentsAudience: Equatable {
    case mine
    case everyone
    /// Exactly the employee on the verified People record, never a search of the company list.
    case person(UUID)
}

enum DocumentStatusFilter: String, CaseIterable {
    case all, valid, expiring, expired

    func admits(_ expiry: DocumentExpiry) -> Bool {
        switch self {
        case .all: true
        case .valid: expiry == .valid
        case .expiring:
            if case .expiring = expiry {
                true
            } else {
                false
            }
        case .expired: expiry == .expired
        }
    }
}

@MainActor
@Observable
final class DocumentsModel: PersonDossierRetiring {
    let context: HRFeatureContext
    let audience: DocumentsAudience
    private(set) var documents = LiveLoad<[EmployeeDocument]>()
    private let admission: PersonDossierAdmission?
    private let scoped: PersonDossierAccess?
    @ObservationIgnored private var readGeneration = UUID()
    private var isBackgrounded = false
    @ObservationIgnored private var ownPreviewTicket = UUID()
    /// Empty when the person may not see names, or they could not be read.
    private(set) var names: [UUID: String] = [:]
    var search = ""
    var kindFilter: DocumentKind?
    var statusFilter = DocumentStatusFilter.all
    let preview: RemoteFilePreview
    private let now: () -> Date

    init(
        context: HRFeatureContext, audience: DocumentsAudience, admission: PersonDossierAdmission? = nil,
        now: @escaping () -> Date = Date.init
    ) {
        self.context = context
        self.audience = audience
        self.now = now
        self.admission = admission
        if case let .person(id) = audience {
            scoped = context.api.personDossier(context.scope, employee: id) { area in
                admission?.employee == id && admission?.allows(area) == true
            }
        } else {
            scoped = nil
        }
        preview = RemoteFilePreview(api: context.api, scope: context.scope, report: context.report)
        admission?.follow(self)
        if audience == .mine { _ = context.onRetirement { [weak self] in self?.retireOwn() } }
    }

    func retireDossier() {
        guard scoped != nil else { return }
        readGeneration = UUID()
        documents = LiveLoad()
        preview.invalidateDossier()
    }

    var admitsOwn: Bool { context.admitsOwn(.documents, requiring: [.documents]) }

    var isBoundedOwnList: Bool { audience == .mine && (documents.value?.count ?? 0) >= 100 }

    func retireOwn() {
        guard audience == .mine else { return }
        ownPreviewTicket = UUID()
        documents = LiveLoad()
        preview.invalidateScoped()
        search = ""
    }

    func backgroundOwn() {
        guard audience == .mine else { return }
        isBackgrounded = true
        retireOwn()
    }

    func activateOwn() async {
        guard audience == .mine, isBackgrounded, admitsOwn else { return }
        isBackgrounded = false
        await load()
    }

    var today: String {
        WorkplaceTime.day(of: now())
    }

    var canUpload: Bool {
        audience == .mine && admitsOwn && !isBackgrounded && context.has(.uploads)
    }

    var personID: UUID? {
        if case let .person(id) = audience { return id }
        return nil
    }

    private var requestedEmployee: UUID? {
        switch audience {
        case .mine: context.employeeID
        case .everyone: nil
        case let .person(id): id
        }
    }

    private var admitsPerson: Bool {
        guard let personID else { return true }
        return admission?.employee == personID && admission?.allows(.documents) == true
    }

    /// The generated route returns at most the newest 100, without a total or continuation token.
    var isBoundedPersonList: Bool {
        personID != nil && (documents.value?.count ?? 0) >= 100
    }

    var rows: [EmployeeDocument] {
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let copy = DocumentsCopy(language: context.language)
        return (documents.value ?? []).filter { document in
            (kindFilter == nil || document.kind == kindFilter)
                && statusFilter.admits(expiry(of: document))
                && (text.isEmpty || [document.title, copy.kind(document.kind), names[document.employeeID] ?? ""]
                    .contains { $0.localizedStandardContains(text) })
        }
    }

    func expiry(of document: EmployeeDocument) -> DocumentExpiry {
        DocumentExpiry.of(document.expiryDay, today: today)
    }

    func load() async {
        if let scoped {
            await loadSelected(scoped)
            return
        }
        let owner = requestedEmployee
        // A personal page without an employee record would otherwise ask for everyone.
        guard audience == .everyone || (owner != nil && admitsOwn && !isBackgrounded) else { return }
        let load = documents
        let api: LiveAPI = if audience == .mine {
            context.ownAPI(.documents, requiring: [.documents]) { [weak self] in
                self?.admitsOwn == true && self?.isBackgrounded == false
            }
        } else { context.api }
        let problem = await load.load { await api.documents(context.scope, employeeID: owner) }
        guard !Task.isCancelled, documents === load,
              audience != .mine || (admitsOwn && !isBackgrounded) else { return }
        note(problem)
        if let presented = preview.presentedID {
            let stillListed = documents.value?.contains(where: { $0.id == presented }) == true
            if problem != nil || !stillListed {
                if audience == .mine { preview.invalidateScoped() } else { preview.url = nil }
            }
        }
        if audience == .everyone, documents.value != nil {
            names = await context.peopleNames()
        }
    }

    private func loadSelected(_ scoped: PersonDossierAccess) async {
        let current = UUID()
        readGeneration = current
        preview.invalidateDossier()
        guard admission?.checkCurrent() == true, admitsPerson else {
            await documents.load(fresh: true) { .failure(APIProblem(.denied)) }
            return
        }
        let problem = await documents.load(fresh: true) {
            let answer = await scoped.documents()
            guard admission?.checkCurrent() == true, admitsPerson, readGeneration == current, !Task.isCancelled else {
                return .failure(APIProblem(.denied))
            }
            return answer
        }
        guard admission?.checkCurrent() == true, admitsPerson, readGeneration == current,
              !Task.isCancelled else { return }
        note(problem)
    }

    func open(_ document: EmployeeDocument) async {
        guard admission?.checkCurrent() != false, admitsPerson, documents.value?.contains(document) == true,
              audience == .everyone || document.employeeID == requestedEmployee
        else { return }
        if let scoped {
            let current = readGeneration
            await preview.openSelectedDocument(document.id, using: scoped) { [weak self] in
                guard let self else { return false }
                return admission?.checkCurrent() == true && admitsPerson && readGeneration == current && !documents
                    .isLoading
                    && documents.value?.contains(document) == true
            }
        } else if audience == .mine {
            guard isCurrentOwn(document) else { return }
            let ticket = UUID()
            ownPreviewTicket = ticket
            // Read the exact current own list before admitting the selected signed download.
            await load()
            guard ownPreviewTicket == ticket, isCurrentOwn(document), !Task.isCancelled else { return }
            let api = context.ownAPI(.documents, requiring: [.documents]) { [weak self] in
                self?.ownPreviewTicket == ticket && self?.isCurrentOwn(document) == true
            }
            await preview.openScopedDocument(document.id, using: api) { [weak self] in
                self?.ownPreviewTicket == ticket && self?.isCurrentOwn(document) == true
            }
        } else {
            await preview.openDocument(document.id) { [weak self] in
                self?.documents.value?.contains(document) == true
            }
        }
    }

    private func isCurrentOwn(_ document: EmployeeDocument) -> Bool {
        admitsOwn && !isBackgrounded && documents.problem == nil && !documents.isLoading
            && document.employeeID == context.employeeID && documents.value?.contains(document) == true
    }

    private func note(_ problem: APIProblem?) {
        guard let problem, [.signedOut, .denied, .updateRequired].contains(problem.kind) else { return }
        context.report(problem)
    }
}
