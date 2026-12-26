import CoreNetwork
import Foundation
import Observation

@MainActor
@Observable
final class DinaFilesModel {
    let context: HRFeatureContext
    let files = LiveLoad<[DinaFile]>()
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

    init(context: HRFeatureContext) {
        self.context = context
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    var copy: DinaCopy {
        DinaCopy(language: context.language)
    }

    func load() async {
        if let problem = await files.load({ [context] in await context.api.dinaFiles(context.scope) }) {
            note(problem)
        }
    }

    func open(_ file: DinaFile) async {
        guard file.isReady, openingID == nil else { return }
        openingID = file.id
        openProblem = nil
        defer { openingID = nil }
        switch await fetch(file.id) {
        case let .success(url): previewURL = url
        case let .failure(problem):
            openProblem = problem
            note(problem)
        }
    }

    private func fetch(_ id: UUID) async -> Result<URL, APIProblem> {
        let link: DocumentLink
        switch await context.api.dinaFileLink(context.scope, id: id) {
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

    private func note(_ problem: APIProblem) {
        guard [.signedOut, .denied, .updateRequired].contains(problem.kind) else { return }
        if problem.kind != .updateRequired {
            previewURL = nil
        }
        context.report(problem)
    }
}
