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
    private(set) var isRetired = false
    @ObservationIgnored private var previewTicket = UUID()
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
        context.onRetirement { [weak self] in self?.retire() }
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    var copy: DinaCopy {
        DinaCopy(language: context.language)
    }

    private var admitted: Bool {
        !isRetired && context.has(.dina)
    }

    private var api: LiveAPI {
        context.api.dinaAdmitted { [weak self] in self?.admitted == true }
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
        admitted && !files.isLoading && files.problem == nil && files.value?.contains(file) == true && file.canPreview
    }

    func canOpen(_ file: DinaFile) -> Bool {
        openingID == nil && isCurrent(file)
    }

    func load() async {
        guard admitted else { return }
        let api = api
        if let problem = await files.load({ [context] in await api.dinaFiles(context.scope) }) {
            guard admitted, !Task.isCancelled else { return }
            note(problem)
        }
        if let previewedFile, !isCurrent(previewedFile) {
            closePreview()
        }
    }

    func open(_ file: DinaFile) async {
        guard canOpen(file) else { return }
        let ticket = UUID()
        previewTicket = ticket
        openingID = file.id
        openProblem = nil
        defer { if previewTicket == ticket { openingID = nil } }

        // Confirm the exact row immediately before issuing a link, then again after fetching bytes.
        await load()
        guard previewTicket == ticket, isCurrent(file), !Task.isCancelled else { return }
        let api = context.api.dinaAdmitted { [weak self] in
            guard let self else { return false }
            return admitted && previewTicket == ticket && isCurrent(file)
        }
        switch await api.downloadedDinaArtifact(context.scope, file: file) {
        case let .success(payload):
            guard previewTicket == ticket, admitted, !Task.isCancelled else { return }
            await load()
            guard previewTicket == ticket, isCurrent(file), !Task.isCancelled else { return }
            do {
                previewURL = try DocumentPreviewFile.write(payload.data, named: payload.name, in: folder)
                previewedFile = file
            } catch {
                openProblem = APIProblem(.unreachable)
            }
        case let .failure(problem):
            guard previewTicket == ticket, isCurrent(file), !Task.isCancelled else { return }
            openProblem = problem
            note(problem)
        }
    }

    /// The temporary file and pending download lease go away together on background or retirement.
    func closePreview() {
        previewTicket = UUID()
        openingID = nil
        previewURL = nil
    }

    /// The Dina workspace may retire locally before the HR shell retires its route lease.
    /// Discard this model's exact in-flight preview and already returned files synchronously.
    func retire(_ problem: APIProblem = APIProblem(.signedOut)) {
        guard !isRetired else { return }
        isRetired = true
        closePreview()
        clearFilter()
        openProblem = nil
        files.retire(problem)
    }

    private func note(_ problem: APIProblem) {
        guard [.signedOut, .denied, .updateRequired, .notAvailable].contains(problem.kind) else { return }
        retire(problem)
        context.report(problem)
    }
}
