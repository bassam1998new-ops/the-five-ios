import CoreNetwork
import DesignSystem
import SwiftUI

struct SupportFormSheet: View {
    @Bindable var model: SupportFormModel
    let copy: WorkCopy
    let close: () -> Void

    var body: some View {
        WorkFormSheet(
            title: copy("add"), identifier: "support-form", write: model.write, copy: copy,
            save: model.save, close: close, isAdmitted: model.isAdmitted
        ) {
            Section {
                Picker(copy("kind"), selection: $model.kind) {
                    ForEach(SupportKind.allCases, id: \.self) { Text(copy("kind.\($0.rawValue)")).tag($0) }
                }
                .accessibilityIdentifier("support-form-kind")
                Picker(copy("severity"), selection: $model.severity) {
                    ForEach(SupportSeverity.allCases, id: \.self) { Text(copy("severity.\($0.rawValue)")).tag($0) }
                }
                .accessibilityIdentifier("support-form-severity")
            }
            Section {
                WorkTextField(label: copy("subject"), text: $model.subject, identifier: "support-form-subject")
                WorkTextField(
                    label: copy("body"), text: $model.body, identifier: "support-form-body", lines: 4 ... 12
                )
            } footer: {
                Text(copy("privacy"))
            }
        }
    }
}
