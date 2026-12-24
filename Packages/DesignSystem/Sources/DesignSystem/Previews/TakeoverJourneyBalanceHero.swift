#if DEBUG
import Foundation
import SwiftUI

/// Known synthetic balance; a locally saved request does not change the ledger.
struct TakeoverJourneyBalance: Equatable, Sendable {
    let entitlement: Int
    let used: Int

    static let sample = TakeoverJourneyBalance(entitlement: 20, used: 8)

    var remaining: Int {
        entitlement - used
    }

    var fractionRemaining: Double {
        guard entitlement > 0 else { return 0 }
        return min(1, max(0, Double(remaining) / Double(entitlement)))
    }
}

/// The ring visualizes the balance ratio; it is not decorative art or a new brand mark.
struct TakeoverJourneyBalanceHero: View {
    let arabic: Bool
    let balance: TakeoverJourneyBalance
    let onRequest: () -> Void

    static let brandTintOpacity = 0.08

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var dynamicType
    @ScaledMetric(relativeTo: .body) private var minimumLabelWidth: CGFloat = 138
    @ScaledMetric(relativeTo: .title2) private var scaledRingSize: CGFloat = 82

    private var copy: TakeoverJourneyCopy {
        .init(arabic: arabic)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space16) {
            if dynamicType.isAccessibilitySize {
                summary
            } else if dynamicType == .xxLarge || dynamicType == .xxxLarge {
                stacked
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: CGFloat.five.space16) {
                        summary
                            .frame(
                                minWidth: minimumLabelWidth,
                                idealWidth: minimumLabelWidth,
                                maxWidth: .infinity,
                                alignment: .leading
                            )
                        ring
                    }
                    stacked
                }
            }
            FiveButton(copy.text("Request leave", "طلب إجازة"), role: .primary, action: onRequest)
                .accessibilityIdentifier("journey-home-request")
        }
        .padding(.vertical, CGFloat.five.space12)
        .listRowBackground(
            ZStack {
                Color.five.surface
                if contrast != .increased {
                    Color.five.brandMark.opacity(Self.brandTintOpacity)
                }
            }
        )
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space12) {
            summary
            ring
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            Text(copy.text("Annual leave balance", "رصيد الإجازة السنوية"))
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("journey-home")
            Text(copy.days(balance.remaining))
                .font(Font.five.numbers(Font.five.largeTitle))
                .foregroundStyle(Color.five.ink)
                .accessibilityLabel(copy.text("Remaining leave", "الإجازة المتبقية"))
                .accessibilityValue(copy.text(
                    "\(copy.days(balance.remaining)), \(percent) available",
                    "\(copy.days(balance.remaining))، \(percent) متاح"
                ))
            Text(copy.text("Available", "المتاح"))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.ink)
            if dynamicType.isAccessibilitySize {
                Text(copy.text("\(percent) available", "\(percent) متاح"))
                    .font(Font.five.footnote)
                    .foregroundStyle(Color.five.ink)
                    .accessibilityHidden(true)
            }
            Text(usage)
                .font(Font.five.footnote)
                .foregroundStyle(Color.five.ink)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var ring: some View {
        let size = min(scaledRingSize, 108)
        return ZStack {
            Circle()
                .strokeBorder(Color.five.ink.opacity(0.15), lineWidth: 8)
            Circle()
                .inset(by: 4)
                .trim(from: 0, to: balance.fractionRemaining)
                .stroke(Color.five.brandMark, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(
                    reduceMotion ? nil : .easeInOut(duration: FiveMotion.streamDoneDuration),
                    value: balance.fractionRemaining
                )
            VStack(spacing: 2) {
                Text(percent)
                    .font(Font.five.numbers(Font.five.headline))
                    .foregroundStyle(Color.five.ink)
                Text(copy.text("left", "متبقٍ"))
                    .font(Font.five.caption2)
                    .foregroundStyle(Color.five.ink)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(CGFloat.five.space12)
        }
        .frame(width: size, height: size)
        // Numeric balance and usage communicate the same information accessibly.
        .accessibilityHidden(true)
    }

    private var percent: String {
        let formatter = NumberFormatter()
        formatter.locale = FiveLocale.westernDigits(for: copy.locale)
        formatter.numberStyle = .percent
        formatter.maximumFractionDigits = 0
        return formatter.string(from: NSNumber(value: balance.fractionRemaining)) ?? ""
    }

    private var usage: String {
        let used = FiveLocale.formatInteger(balance.used, locale: copy.locale)
        let total = FiveLocale.formatInteger(balance.entitlement, locale: copy.locale)
        return copy.text("\(used) of \(total) days used", "تم استخدام \(used) من \(total) يومًا")
    }
}
#endif
