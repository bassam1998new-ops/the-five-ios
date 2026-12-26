import CoreNetwork
import DesignSystem
import SwiftUI

struct AuditRow: View {
    let entry: AuditEntry
    let copy: AuditCopy
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                Text(copy.title(entry))
                    .font(Font.five.rowTitle)
                    .foregroundStyle(Color.five.ink)
                if let summary = entry.summary {
                    EmployeeNote(text: summary)
                }
                EmployeeNote(text: "\(copy.actor(entry)) · \(copy.time(entry.at))")
            }
            .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .privacySensitive()
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("audit-row")
    }
}

struct AuditEntryView: View {
    let entry: AuditEntry
    let copy: AuditCopy
    let showSameAction: (String) -> Void

    var body: some View {
        List {
            Section {
                FinanceFact(label: copy.text("detail.who"), value: copy.actor(entry))
                FinanceFact(label: copy.text("detail.when"), value: copy.time(entry.at))
                if let summary = entry.summary {
                    Text(summary)
                        .font(Font.five.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } footer: {
                Text(copy.text("detail.deviceTime"))
            }
            Section {
                Button(copy.text("detail.sameAction")) { showSameAction(entry.action) }
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("audit-filter-action")
            }
        }
        .privacySensitive()
        .navigationTitle(copy.title(entry))
    }
}
