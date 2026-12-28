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
    let documents = LiveLoad<[EmployeeDocument]>()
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
    }

    var today: String {
        WorkplaceTime.day(of: now())
    }

    var canUpload: Bool {
        audience == .mine && context.employeeID != nil && context.has(.uploads)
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
        guard audience == .everyone || owner != nil else { return }
        await note(documents.load { [context] in await context.api.documents(context.scope, employeeID: owner) })
        if let presented = preview.presentedID, documents.value?.contains(where: { $0.id == presented }) != true {
            preview.url = nil
        }
        if audience == .everyone, documents.value != nil {
            names = await context.peopleNames()
        }
    }

    func open(_ document: EmployeeDocument) async {
        guard documents.value?.contains(document) == true,
              audience == .everyone || document.employeeID == context.employeeID
        else { return }
        await preview.openDocument(document.id) { [weak self] in
            self?.documents.value?.contains(document) == true
        }
    }

    private func note(_ problem: APIProblem?) {
        guard let problem, [.signedOut, .denied, .updateRequired].contains(problem.kind) else { return }
        context.report(problem)
    }
}
