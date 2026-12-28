import CoreNetwork
import Foundation
import Observation

/// The editable fields as typed. Only what differs from the saved settings is sent.
struct PayrollSettingsForm: Equatable {
    var calcMode = ""
    var workingDaysBasis = ""
    var dailyHours = ""
    var monthlyHours = ""
    var payDay: Int?
    var closingDay: Int?
    var autoUnpaidLeave = false
    var methods: [String] = []
    var language: String?

    init() {}

    init(_ settings: PayrollSettings) {
        calcMode = settings.calcMode
        workingDaysBasis = settings.workingDaysBasis
        dailyHours = "\(settings.dailyHours)"
        monthlyHours = settings.requiredMonthlyHours.map { "\($0)" } ?? ""
        payDay = settings.payDay
        closingDay = settings.attendanceClosingDay
        autoUnpaidLeave = settings.autoUnpaidLeave
        methods = settings.paymentMethods
        language = settings.payslipLanguage
    }

    /// Accepts Arabic digits and either decimal mark.
    static func hours(_ text: String, upTo limit: Decimal) -> Decimal? {
        let western = String(text.trimmingCharacters(in: .whitespaces).unicodeScalars.map { scalar in
            switch scalar.value {
            case 0x660 ... 0x669: Character(String(scalar.value - 0x660))
            case 0x66B, 0x2C: "."
            default: Character(scalar)
            }
        })
        guard western.range(of: #"^[0-9]+(\.[0-9]+)?$"#, options: .regularExpression) != nil,
              let value = Decimal(string: western, locale: Locale(identifier: "en_US_POSIX")),
              value > 0, value <= limit
        else { return nil }
        return value
    }

    var hoursAreValid: Bool {
        Self.hours(dailyHours, upTo: 24) != nil
            && (monthlyHours.isEmpty || Self.hours(monthlyHours, upTo: 744) != nil)
    }

    func change(from saved: PayrollSettings) -> PayrollSettingsChange {
        var change = PayrollSettingsChange()
        change.calcMode = calcMode == saved.calcMode ? nil : calcMode
        change.workingDaysBasis = workingDaysBasis == saved.workingDaysBasis ? nil : workingDaysBasis
        let daily = Self.hours(dailyHours, upTo: 24)
        change.dailyHours = daily == saved.dailyHours ? nil : daily
        let monthly = Self.hours(monthlyHours, upTo: 744)
        change.requiredMonthlyHours = monthly == saved.requiredMonthlyHours ? nil : monthly
        change.payDay = payDay == saved.payDay ? nil : payDay
        change.attendanceClosingDay = closingDay == saved.attendanceClosingDay ? nil : closingDay
        change.autoUnpaidLeave = autoUnpaidLeave == saved.autoUnpaidLeave ? nil : autoUnpaidLeave
        change.paymentMethods = Set(methods) == Set(saved.paymentMethods) ? nil : methods
        change.payslipLanguage = language == saved.payslipLanguage ? nil : language
        change.removed = removed(from: saved)
        return change
    }

    private func removed(from saved: PayrollSettings) -> Set<PayrollSettingsChange.Removable> {
        var removed: Set<PayrollSettingsChange.Removable> = []
        if monthlyHours.trimmingCharacters(in: .whitespaces).isEmpty, saved.requiredMonthlyHours != nil {
            removed.insert(.requiredMonthlyHours)
        }
        if payDay == nil, saved.payDay != nil {
            removed.insert(.payDay)
        }
        if closingDay == nil, saved.attendanceClosingDay != nil {
            removed.insert(.attendanceClosingDay)
        }
        if language == nil, saved.payslipLanguage != nil {
            removed.insert(.payslipLanguage)
        }
        return removed
    }
}

@MainActor
@Observable
final class PayrollSettingsModel {
    let context: HRFeatureContext
    let settings = LiveLoad<PayrollSettings>()
    var form = PayrollSettingsForm()
    @ObservationIgnored let session: PayrollSession

    init(context: HRFeatureContext) {
        self.context = context
        session = PayrollSession.of(context)
        session.follow { [weak self] in self?.retireDisplay() }
    }

    var write: SafeWrite<PayrollSettingsChange, Bool> {
        session.settings
    }

    var change: PayrollSettingsChange {
        settings.value.map(form.change) ?? PayrollSettingsChange()
    }

    var isLocked: Bool {
        write.isSending || write.unconfirmedDraft != nil
    }

    var canSave: Bool {
        session.isCurrent && context.has(.payroll) && !isLocked && form.hoursAreValid && !change.isEmpty
    }

    /// A refresh replaces what was typed only when nothing was typed.
    func load() async {
        guard session.isCurrent, context.has(.payroll) else { return }
        let untouched = change.isEmpty
        let problem = await settings.load { await session.read.settings() }
        guard session.isCurrent, context.has(.payroll), !Task.isCancelled else { return }
        await note(problem)
        if untouched, let value = settings.value {
            form = PayrollSettingsForm(value)
        }
    }

    func save() async {
        guard canSave else { return }
        let change = change
        write.retire()
        await write.send(change)
        guard session.isCurrent, context.has(.payroll), !Task.isCancelled else { return }
        if write.isSaved {
            await saved()
        } else {
            await note(write.problem)
        }
    }

    /// Shows what the server now holds.
    func saved() async {
        guard session.isCurrent, context.has(.payroll) else { return }
        if let value = settings.value {
            form = PayrollSettingsForm(value)
        }
        await load()
    }

    private func retireDisplay() {
        form = PayrollSettingsForm()
        settings.retire(APIProblem(.notAvailable))
    }

    private func note(_ problem: APIProblem?) async {
        guard context.payrollProblem(problem), let problem else { return }
        session.retire()
        form = PayrollSettingsForm()
        settings.retire(problem)
    }
}
