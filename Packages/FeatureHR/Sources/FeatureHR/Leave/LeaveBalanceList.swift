import CoreNetwork
import DesignSystem
import SwiftUI

struct LeaveBalanceList: View {
    let balances: [LeaveBalance]
    let copy: LeaveCopy
    /// Management keeps its existing summary; personal pages lead with days left.
    var focusesRemaining = false

    var body: some View {
        if balances.isEmpty {
            EmployeeNote(text: copy.text("balances.empty"))
        } else {
            VStack(alignment: .leading, spacing: CGFloat.five.space16) {
                ForEach(balances) { balance in
                    if focusesRemaining {
                        ownRow(balance)
                        if balance.id != balances.last?.id { Divider() }
                    } else {
                        row(balance)
                    }
                }
            }
        }
    }

    private func row(_ balance: LeaveBalance) -> some View {
        let used = NSDecimalNumber(decimal: balance.used).doubleValue
        let allowance = NSDecimalNumber(decimal: balance.allowance).doubleValue
        return VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    name(balance)
                    Spacer(minLength: CGFloat.five.space8)
                    figure(balance)
                }
                VStack(alignment: .leading) {
                    name(balance)
                    figure(balance)
                }
            }
            ProgressView(value: min(max(used, 0), max(allowance, 1)), total: max(allowance, 1))
                .tint(Color.five.moduleAccentLeave)
                .accessibilityHidden(true)
            EmployeeNote(text: detail(balance))
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("leave-balance-row")
    }

    private func ownRow(_ balance: LeaveBalance) -> some View {
        let used = NSDecimalNumber(decimal: balance.used).doubleValue
        let allowance = NSDecimalNumber(decimal: balance.allowance).doubleValue
        return VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: CGFloat.five.space12) {
                    name(balance)
                    Spacer(minLength: CGFloat.five.space4)
                    remaining(balance)
                }
                VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                    name(balance)
                    remaining(balance)
                }
            }
            Text(copy.text("balances.usedOf", copy.number(balance.used), copy.number(balance.allowance)))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
                .monospacedDigit()
            ProgressView(value: min(max(used, 0), max(allowance, 1)), total: max(allowance, 1))
                .tint(Color.five.primaryAction)
                .accessibilityHidden(true)
            if balance.pending > 0 {
                EmployeeNote(text: copy.text("balances.pending", copy.days(balance.pending)))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("leave-balance-row")
    }

    private func remaining(_ balance: LeaveBalance) -> some View {
        Text(copy.text("balances.remaining", copy.days(balance.remaining)))
            .font(Font.five.title3)
            .monospacedDigit()
            .foregroundStyle(Color.five.ink)
    }

    private func name(_ balance: LeaveBalance) -> some View {
        Text(balance.typeName)
            .font(Font.five.rowTitle)
            .foregroundStyle(Color.five.ink)
    }

    private func figure(_ balance: LeaveBalance) -> some View {
        Text(copy.text("balances.usedOf", copy.number(balance.used), copy.number(balance.allowance)))
            .font(Font.five.rowTitle)
            .monospacedDigit()
            .foregroundStyle(Color.five.ink)
    }

    private func detail(_ balance: LeaveBalance) -> String {
        let left = copy.text("balances.remaining", copy.days(balance.remaining))
        return balance.pending > 0 ? "\(left) · \(copy.text("balances.pending", copy.days(balance.pending)))" : left
    }
}
