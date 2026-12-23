import CoreGraphics
import Foundation

public enum FiveButtonState: String, Sendable {
    case normal
    case pressed
    case loading
    case disabled

    public var allowsAction: Bool {
        self == .normal || self == .pressed
    }

    public static func resolved(isLoading: Bool, isDisabled: Bool) -> FiveButtonState {
        if isDisabled {
            return .disabled
        }
        if isLoading {
            return .loading
        }
        return .normal
    }
}

public enum FiveButtonMetrics {
    public static let primaryHeight: CGFloat = 52
    public static let minTapTarget: CGFloat = .five.minTapTarget
}

public enum FiveStepperBounds {
    public static func clamp(_ value: Int, min minValue: Int, max maxValue: Int) -> Int {
        min(max(value, minValue), maxValue)
    }

    public static func canDecrement(_ value: Int, min minValue: Int) -> Bool {
        value > minValue
    }

    public static func canIncrement(_ value: Int, max maxValue: Int) -> Bool {
        value < maxValue
    }

    public static func decrement(_ value: Int, min minValue: Int, max maxValue: Int) -> Int {
        clamp(value - 1, min: minValue, max: maxValue)
    }

    public static func increment(_ value: Int, min minValue: Int, max maxValue: Int) -> Int {
        clamp(value + 1, min: minValue, max: maxValue)
    }

    public static func formattedValue(_ value: Int, locale: Locale) -> String {
        FiveLocale.formatInteger(value, locale: locale)
    }
}

public enum FiveDateChipFormat {
    public static func string(for date: Date, locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.locale = FiveLocale.westernDigits(for: locale)
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        return formatter.string(from: date)
    }
}

public enum FiveApprovalAccessibility {
    public static let approveActionName = "Approve"
    public static let rejectActionName = "Reject"

    public static func combinedLabel(name: String, type: String, duration: String, status: String) -> String {
        "\(name), \(type), \(duration), \(status)"
    }
}
