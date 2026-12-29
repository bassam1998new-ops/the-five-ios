import CoreNetwork
import DesignSystem
import SwiftUI

struct AuditRow: View {
    let entry: AuditEntry
    let copy: AuditCopy
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            FiveRecordRow(
                copy.title(entry), subtitle: entry.summary, detail: "\(copy.actor(entry)) · \(copy.time(entry.at))",
                leading: .symbol("clock.arrow.circlepath"), showsChevron: true
            )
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
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .privacySensitive()
        .navigationTitle(copy.title(entry))
    }
}
