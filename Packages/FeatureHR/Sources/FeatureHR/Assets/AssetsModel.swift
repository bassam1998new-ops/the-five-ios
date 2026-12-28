import CoreNetwork
import Foundation
import Observation

@MainActor
@Observable
final class AssetsModel {
    let context: HRFeatureContext
    let list = LiveLoad<AssetList>()
    var filter: AssetStatus?
    var search = ""
    private(set) var names: [UUID: String] = [:]
    @ObservationIgnored private var loadedFilter: AssetStatus??

    init(context: HRFeatureContext) {
        self.context = context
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
        let status = filter
        let fresh = loadedFilter.map { $0 != status } ?? false
        loadedFilter = status
        await context.noteEmployeeProblem(
            list.load(fresh: fresh) { [context] in await context.api.assets(context.scope, status: status) }
        )
        if names.isEmpty, list.value != nil {
            names = await context.peopleNames()
        }
    }
}

/// One asset on screen. There is no route for a single asset, so it is found in the register again.
@MainActor
@Observable
final class AssetDetailModel {
    let context: HRFeatureContext
    let write = OnceWrite()
    private(set) var asset: Asset
    let names: [UUID: String]
    private(set) var isArchived = false
    private(set) var isGone = false
    let canManage: Bool
    private let listChanged: @MainActor () async -> Void

    init(
        context: HRFeatureContext, asset: Asset, names: [UUID: String], canManage: Bool,
        listChanged: @escaping @MainActor () async -> Void
    ) {
        self.context = context
        self.asset = asset
        self.names = names
        self.canManage = canManage
        self.listChanged = listChanged
    }

    func reload() async {
        guard !isArchived else { return }
        switch await context.api.assets(context.scope, status: nil) {
        case let .success(list):
            if let fresh = list.assets.first(where: { $0.id == asset.id }) {
                asset = fresh
            } else if !list.isTruncated {
                isGone = true
            }
        case let .failure(problem):
            context.noteEmployeeProblem(problem)
        }
        await listChanged()
    }

    func move(_ move: AssetMove) async {
        guard move.isAllowed(from: asset.status) else { return }
        let current = asset
        await write.run(context, reload: reload) { [context] in
            await context.api.moveAsset(context.scope, id: current.id, stamp: current.stamp, move)
        }
    }

    func archive() async {
        guard asset.canArchive else { return }
        let current = asset
        let done: UUID? = await write.run(context, reload: {}, { [context] in
            await context.api.archiveAsset(context.scope, id: current.id, stamp: current.stamp)
        })
        if done != nil {
            isArchived = true
            await listChanged()
        } else if write.phase != .idle {
            await reload()
        }
    }

    func form() -> AssetFormModel {
        write.clear()
        return AssetFormModel(context: context, asset: asset, reload: reload)
    }
}

@MainActor
@Observable
final class AssetFormModel: Identifiable {
    let context: HRFeatureContext
    /// Nil adds a new asset.
    let asset: Asset?
    let write = OnceWrite()
    var name = ""
    var code = ""
    var category = ""
    var location = ""
    var notes = ""
    private(set) var errorKey: String?
    private let reload: @MainActor () async -> Void

    init(context: HRFeatureContext, asset: Asset?, reload: @escaping @MainActor () async -> Void) {
        self.context = context
        self.asset = asset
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
        errorKey = invalidKey
        guard let fields else { return false }
        let saved: UUID? = await write.run(context, reload: reload) { [context, asset] in
            if let asset {
                await context.api.updateAsset(context.scope, id: asset.id, stamp: asset.stamp, fields)
            } else {
                await context.api.createAsset(context.scope, fields)
            }
        }
        return saved != nil
    }
}
