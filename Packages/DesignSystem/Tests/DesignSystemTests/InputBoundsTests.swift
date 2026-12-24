@testable import DesignSystem
import Foundation
import Testing

struct InputBoundsTests {
    @Test func buttonLoadingAndDisabledAreIndependentFlags() {
        #expect(FiveButtonState.resolved(isLoading: false, isDisabled: false) == .normal)
        #expect(FiveButtonState.resolved(isLoading: true, isDisabled: false) == .loading)
        #expect(FiveButtonState.resolved(isLoading: false, isDisabled: true) == .disabled)
        #expect(FiveButtonState.resolved(isLoading: true, isDisabled: true) == .disabled)
        #expect(FiveButtonState.loading.allowsAction == false)
        #expect(FiveButtonState.disabled.allowsAction == false)
        #expect(FiveButtonState.normal.allowsAction)
        #expect(FiveButtonMetrics.primaryHeight >= 50)
        #expect(FiveButtonMetrics.primaryHeight <= 54)
        #expect(FiveButtonMetrics.minTapTarget >= 44)
    }

    @Test func stepperClampsToMinAndMax() {
        #expect(FiveStepperBounds.clamp(0, min: 1, max: 5) == 1)
        #expect(FiveStepperBounds.clamp(9, min: 1, max: 5) == 5)
        #expect(FiveStepperBounds.clamp(3, min: 1, max: 5) == 3)
        #expect(FiveStepperBounds.canDecrement(1, min: 1) == false)
        #expect(FiveStepperBounds.canDecrement(2, min: 1))
        #expect(FiveStepperBounds.canIncrement(5, max: 5) == false)
        #expect(FiveStepperBounds.canIncrement(4, max: 5))
        #expect(FiveStepperBounds.decrement(1, min: 1, max: 5) == 1)
        #expect(FiveStepperBounds.increment(5, min: 1, max: 5) == 5)
        #expect(FiveStepperBounds.increment(4, min: 1, max: 5) == 5)
    }

    @Test func stepperAndDateChipUseWesternDigitsInArabic() {
        let arabic = Locale(identifier: "ar_SA")
        let stepper = FiveStepperBounds.formattedValue(12, locale: arabic)
        #expect(stepper == "12")
        assertWesternDigitsOnly(stepper)

        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.year = 2026
        components.month = 3
        components.day = 9
        let date = components.date ?? Date(timeIntervalSince1970: 0)
        let formatted = FiveDateChipFormat.string(for: date, locale: arabic)
        #expect(!formatted.isEmpty)
        assertWesternDigitsOnly(formatted)
        #expect(formatted.contains("9") || formatted.contains("09") || formatted.contains("2026"))
    }

    private func assertWesternDigitsOnly(_ text: String) {
        let eastern = CharacterSet(charactersIn: "٠١٢٣٤٥٦٧٨٩")
        #expect(text.rangeOfCharacter(from: eastern) == nil, "Eastern Arabic digits in \(text)")
        let western = CharacterSet(charactersIn: "0123456789")
        #expect(text.rangeOfCharacter(from: western) != nil, "Expected Western digits in \(text)")
    }
}
