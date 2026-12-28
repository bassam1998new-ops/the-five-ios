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
    @ObservationIgnored private var flight: UUID?
    @ObservationIgnored private var scopedFlight: UUID?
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

    func invalidateDossier() {
        flight = nil
        openingID = nil
        url = nil
        failedID = nil
        problem = nil
        try? FileManager.default.removeItem(at: folder)
    }

    func openSelectedDocument(
        _ id: UUID, using access: PersonDossierAccess, stillListed: @escaping @MainActor @Sendable () -> Bool
    ) async {
        guard openingID == nil, stillListed() else { return }
        let current = UUID()
        flight = current
        openingID = id
        problem = nil
        failedID = nil
        defer {
            if flight == current {
                flight = nil
                openingID = nil
            }
        }
        let result = await access.download(id, stillListed: stillListed)
        // The original document preview also rechecks the actual session owner before its private write.
        if case .success = result, await !api.documentScopeIsCurrent(scope) {
            guard flight == current, stillListed(), !Task.isCancelled else { return }
            failed(APIProblem(.signedOut), id: id)
            return
        }
        // Final local check, private write and publication are one uninterrupted MainActor segment.
        // A stale same-name flight never writes or deletes the next flight's copy.
        guard flight == current, stillListed(), !Task.isCancelled else { return }
        switch result {
        case let .success(file):
            if let copy = try? DocumentPreviewFile.write(file.data, named: file.name, in: folder) {
                url = copy
                presentedID = id
            } else {
                failed(APIProblem(.unreachable), id: id)
            }
        case let .failure(problem):
            failed(problem, id: id)
        }
    }

    private func failed(_ failure: APIProblem, id: UUID) {
        problem = failure
        failedID = id
        if [.signedOut, .denied, .updateRequired].contains(failure.kind) { report(failure) }
    }

    /// Retire only this preview and its in-flight publication, never another model or saved file.
    func invalidateScoped() {
        scopedFlight = nil
        openingID = nil
        url = nil
        problem = nil
        failedID = nil
        try? FileManager.default.removeItem(at: folder)
    }

    func openScopedDocument(
        _ id: UUID, using access: LiveAPI, stillCurrent: @escaping @MainActor () -> Bool
    ) async {
        await openScopedFile(id, stillCurrent: stillCurrent) { await access.downloadedDocument(scope, id: id) }
    }

    func openScopedProof(
        _ id: UUID, using access: LiveAPI, link: () async -> Result<DocumentLink, APIProblem>,
        stillCurrent: @escaping @MainActor () -> Bool
    ) async {
        await openScopedFile(id, stillCurrent: stillCurrent) {
            switch await link() {
            case let .success(link):
                guard stillCurrent(), !Task.isCancelled else { return .failure(APIProblem(.signedOut)) }
                return await access.reviewedRequestProof(scope, link)
            case let .failure(problem): return .failure(problem)
            }
        }
    }

    private func openScopedFile(
        _ id: UUID, stillCurrent: @escaping @MainActor () -> Bool,
        read: () async -> Result<DocumentFile, APIProblem>
    ) async {
        guard openingID == nil, stillCurrent() else { return }
        let ticket = UUID()
        scopedFlight = ticket
        openingID = id
        problem = nil
        failedID = nil
        defer {
            if scopedFlight == ticket { openingID = nil; scopedFlight = nil }
        }
        let result = await read()
        guard scopedFlight == ticket, stillCurrent(), !Task.isCancelled else { return }
        if case .success = result, await !api.documentScopeIsCurrent(scope) {
            guard scopedFlight == ticket, stillCurrent(), !Task.isCancelled else { return }
            scopedFailure(APIProblem(.signedOut), id: id)
            return
        }
        // No await between the final local fence and atomic protected write/publication.
        guard scopedFlight == ticket, stillCurrent(), !Task.isCancelled else { return }
        switch result {
        case let .success(file):
            if let copy = try? DocumentPreviewFile.write(file.data, named: file.name, in: folder) {
                url = copy
                presentedID = id
            } else {
                scopedFailure(APIProblem(.unreachable), id: id)
            }
        case let .failure(problem): scopedFailure(problem, id: id)
        }
    }

    private func scopedFailure(_ failure: APIProblem, id: UUID) {
        problem = failure
        failedID = id
        if [.signedOut, .denied, .updateRequired].contains(failure.kind) { report(failure) }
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
            failed(failure, id: id)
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
