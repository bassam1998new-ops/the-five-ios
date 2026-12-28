import CoreNetwork
import Foundation
import Observation

@MainActor
@Observable
final class AssetsModel {
    let context: HRFeatureContext
    private(set) var list = LiveLoad<AssetList>()
    let write = OnceWrite()
    struct Question: Equatable {
        let status: AssetStatus?
        let category: String?
        let holder: UUID?
    }

    var filter: AssetStatus?
    var filterCategory: String?
    var filterHolder: UUID?
    var question: Question { Question(status: filter, category: filterCategory, holder: filterHolder) }
    private(set) var categories: [String] = []
    var search = ""
    private(set) var names: [UUID: String] = [:]
    @ObservationIgnored private var loadedFilter: Question?

    init(context: HRFeatureContext) {
        self.context = context
        _ = context.onRetirement { [weak self] in self?.retire() }
    }

    private func retire() {
        list = LiveLoad()
        names = [:]
        categories = []
        filterHolder = nil
        filterCategory = nil
        loadedFilter = nil
    }

    var rows: [Asset] {
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return (list.value?.assets ?? []).filter { asset in
            text.isEmpty || [asset.name, asset.code, asset.category, asset.location, holderName(asset)]
                .compactMap(\.self).contains { $0.localizedStandardContains(text) }
        }
    }

    func holderName(_ asset: Asset) -> String? {
        asset.holderID.flatMap { names[$0] }
    }

    func load() async {
        guard context.isCurrent() else { retire(); return }
        let asked = question
        let fresh = loadedFilter != asked
        loadedFilter = asked
        let target = list
        await context.noteWorkProblem(target.load(fresh: fresh) { [context] in
            await context.currentWorkAPI.assets(
                context.scope, status: asked.status, category: asked.category, assignedEmployeeID: asked.holder
            )
        })
        guard context.isCurrent(), question == asked, target === list, target.problem == nil,
              let value = target.value else { names = [:]; return }
        if asked.category == nil { categories = Set(value.assets.compactMap(\.category)).sorted() }
        if value.canManage {
            let people = await context.peopleNames()
            if context.isCurrent(), question == asked, target === list { names = people }
        } else { names = [:] }
    }
}

/// One asset on screen. There is no route for a single asset, so it is found in the register again.
@MainActor
@Observable
final class AssetDetailModel {
    let context: HRFeatureContext
    let write: OnceWrite
    let history: AssetCustodyHistoryModel
    private(set) var asset: Asset
    private(set) var names: [UUID: String]
    private(set) var isArchived = false
    private(set) var isGone = false
    private(set) var canManage: Bool
    private(set) var isUnconfirmed = false
    private(set) var problem: APIProblem?
    private(set) var isLoading = false
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var historyVisible = false
    private let listChanged: @MainActor () async -> Void

    init(
        context: HRFeatureContext, asset: Asset, names: [UUID: String], canManage: Bool, write: OnceWrite = OnceWrite(),
        listChanged: @escaping @MainActor () async -> Void
    ) {
        self.context = context
        self.asset = asset
        self.write = write
        history = AssetCustodyHistoryModel(context: context)
        self.names = names
        self.canManage = canManage
        self.listChanged = listChanged
        _ = context.onRetirement { [weak self] in
            self?.generation = UUID()
            self?.closeHistory()
            self?.isLoading = false
            self?.isUnconfirmed = true
            self?.names = [:]
            self?.canManage = false
            self?.problem = APIProblem(.denied)
        }
    }

    func openHistory() { historyVisible = true }

    func closeHistory() {
        historyVisible = false
        history.clearSelection()
    }

    func reload() async {
        history.clearSelection()
        guard context.isCurrent(), !isArchived else { return }
        let ticket = UUID()
        generation = ticket
        isLoading = true
        isUnconfirmed = true
        canManage = false
        problem = nil
        defer { if generation == ticket { isLoading = false } }
        let api = context.currentWorkAPI
        switch await api.assets(context.scope, status: nil) {
        case let .success(list):
            guard context.isCurrent(), generation == ticket, !Task.isCancelled else { return }
            if let fresh = list.assets.first(where: { $0.id == asset.id }) {
                asset = fresh
                isUnconfirmed = false
                canManage = list.canManage
                isGone = false
            } else if !list.isTruncated {
                isGone = true
                isUnconfirmed = false
            } else {
                // Use an exact existing category/status/holder only to narrow a capped result.
                let narrow = await api.assets(context.scope, status: asset.status, category: asset.category,
                                              assignedEmployeeID: list.canManage ? asset.holderID : nil)
                guard context.isCurrent(), generation == ticket, !Task.isCancelled else { return }
                if case let .success(current) = narrow, let found = current.assets.first(where: { $0.id == asset.id }) {
                    asset = found
                    canManage = current.canManage
                    isUnconfirmed = false
                    isGone = false
                } else { problem = APIProblem(.unreachable) }
            }
        case let .failure(failure):
            guard context.isCurrent(), generation == ticket else { return }
            problem = APIProblem(failure.kind)
            context.noteWorkProblem(failure)
        }
        await listChanged()
        guard context.isCurrent(), generation == ticket, !Task.isCancelled else { return }
        isLoading = false
        selectHistoryIfVisible(ticket)
    }

    private func selectHistoryIfVisible(_ ticket: UUID) {
        guard historyVisible, !isGone, !isUnconfirmed else { return }
        let selected = asset
        history.select(selected) { [weak self] in
            guard let self else { return false }
            return historyVisible && generation == ticket && asset == selected && !isGone && !isArchived
                && !isUnconfirmed && !isLoading
        }
    }

    func move(_ move: AssetMove) async {
        guard context.isCurrent(), canManage, !isUnconfirmed, !isGone,
              move.isAllowed(from: asset.status) else { return }
        let current = asset
        let reviewedAt = Date()
        if case let .assign(holder) = move {
            guard names[holder] != nil else { return }
        }
        await write.runReviewed(context, reload: reload) { [context, weak self] key in
            self?.history.clearSelection()
            return await context.currentWorkAPI.moveAsset(context.scope, key: key, id: current.id, stamp: current.stamp,
                                                          move, now: reviewedAt)
        }
    }

    func archive() async {
        guard context.isCurrent(), canManage, !isUnconfirmed, !isGone, asset.canArchive else { return }
        let current = asset
        let done: UUID? = await write.runReviewed(context, reload: reload) { [context, weak self] key in
            self?.history.clearSelection()
            return await context.currentWorkAPI.archiveAsset(
                context.scope,
                key: key,
                id: current.id,
                stamp: current.stamp
            )
        }
        if done != nil {
            isArchived = true
            await listChanged()
        } else if write.phase != .idle {
            await reload()
        }
    }

    func form() -> AssetFormModel {
        write.clear()
        return AssetFormModel(context: context, asset: asset, write: write, beforeSend: { [weak self] in
            self?.history.clearSelection()
        }, reload: reload)
    }
}

@MainActor
@Observable
final class AssetFormModel: Identifiable {
    let context: HRFeatureContext
    /// Nil adds a new asset.
    let asset: Asset?
    let write: OnceWrite
    var name = ""
    var code = ""
    var category = ""
    var location = ""
    var notes = ""
    private(set) var errorKey: String?
    private let beforeSend: @MainActor () -> Void
    private let reload: @MainActor () async -> Void

    init(
        context: HRFeatureContext,
        asset: Asset?,
        write: OnceWrite = OnceWrite(), beforeSend: @escaping @MainActor () -> Void = {},
        reload: @escaping @MainActor () async -> Void
    ) {
        self.context = context
        self.asset = asset
        self.write = write
        self.beforeSend = beforeSend
        self.reload = reload
        guard let asset else { return }
        name = asset.name
        code = asset.code ?? ""
        category = asset.category ?? ""
        location = asset.location ?? ""
        notes = asset.notes ?? ""
    }

    private var invalidKey: String? {
        let name = trimmed(name)
        if !(1 ... 200).contains(name.utf16.count) {
            return "error.name"
        }
        let tooLong = trimmed(code).utf16.count > 64 || trimmed(category).utf16.count > 100
            || trimmed(location).utf16.count > 200 || trimmed(notes).utf16.count > 1000
        return tooLong ? "error.length" : nil
    }

    var fields: AssetFields? {
        guard invalidKey == nil else { return nil }
        return AssetFields(
            name: trimmed(name), code: trimmed(code), category: trimmed(category), location: trimmed(location),
            notes: trimmed(notes)
        )
    }

    private func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func save() async -> Bool {
        guard context.isCurrent(), !write.savedEarlier else { return false }
        errorKey = invalidKey
        guard let fields else { return false }
        let saved: UUID? = await write.runReviewed(context, reload: reload) { [context, asset, beforeSend] key in
            beforeSend()
            if let asset {
                return await context.currentWorkAPI.updateAsset(
                    context.scope,
                    key: key,
                    id: asset.id,
                    stamp: asset.stamp,
                    fields
                )
            } else {
                return await context.currentWorkAPI.createAsset(context.scope, key: key, fields)
            }
        }
        return saved != nil
    }
}
