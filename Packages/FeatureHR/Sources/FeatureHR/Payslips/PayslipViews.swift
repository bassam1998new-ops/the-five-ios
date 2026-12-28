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

/// The latest issued item is the person's first action. The amount uses the
/// same privacy-aware renderer as every existing personal pay value.
struct LatestPayslipCard: View {
    let payslip: PayslipSummary
    let copy: PayslipsCopy
    let open: () -> Void

    var body: some View {
        EmployeeBoardCard(accent: Color.five.primaryAction) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: CGFloat.five.space8) {
                    month
                    Spacer(minLength: CGFloat.five.space4)
                    status
                }
                VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                    month
                    status
                }
            }
            Text(copy.text("detail.net"))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
            AmountText(amount: payslip.net, currency: payslip.currency, copy: copy, font: .five.largeTitle)
            Divider()
            FiveButton(copy.text("list.view"), systemName: "arrow.forward", action: open)
                .accessibilityIdentifier("payslip-row")
        }
    }

    private var month: some View {
        Label(copy.month(payslip.period), systemImage: "doc.text")
            .font(Font.five.cardTitle)
            .foregroundStyle(Color.five.ink)
    }

    @ViewBuilder
    private var status: some View {
        if payslip.paidAt == nil {
            FiveStatusBadge(accent: copy.status(nil))
        } else {
            FiveStatusBadge(kind: .approved, label: copy.status(payslip.paidAt))
        }
    }
}

struct PayslipRow: View {
    let payslip: PayslipSummary
    let copy: PayslipsCopy
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: CGFloat.five.space12) {
                Image(systemName: "doc.text")
                    .font(Font.five.title3)
                    .foregroundStyle(Color.five.primaryAction)
                    .padding(CGFloat.five.space8)
                    .background(Color.five.badgeDraftBg, in: FiveRadius.continuous(FiveRadius.chip))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                    Text(copy.month(payslip.period))
                        .font(Font.five.rowTitle)
                        .foregroundStyle(Color.five.ink)
                    AmountText(amount: payslip.net, currency: payslip.currency, copy: copy)
                    Text(copy.status(payslip.paidAt))
                        .font(Font.five.secondary)
                        .foregroundStyle(payslip.paidAt == nil ? Color.five.inkSecondary : Color.five.badgeApprovedFg)
                }
                Spacer(minLength: CGFloat.five.space4)
                Image(systemName: "chevron.forward")
                    .foregroundStyle(Color.five.chevron)
                    .accessibilityHidden(true)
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
