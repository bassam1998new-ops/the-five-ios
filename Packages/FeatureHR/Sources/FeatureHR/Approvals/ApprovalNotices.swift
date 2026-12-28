import DesignSystem
import SwiftUI

/// What the last decision did, and the months that now need a payroll revision.
struct ApprovalNotices: View {
    let model: ApprovalsModel
    let language: FiveAppLanguage

    private var copy: ApprovalsCopy {
        ApprovalsCopy(language: language)
    }

    var body: some View {
        if let notice = model.notice {
            Section {
                switch notice {
                case let .decided(id, verdict):
                    let confirmation = copy("done.\(verdict.rawValue).\(id.kind.rawValue)")
                    Label(confirmation, systemImage: "checkmark.circle")
                        .font(Font.five.body)
                        .foregroundStyle(Color.five.ink)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(confirmation)
                        .accessibilityIdentifier("approvals-decided")
                case let .asked(id):
                    Label(copy("asked.\(id.kind.rawValue)"), systemImage: "paperplane")
                        .font(Font.five.body)
                        .foregroundStyle(Color.five.ink)
                        .accessibilityIdentifier("approvals-asked")
                case .withdrawn:
                    Label(copy("withdrawn"), systemImage: "arrow.uturn.backward.circle")
                        .font(Font.five.body)
                        .foregroundStyle(Color.five.ink)
                        .accessibilityIdentifier("approvals-withdrawn")
                case let .gone(_, message):
                    Label(message ?? copy("gone"), systemImage: "info.circle")
                        .font(Font.five.body)
                        .foregroundStyle(Color.five.ink)
                        .accessibilityIdentifier("approvals-gone")
                }
            }
        }
        if !model.payrollMonths.isEmpty {
            Section {
                VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                    Label(copy("payroll.title"), systemImage: "exclamationmark.triangle")
                        .font(Font.five.headline)
                        .accessibilityAddTraits(.isHeader)
                    Text(copy.format("payroll.detail", model.payrollMonths.map(copy.month).joined(separator: " · ")))
                        .font(Font.five.secondary)
                }
                .foregroundStyle(Color.five.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("approvals-payroll-notice")
            }
        }
    }
}
