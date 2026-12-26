import CoreAuth
import CoreNetwork
import Foundation
import Observation

/// A stored file opened from a short-lived link and shown from a copy that lasts only while it is looked at.
@MainActor
@Observable
final class RemoteFilePreview {
    private(set) var openingID: UUID?
    private(set) var problem: APIProblem?
    /// The file the problem is about.
    private(set) var failedID: UUID?
    private(set) var presentedID: UUID?
    /// The temporary copy. It is removed as soon as the preview lets go of it.
    var url: URL? {
        didSet {
            if let oldValue, oldValue != url {
                try? FileManager.default.removeItem(at: oldValue)
            }
            if url == nil {
                presentedID = nil
            }
        }
    }

    private let folder = DocumentPreviewFile.folder()
    @ObservationIgnored let api: LiveAPI
    @ObservationIgnored let scope: SessionScope
    @ObservationIgnored private let report: @MainActor (APIProblem) -> Void

    init(api: LiveAPI, scope: SessionScope, report: @escaping @MainActor (APIProblem) -> Void) {
        self.api = api
        self.scope = scope
        self.report = report
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    func open(_ id: UUID, link: () async -> Result<DocumentLink, APIProblem>) async {
        await openFile(id) { await fetch(link()) }
    }

    func openDocument(_ id: UUID, stillListed: () -> Bool) async {
        await openFile(id) {
            switch await api.downloadedDocument(scope, id: id) {
            case let .success(file):
                guard await api.documentScopeIsCurrent(scope) else { return .failure(APIProblem(.signedOut)) }
                guard stillListed() else { return .failure(APIProblem(.notFound)) }
                guard let copy = try? DocumentPreviewFile.write(file.data, named: file.name, in: folder) else {
                    return .failure(APIProblem(.unreachable))
                }
                return .success(copy)
            case let .failure(problem): return .failure(problem)
            }
        }
    }

    private func openFile(_ id: UUID, fetch: () async -> Result<URL, APIProblem>) async {
        guard openingID == nil else { return }
        openingID = id
        problem = nil
        failedID = nil
        defer { openingID = nil }
        let result = await fetch()
        if Task.isCancelled {
            if case let .success(copy) = result {
                try? FileManager.default.removeItem(at: copy)
            }
            return
        }
        switch result {
        case let .success(copy):
            url = copy
            presentedID = id
        case let .failure(failure):
            problem = failure
            failedID = id
            if [.signedOut, .denied, .updateRequired].contains(failure.kind) {
                report(failure)
            }
        }
    }

    private func fetch(_ link: Result<DocumentLink, APIProblem>) async -> Result<URL, APIProblem> {
        let found: DocumentLink
        switch link {
        case let .success(value): found = value
        case let .failure(problem): return .failure(problem)
        }
        switch await api.documentData(scope, found) {
        case let .success(data):
            guard let copy = try? DocumentPreviewFile.write(data, named: found.filename, in: folder) else {
                return .failure(APIProblem(.unreachable))
            }
            return .success(copy)
        case let .failure(problem): return .failure(problem)
        }
    }
}
