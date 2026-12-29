import CoreNetwork
import DesignSystem
import SwiftUI

struct AssetsPage: View {
    @State private var model: AssetsModel
    @State private var form: AssetFormModel?
    @State private var selected: Asset?

    init(context: HRFeatureContext) {
        _model = State(initialValue: AssetsModel(context: context))
    }

    private var copy: WorkCopy {
        WorkCopy(language: model.context.language, table: "Assets")
    }

    var body: some View {
        List {
            filters
            Section {
                RecordRows(load: model.list, language: copy.language, retry: model.load) { list in
                    if list.isTruncated {
                        Text(copy.shared("truncated", copy.number(list.assets.count)))
                            .foregroundStyle(Color.five.inkSecondary)
                            .accessibilityIdentifier("assets-truncated")
                    }
                    if model.rows.isEmpty {
                        FiveEmptyRow(
                            systemName: "laptopcomputer",
                            text: copy(list.assets.isEmpty && model.filter == nil ? "empty" : "noMatch")
                        )
                        .accessibilityIdentifier("assets-empty")
                    }
                    ForEach(model.rows) { row($0) }
                }
            }
        }
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .searchable(text: $model.search, prompt: copy("search"))
        .task(id: model.question) { await model.load() }
        .refreshable { await model.load() }
        .navigationDestination(item: $selected) { asset in
            AssetDetailView(model: detail(asset), copy: copy)
        }
        .sheet(item: $form) { form in
            AssetFormSheet(model: form, copy: copy) { self.form = nil }
        }
    }

    private func detail(_ asset: Asset) -> AssetDetailModel {
        AssetDetailModel(
            context: model.context, asset: asset, names: model.names,
            canManage: model.list.value?.canManage == true, write: model.write, listChanged: model.load
        )
    }

    private var filters: some View {
        Section {
            if model.list.value?.canManage == true {
                FiveButton(copy("add"), isDisabled: model.write.isLocked, systemName: "plus") {
                    model.write.clear()
                    form = AssetFormModel(context: model.context, asset: nil, write: model.write, reload: model.load)
                }
                .accessibilityIdentifier("assets-add")
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: CGFloat.five.space8) { assetFilters }
                    .fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: CGFloat.five.space8) { assetFilters }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            OnceWriteNotice(write: model.write, language: copy.language)
        }
    }

    @ViewBuilder
    private var assetFilters: some View {
        BoardMenuFilter(
            title: copy("filter"), selection: $model.filter, options: [nil] + AssetStatus.known.map(Optional.some),
            name: { $0.map { AssetStatusText.name($0, copy) } ?? copy("status.all") }, showsTitle: true
        )
        .accessibilityIdentifier("assets-filter")
        if !model.categories.isEmpty {
            BoardMenuFilter(
                title: copy("category"), selection: $model.filterCategory,
                options: [nil] + model.categories.map(Optional.some),
                name: { $0 ?? copy("status.all") }, showsTitle: true
            )
            .accessibilityIdentifier("assets-category-filter")
        }
        if model.list.value?.canManage == true, !model.names.isEmpty {
            BoardMenuFilter(
                title: copy("holder"), selection: $model.filterHolder,
                options: [nil] + model.names.keys.sorted { $0.uuidString < $1.uuidString }.map(Optional.some),
                name: { id in id.map { model.names[$0] ?? copy("holder.unnamed") } ?? copy("status.all") },
                showsTitle: true
            )
            .accessibilityIdentifier("assets-holder-filter")
        }
    }

    private func row(_ asset: Asset) -> some View {
        Button {
            selected = asset
        } label: {
            FiveRecordRow(
                asset.name, subtitle: asset.code.map(FiveLocalization.isolateLTR),
                detail: asset.holderID.map { _ in
                    "\(copy("holder")): \(model.holderName(asset) ?? copy("holder.unnamed"))"
                },
                leading: .symbol("shippingbox"), showsChevron: true
            ) {
                BoardRecordBadge(
                    title: AssetStatusText.name(asset.status, copy),
                    tone: BoardRecordPresentation.assetTone(asset.status)
                )
            }
        }
        .accessibilityIdentifier("assets-row")
    }
}

enum AssetStatusText {
    static func name(_ status: AssetStatus, _ copy: WorkCopy) -> String {
        if case let .other(text) = status {
            return copy(text == "lost" ? "status.lost" : "status.other")
        }
        return copy("status.\(status.wireValue)")
    }
}
