import CoreNetwork
import DesignSystem
import Foundation
import SwiftUI

struct PayrollCopy {
    let language: FiveAppLanguage

    /// The amount views are shared with payslips, so amounts read and hide the same way everywhere.
    var amounts: PayslipsCopy {
        PayslipsCopy(language: language)
    }

    func callAsFunction(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: language, table: "Payroll")
    }

    func format(_ key: String, _ values: String...) -> String {
        String(format: callAsFunction(key), arguments: values.map { $0 as CVarArg })
    }

    func number(_ value: Int) -> String {
        FiveLocale.formatInteger(value, locale: language.locale)
    }

    func people(_ count: Int) -> String {
        let category = FiveLocalization.pluralCategory(count: count, language: language)
        return callAsFunction("people.\(category)").replacingOccurrences(of: "%@", with: number(count))
    }

    func month(_ period: String) -> String {
        amounts.month(period)
    }

    func status(_ status: PayrollStatus) -> String {
        callAsFunction("status.\(status.rawValue)")
    }

    func method(_ method: PayslipPaymentMethod) -> String {
        amounts.method(method)
    }

    func delivery(_ status: PayrollDeliveryStatus) -> String {
        callAsFunction("delivery.\(status)")
    }

    /// The server gives no time zone for payroll instants, so the device's is used and named.
    func instant(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = FiveLocale.westernDigits(for: language.locale)
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

extension PayrollStatus {
    var badge: FiveStatusKind {
        switch self {
        case .draft, .cancelled: .draft
        case .reviewed: .pending
        case .approved, .paid: .approved
        }
    }
}

/// One run in a list: month, state, people and net.
struct PayrollRunRow: View {
    let run: PayrollRunSummary
    let copy: PayrollCopy
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                Text(copy.month(run.period))
                    .font(Font.five.rowTitle)
                    .foregroundStyle(Color.five.ink)
                FiveStatusBadge(kind: run.status.badge, label: copy.status(run.status))
                Text(copy.people(run.people))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                AmountRow(label: copy("amount.net"), amount: run.net, currency: run.currency, copy: copy.amounts)
            }
            .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("payroll-run-row")
    }
}

/// What every payroll page carries: the show and hide button.
struct PayrollPrivacyToolbar: ViewModifier {
    let copy: PayrollCopy

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItem(placement: .primaryAction) { AmountPrivacyButton(copy: copy.amounts) }
        }
    }
}
