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
    private(set) var openingID: UUID?
    private(set) var openProblem: APIProblem?
    /// The temporary copy shown by the preview. It is removed as soon as the preview lets go of it.
    var previewURL: URL? {
        didSet {
            if let oldValue, oldValue != previewURL {
                try? FileManager.default.removeItem(at: oldValue)
            }
        }
    }

    private let folder = DocumentPreviewFile.folder()
    private let now: () -> Date

    init(context: HRFeatureContext, audience: DocumentsAudience, now: @escaping () -> Date = Date.init) {
        self.context = context
        self.audience = audience
        self.now = now
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    var today: String {
        WorkplaceTime.day(of: now())
    }

    var canUpload: Bool {
        audience == .mine && context.employeeID != nil && context.features.contains("uploads")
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
        if audience == .everyone, documents.value != nil {
            await loadNames()
        }
    }

    private func loadNames() async {
        guard context.features.contains("people"), context.can(.management(.people)) else { return }
        if case let .success(found) = await context.api.documentOwnerNames(context.scope) {
            names = found
        }
    }

    func open(_ document: EmployeeDocument) async {
        guard openingID == nil else { return }
        openingID = document.id
        openProblem = nil
        defer { openingID = nil }
        switch await fetch(document.id) {
        case let .success(url): previewURL = url
        case let .failure(problem):
            openProblem = problem
            note(problem)
        }
    }

    private func fetch(_ id: UUID) async -> Result<URL, APIProblem> {
        let link: DocumentLink
        switch await context.api.documentLink(context.scope, id: id) {
        case let .success(value): link = value
        case let .failure(problem): return .failure(problem)
        }
        switch await context.api.documentData(context.scope, link) {
        case let .success(data):
            do {
                return try .success(DocumentPreviewFile.write(data, named: link.filename, in: folder))
            } catch {
                return .failure(APIProblem(.unreachable))
            }
        case let .failure(problem): return .failure(problem)
        }
    }

    private func note(_ problem: APIProblem?) {
        guard let problem, [.signedOut, .denied, .updateRequired].contains(problem.kind) else { return }
        context.report(problem)
    }
}
