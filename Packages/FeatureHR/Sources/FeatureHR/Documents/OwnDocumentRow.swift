import CoreNetwork
import DesignSystem
import SwiftUI

/// Personal document register only. The surrounding button still opens the
/// exact same scoped record; HR's selected-person and shared lists are unchanged.
struct OwnDocumentRow: View {
    let document: EmployeeDocument
    let owner: String?
    let expiry: DocumentExpiry
    let isOpening: Bool
    let copy: DocumentsCopy

    var body: some View {
        FiveRecordRow(
            document.title,
            subtitle: [owner, copy.kind(document.kind)].compactMap(\.self).joined(separator: " · "),
            detail: dates,
            leading: .symbol("doc.text"),
            showsChevron: !isOpening
        ) {
            VStack(alignment: .trailing, spacing: CGFloat.five.space4) {
                FiveStatusBadge(kind: EmployeeRecordTone.document(expiry), label: copy.status(expiry))
                if isOpening {
                    ProgressView(copy("opening"))
                }
            }
        }
    }

    private var dates: String? {
        let issued = document.issuedDay.map { copy("issued.on").replacingOccurrences(of: "%@", with: copy.day($0)) }
        let lines = [issued, copy.expiryLine(document.expiryDay, expiry: expiry)].compactMap(\.self)
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
}
