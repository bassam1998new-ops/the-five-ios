import CoreNetwork
import DesignSystem
import SwiftUI

struct DetailsRequestSheet: View {
    @Bindable var model: DetailsRequestModel
    let copy: WorkCopy
    let sent: () async -> Void
    let close: () -> Void

    var body: some View {
        RequestFormSheet(
            title: copy("details.ask"), identifier: "requests-details", write: model.write,
            canSend: model.draft != nil, copy: copy, send: model.send, sent: sent, close: close
        ) {
            Picker(copy("details.field"), selection: $model.field) {
                ForEach(DetailsField.allCases, id: \.self) { Text(copy("field.\($0.rawValue)")).tag($0) }
            }
            .accessibilityIdentifier("requests-details-field")
            WorkTextField(
                label: copy("details.value"), text: $model.value, identifier: "requests-details-value",
                lines: 1 ... 4
            )
            WorkTextField(
                label: copy("details.reason"), text: $model.reason, identifier: "requests-details-reason",
                lines: 1 ... 4
            )
        }
    }
}
