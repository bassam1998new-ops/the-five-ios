import CoreNetwork
import DesignSystem
import Foundation

struct DinaCopy {
    let language: FiveAppLanguage

    func callAsFunction(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: language, table: "Dina")
    }

    /// Puts a name or a date in the sentence, isolated so it cannot reorder the words around it.
    func filled(_ key: String, _ value: String) -> String {
        callAsFunction(key).replacingOccurrences(of: "%@", with: "\u{2068}\(value)\u{2069}")
    }

    func counted(_ key: String, _ count: Int) -> String {
        let category = FiveLocalization.pluralCategory(count: count, language: language)
        let number = FiveLocale.formatInteger(count, locale: language.locale)
        return callAsFunction("\(key).\(category)").replacingOccurrences(of: "%@", with: number)
    }

    /// Only what the server says. A reached limit is stated instead of a count.
    func allowance(_ limits: DinaLimits) -> [String] {
        if limits.isMonthlyLimitReached {
            return [callAsFunction("limit.monthly")]
        }
        if limits.isDailyLimitReached {
            return [callAsFunction("limit.daily")]
        }
        return [
            limits.dailyRemaining.map { counted("allowance.day", $0) },
            limits.monthlyCreditsRemaining.map { counted("allowance.month", $0) },
        ].compactMap(\.self)
    }

    /// An instant, in this device's time zone because the server names none for it.
    func instant(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = FiveLocale.westernDigits(for: language.locale)
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    func size(_ bytes: Int) -> String {
        Int64(bytes).formatted(.byteCount(style: .file).locale(FiveLocale.westernDigits(for: language.locale)))
    }

    /// The sentence under an answer that is not a finished one.
    func note(_ state: DinaChatModel.AnswerState) -> String? {
        switch state {
        case .thinking, .answering, .complete: nil
        case let .stopped(serverUnsure): callAsFunction(serverUnsure ? "state.stoppedUnsure" : "state.stopped")
        case .cutOff: callAsFunction("state.cutOff")
        case let .refused(message): message ?? callAsFunction("state.refused")
        case let .overLimit(message): message ?? callAsFunction("state.overLimit")
        case let .failed(problem): problem.message ?? callAsFunction("state.failed")
        }
    }

    func kind(_ kind: String) -> String {
        let known = ["context", "decision", "instruction", "policy"]
        return callAsFunction("kind.\(known.contains(kind) ? kind : "note")")
    }

    func state(_ state: DinaAutomation.State) -> String {
        switch state {
        case .active: callAsFunction("automations.active")
        case .paused: callAsFunction("automations.paused")
        case .other: callAsFunction("automations.unknownState")
        }
    }

    func trigger(_ trigger: String) -> String? {
        ["schedule", "manual", "event"].contains(trigger) ? callAsFunction("automations.trigger.\(trigger)") : nil
    }

    func result(_ status: String?) -> String? {
        guard let status, ["succeeded", "failed", "running"].contains(status) else { return nil }
        return callAsFunction("automations.result.\(status)")
    }
}
