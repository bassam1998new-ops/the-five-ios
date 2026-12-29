import CoreNetwork
import Foundation
import Observation

/// Only the current selected asset/version owns these private pages. A bounded read is never all history.
@MainActor
@Observable
final class AssetCustodyHistoryModel {
    private let context: HRFeatureContext
    private var selected: Asset?
    @ObservationIgnored private var stillSelected: (@MainActor () -> Bool)?
    @ObservationIgnored private var generation = UUID()
    private var records: [AssetCustodyEvent]?
    private var pages = 0
    private(set) var selectionID: UUID?
    private(set) var nextOffset: Int?
    private(set) var isLoading = false
    private(set) var problem: APIProblem?
    private(set) var requiresParentRefresh = false
    private let pageLimit = 100
    private let maximumPages = 5

    init(context: HRFeatureContext) {
        self.context = context
        context.onRetirement { [weak self] in self?.clearSelection() }
    }

    var isCurrent: Bool {
        context.has(.assets) && selected != nil && stillSelected?() == true
    }

    var events: [AssetCustodyEvent]? { isCurrent ? records : nil }
    var isBounded: Bool { isCurrent && pages >= maximumPages && nextOffset != nil }
    var hasMore: Bool { isCurrent && nextOffset != nil && !isBounded && !requiresParentRefresh }

    func select(_ asset: Asset, stillSelected: @escaping @MainActor () -> Bool) {
        clearSelection()
        selected = asset
        self.stillSelected = stillSelected
        guard isCurrent else { clearSelection(); return }
        selectionID = UUID()
    }

    func reload() async {
        guard isCurrent, selectionID != nil else { return }
        generation = UUID()
        records = nil
        nextOffset = nil
        pages = 0
        problem = nil
        requiresParentRefresh = false
        isLoading = false
        await read(offset: 0)
    }

    func more() async {
        guard hasMore, !isLoading, let offset = nextOffset else { return }
        await read(offset: offset)
    }

    func clearSelection() {
        generation = UUID()
        selected = nil
        selectionID = nil
        stillSelected = nil
        records = nil
        pages = 0
        nextOffset = nil
        isLoading = false
        problem = nil
        requiresParentRefresh = false
    }

    private func read(offset: Int) async {
        guard isCurrent, let selected, !isLoading else { return }
        let ticket = UUID()
        generation = ticket
        isLoading = true
        problem = nil
        let access = context.api.workToolsAdmitted { [weak self] in
            guard let self else { return false }
            return isCurrent && generation == ticket
        }
        let result = await access.assetCustodyEvents(context.scope, for: selected, offset: offset, limit: pageLimit)
        guard generation == ticket else { return }
        guard isCurrent, !Task.isCancelled else { clearSelection(); return }
        isLoading = false
        switch result {
        case let .success(page):
            let previous = records ?? []
            guard page.assetID == selected.id, page.stamp == selected.stamp, page.offset == offset,
                  page.limit == pageLimit, Set(previous.map(\.id)).isDisjoint(with: page.events.map(\.id)),
                  previous.last.map({ last in page.events.first.map { $0.at <= last.at } ?? true }) ?? true
            else {
                discardPages(APIProblem(.unreachable))
                return
            }
            records = previous + page.events
            pages += 1
            // The server's consumed offset, never the count after a local filter or merge.
            nextOffset = page.nextOffset
        case let .failure(failure):
            if [.denied, .signedOut, .notFound, .notAvailable, .conflict, .updateRequired].contains(failure.kind) {
                discardPages(failure)
            } else {
                problem = failure
            }
            context.noteWorkProblem(failure)
        }
    }

    private func discardPages(_ failure: APIProblem) {
        records = nil
        nextOffset = nil
        pages = 0
        problem = failure
        requiresParentRefresh = true
    }
}
