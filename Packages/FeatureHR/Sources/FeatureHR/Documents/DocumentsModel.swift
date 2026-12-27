import CoreNetwork
import Foundation
import Observation

/// Whose documents a page lists.
enum DocumentsAudience {
    case mine
    case everyone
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
final class DocumentsModel {
    let context: HRFeatureContext
    let audience: DocumentsAudience
    private(set) var documents = LiveLoad<[EmployeeDocument]>()
    private var isBackgrounded = false
    @ObservationIgnored private var ownPreviewTicket = UUID()
    /// Empty when the person may not see names, or they could not be read.
    private(set) var names: [UUID: String] = [:]
    var search = ""
    var kindFilter: DocumentKind?
    var statusFilter = DocumentStatusFilter.all
    let preview: RemoteFilePreview
    private let now: () -> Date

    init(context: HRFeatureContext, audience: DocumentsAudience, now: @escaping () -> Date = Date.init) {
        self.context = context
        self.audience = audience
        self.now = now
        preview = RemoteFilePreview(api: context.api, scope: context.scope, report: context.report)
        if audience == .mine { _ = context.onRetirement { [weak self] in self?.retireOwn() } }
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
        let owner = audience == .mine ? context.employeeID : nil
        // A personal page without an employee record would otherwise ask for everyone.
        guard audience == .everyone || (owner != nil && admitsOwn && !isBackgrounded) else { return }
        let load = documents
        let api: LiveAPI = if audience == .mine {
            context.ownAPI(.documents, requiring: [.documents]) { [weak self] in
                self?.admitsOwn == true && self?.isBackgrounded == false
            }
        } else { context.api }
        let problem = await load.load { await api.documents(context.scope, employeeID: owner) }
        guard documents === load, audience != .mine || (admitsOwn && !isBackgrounded) else { return }
        note(problem)
        if let presented = preview.presentedID,
           problem != nil || documents.value?.contains(where: { $0.id == presented }) != true {
            if audience == .mine { preview.invalidateScoped() } else { preview.url = nil }
        }
        if audience == .everyone, documents.value != nil {
            names = await context.peopleNames()
        }
    }

    func open(_ document: EmployeeDocument) async {
        guard documents.value?.contains(document) == true,
              audience == .everyone || document.employeeID == context.employeeID
        else { return }
        if audience == .mine {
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
