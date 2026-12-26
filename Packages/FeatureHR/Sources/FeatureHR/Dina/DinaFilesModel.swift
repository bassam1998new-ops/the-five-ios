import CoreNetwork
import Foundation
import Observation

@MainActor
@Observable
final class DinaFilesModel {
    enum Order: String, CaseIterable {
        case newest, oldest, name
    }

    let context: HRFeatureContext
    let files = LiveLoad<[DinaFile]>()
    var query = ""
    var kind: DinaFile.Kind?
    var order: Order = .newest
    private(set) var openingID: UUID?
    private(set) var openProblem: APIProblem?
    private var previewedFile: DinaFile?
    /// The temporary copy shown by the preview. It is removed as soon as the preview lets go of it.
    var previewURL: URL? {
        didSet {
            if let oldValue, oldValue != previewURL {
                try? FileManager.default.removeItem(at: oldValue)
            }
            if previewURL == nil { previewedFile = nil }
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

    private var search: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var hasFilter: Bool {
        !search.isEmpty || kind != nil
    }

    /// Search and sorting apply to the returned records only; they never fabricate a server folder or result.
    func visible(_ all: [DinaFile]) -> [DinaFile] {
        let locale = context.language.locale
        return all.filter { file in
            (kind == nil || file.kind == kind) && (search.isEmpty || file.name.range(
                of: search, options: [.caseInsensitive, .diacriticInsensitive], locale: locale
            ) != nil)
        }.sorted { first, second in
            switch order {
            case .newest where first.createdAt != second.createdAt: return first.createdAt > second.createdAt
            case .oldest where first.createdAt != second.createdAt: return first.createdAt < second.createdAt
            default:
                let comparison = first.name.compare(
                    second.name, options: [.caseInsensitive, .diacriticInsensitive, .numeric], locale: locale
                )
                if comparison != .orderedSame { return comparison == .orderedAscending }
                return first.id.uuidString < second.id.uuidString
            }
        }
    }

    func clearFilter() {
        query = ""
        kind = nil
    }

    private func isCurrent(_ file: DinaFile) -> Bool {
        !files.isLoading && files.problem == nil && files.value?.contains(file) == true && file.isReady
    }

    func canOpen(_ file: DinaFile) -> Bool {
        openingID == nil && isCurrent(file)
    }

    func load() async {
        if let problem = await files.load({ [context] in await context.api.dinaFiles(context.scope) }) {
            await note(problem)
        }
        if let previewedFile, !isCurrent(previewedFile) {
            previewURL = nil
        }
    }

    func open(_ file: DinaFile) async {
        guard canOpen(file) else { return }
        openingID = file.id
        openProblem = nil
        defer { openingID = nil }
        switch await fetch(file) {
        case let .success(payload):
            // A refresh may have removed or refused the file while the bytes were arriving.
            guard let (link, data) = payload, isCurrent(file), !Task.isCancelled else { return }
            do {
                previewURL = try DocumentPreviewFile.write(data, named: link.filename, in: folder)
                previewedFile = file
            } catch {
                openProblem = APIProblem(.unreachable)
            }
        case let .failure(problem):
            guard !Task.isCancelled else { return }
            openProblem = problem
            await note(problem)
        }
    }

    private func fetch(_ file: DinaFile) async -> Result<(DocumentLink, Data)?, APIProblem> {
        let link: DocumentLink
        switch await context.api.dinaFileLink(context.scope, id: file.id) {
        case let .success(value): link = value
        case let .failure(problem): return .failure(problem)
        }
        guard isCurrent(file), !Task.isCancelled else { return .success(nil) }
        switch await context.api.documentData(context.scope, link) {
        case let .success(data): return .success((link, data))
        case let .failure(problem): return .failure(problem)
        }
    }

    private func note(_ problem: APIProblem) async {
        guard [.signedOut, .denied, .updateRequired].contains(problem.kind) else { return }
        previewURL = nil
        clearFilter()
        // Retire an older list when the file-link or storage read refused this scope, not only on list failure.
        if files.value != nil || files.problem != problem {
            await files.load(fresh: true) { .failure(problem) }
        }
        context.report(problem)
    }
}
