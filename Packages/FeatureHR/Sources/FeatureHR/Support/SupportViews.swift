import CoreNetwork
import DesignSystem
import SwiftUI

struct SupportTicketView: View {
    let ticket: SupportTicket
    let copy: WorkCopy

    var body: some View {
        List {
            Section {
                Text(ticket.subject)
                    .font(Font.five.headline)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("support-ticket-subject")
                LabeledContent(copy("status"), value: SupportText.status(ticket.status, copy))
                LabeledContent(copy("kind"), value: SupportText.kind(ticket.kind, copy))
                LabeledContent(copy("severity"), value: SupportText.severity(ticket.severity, copy))
                Text(copy("sent", copy.day(of: ticket.createdAt)))
                    .foregroundStyle(Color.five.inkSecondary)
            }
            Section(copy("body")) {
                Text(ticket.body)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .navigationTitle(copy("title"))
    }
}

struct SupportFormSheet: View {
    @Bindable var model: SupportFormModel
    let copy: WorkCopy
    let close: () -> Void

    var body: some View {
        WorkFormSheet(
            title: copy("add"), identifier: "support-form", write: model.write, copy: copy,
            save: model.save, close: close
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
            if let key = model.errorKey {
                Text(copy(key))
                    .foregroundStyle(Color.five.destructive)
                    .accessibilityIdentifier("support-form-error")
            }
        }
    }
}
