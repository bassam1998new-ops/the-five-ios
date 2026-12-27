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
            Picker(copy("filter"), selection: $model.filter) {
                Text(copy("status.all")).tag(AssetStatus?.none)
                ForEach(AssetStatus.known, id: \.self) {
                    Text(AssetStatusText.name($0, copy)).tag(AssetStatus?.some($0))
                }
            }
            .accessibilityIdentifier("assets-filter")
            if !model.categories.isEmpty {
                Picker(copy("category"), selection: $model.filterCategory) {
                    Text(copy("status.all")).tag(String?.none)
                    ForEach(model.categories, id: \.self) { Text($0).tag(String?.some($0)) }
                }
                .accessibilityIdentifier("assets-category-filter")
            }
            if model.list.value?.canManage == true, !model.names.isEmpty {
                Picker(copy("holder"), selection: $model.filterHolder) {
                    Text(copy("status.all")).tag(UUID?.none)
                    ForEach(model.names.keys.sorted { $0.uuidString < $1.uuidString }, id: \.self) { id in
                        Text(model.names[id] ?? copy("holder.unnamed")).tag(UUID?.some(id))
                    }
                }
                .accessibilityIdentifier("assets-holder-filter")
            }
            if model.list.value?.canManage == true {
                Button {
                    model.write.clear()
                    form = AssetFormModel(context: model.context, asset: nil, write: model.write, reload: model.load)
                } label: {
                    Label(copy("add"), systemImage: "plus")
                        .frame(minHeight: CGFloat.five.minTapTarget)
                }
                .disabled(model.write.isLocked)
                .accessibilityIdentifier("assets-add")
            }
            OnceWriteNotice(write: model.write, language: copy.language)
        }
    }

    private func row(_ asset: Asset) -> some View {
        Button {
            selected = asset
        } label: {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(asset.name)
                    .font(Font.five.headline)
                    .foregroundStyle(Color.five.ink)
                if let code = asset.code {
                    Text(FiveLocalization.isolateLTR(code))
                }
                Text(AssetStatusText.name(asset.status, copy))
                if asset.holderID != nil {
                    Text("\(copy("holder")): \(model.holderName(asset) ?? copy("holder.unnamed"))")
                }
            }
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.inkSecondary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
            .accessibilityElement(children: .combine)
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
