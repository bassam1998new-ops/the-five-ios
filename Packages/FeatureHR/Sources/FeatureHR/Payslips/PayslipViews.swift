import CoreNetwork
import DesignSystem
import SwiftUI

/// The eye button. Every page with amounts carries it.
struct AmountPrivacyButton: View {
    let copy: PayslipsCopy
    @State private var privacy = AmountPrivacy.shared

    var body: some View {
        Button {
            privacy.isHidden.toggle()
        } label: {
            Image(systemName: privacy.isHidden ? "eye.slash" : "eye")
                .frame(minWidth: CGFloat.five.minTapTarget, minHeight: CGFloat.five.minTapTarget)
                .accessibilityHidden(true)
        }
        .accessibilityLabel(copy.text(privacy.isHidden ? "amounts.show" : "amounts.hide"))
        .accessibilityIdentifier("amounts-toggle")
    }
}

struct AmountText: View {
    let amount: Decimal
    let currency: String
    let copy: PayslipsCopy
    var font: Font = .five.rowTitle
    @State private var privacy = AmountPrivacy.shared

    var body: some View {
        Text(privacy.isHidden ? "••••" : copy.money(amount, currency: currency))
            .font(font)
            .monospacedDigit()
            .foregroundStyle(Color.five.ink)
            .fixedSize(horizontal: false, vertical: true)
            .privacySensitive()
            .accessibilityLabel(privacy.isHidden ? copy.text("amounts.hidden") : copy.money(amount, currency: currency))
    }
}

/// A label and an amount, on two lines when one is too narrow.
struct AmountRow: View {
    let label: String
    let amount: Decimal
    let currency: String
    let copy: PayslipsCopy

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                title
                Spacer(minLength: CGFloat.five.space12)
                AmountText(amount: amount, currency: currency, copy: copy)
            }
            VStack(alignment: .leading) {
                title
                AmountText(amount: amount, currency: currency, copy: copy)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var title: some View {
        Text(label)
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.inkSecondary)
    }
}

struct PayslipRow: View {
    let payslip: PayslipSummary
    let copy: PayslipsCopy
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                Text(copy.month(payslip.period))
                    .font(Font.five.rowTitle)
                    .foregroundStyle(Color.five.ink)
                AmountText(amount: payslip.net, currency: payslip.currency, copy: copy, font: .five.cardTitle)
                Text(copy.status(payslip.paidAt))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
            }
            .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("payslip-row")
    }
}
