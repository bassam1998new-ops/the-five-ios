import SwiftUI

public struct FiveStepper: View {
    @Binding private var value: Int
    private let range: ClosedRange<Int>
    private let locale: Locale
    private let decrementLabel: String
    private let incrementLabel: String

    public init(
        value: Binding<Int>,
        range: ClosedRange<Int>,
        locale: Locale,
        decrementLabel: String,
        incrementLabel: String
    ) {
        _value = value
        self.range = range
        self.locale = locale
        self.decrementLabel = decrementLabel
        self.incrementLabel = incrementLabel
    }

    public var body: some View {
        HStack(spacing: 0) {
            stepButton(systemName: "minus", label: decrementLabel, enabled: canDecrement) {
                value = FiveStepperBounds.decrement(value, min: range.lowerBound, max: range.upperBound)
            }
            Text(FiveStepperBounds.formattedValue(value, locale: locale))
                .font(Font.five.numbers(Font.five.headline))
                .foregroundStyle(Color.five.ink)
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityLabel(FiveStepperBounds.formattedValue(value, locale: locale))
            stepButton(systemName: "plus", label: incrementLabel, enabled: canIncrement) {
                value = FiveStepperBounds.increment(value, min: range.lowerBound, max: range.upperBound)
            }
        }
        .padding(.horizontal, CGFloat.five.space4)
        .background(Color.five.surface, in: Capsule())
        .overlay {
            Capsule().strokeBorder(Color.five.hairline, lineWidth: 1)
        }
    }

    private var canDecrement: Bool {
        FiveStepperBounds.canDecrement(value, min: range.lowerBound)
    }

    private var canIncrement: Bool {
        FiveStepperBounds.canIncrement(value, max: range.upperBound)
    }

    private func stepButton(
        systemName: String,
        label: String,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(Font.five.headline)
                .foregroundStyle(enabled ? Color.five.ink : Color.five.inkTertiary)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}
