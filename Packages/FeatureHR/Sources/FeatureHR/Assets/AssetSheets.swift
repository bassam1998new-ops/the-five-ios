import CoreNetwork
import DesignSystem
import SwiftUI

struct AssetAssignSheet: View {
    let model: AssetDetailModel
    let copy: WorkCopy
    let close: () -> Void

    @State private var holder: UUID?

    private var people: [(id: UUID, name: String)] {
        model.names.map { (id: $0.key, name: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        WorkFormSheet(
            title: copy("assign.title"), identifier: "asset-assign-form", write: model.write, copy: copy,
            save: assign, close: close
        ) {
            Section {
                Picker(copy("assign.to"), selection: $holder) {
                    Text(copy("assign.choose")).tag(UUID?.none)
                    ForEach(people, id: \.id) { Text($0.name).tag(UUID?.some($0.id)) }
                }
                .accessibilityIdentifier("asset-assign-person")
            }
        }
    }

    private func assign() async -> Bool {
        guard let holder else { return false }
        await model.move(.assign(to: holder))
        return model.write.phase == .idle
    }
}

struct AssetFormSheet: View {
    @Bindable var model: AssetFormModel
    let copy: WorkCopy
    let close: () -> Void

    var body: some View {
        WorkFormSheet(
            title: copy(model.asset == nil ? "add" : "edit"), identifier: "asset-form", write: model.write,
            copy: copy, save: model.save, close: close, isAdmitted: model.context.isCurrent()
        ) {
            Section {
                WorkTextField(label: copy("name"), text: $model.name, identifier: "asset-form-name")
                WorkTextField(label: copy("code"), text: $model.code, identifier: "asset-form-code")
                WorkTextField(label: copy("category"), text: $model.category, identifier: "asset-form-category")
                WorkTextField(label: copy("location"), text: $model.location, identifier: "asset-form-location")
                WorkTextField(
                    label: copy("notes"), text: $model.notes, identifier: "asset-form-notes", lines: 2 ... 6
                )
            }
            if let key = model.errorKey {
                Text(copy(key))
                    .foregroundStyle(Color.five.destructive)
                    .accessibilityIdentifier("asset-form-error")
            }
        }
    }
}
