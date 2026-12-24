import CoreNetwork
import DesignSystem
import Foundation

/// Feature-local paired copy keeps this isolated review from modifying the shared catalog in parallel.
struct PayrollBusinessCopy {
    let language: FiveAppLanguage
    private var ar: Bool {
        language == .arabic
    }

    func text(_ en: String, _ arabic: String) -> String {
        ar ? arabic : en
    }

    func title(_ area: PayrollBusinessArea) -> String {
        switch area {
        case .payrollOverview: text("Payroll overview", "نظرة عامة على الرواتب")
        case .payrollEmployees: text("Payroll employees", "موظفو الرواتب")
        case .payrollRuns: text("Payroll runs", "دورات الرواتب")
        case .payrollHistory: text("Payroll history", "سجل الرواتب")
        case .payrollSettings: text("Payroll settings", "إعدادات الرواتب")
        case .finance: text("Finance", "المالية")
        case .reports: text("Reports", "التقارير")
        case .companySettings: text("Company details", "بيانات الشركة")
        case .billing: text("Workspace billing", "فوترة مساحة العمل")
        case .audit: text("Audit trail", "سجل التدقيق")
        }
    }

    func subtitle(_ area: PayrollBusinessArea) -> String {
        switch area {
        case .payrollOverview: text("Run status and totals", "حالة الدورات والإجماليات")
        case .payrollEmployees: text("Employee directory, without salary details", "دليل الموظفين دون تفاصيل الرواتب")
        case .payrollRuns: text("Review run details", "مراجعة تفاصيل الدورات")
        case .payrollHistory: text("Past payroll records", "سجلات الرواتب السابقة")
        case .payrollSettings: text("Current payroll configuration", "إعدادات الرواتب الحالية")
        case .finance: text("Customer invoices and payments", "فواتير العملاء والمدفوعات")
        case .reports: text("Available reporting sources", "مصادر التقارير المتاحة")
        case .companySettings: text("Verified workspace information", "معلومات مساحة العمل الموثقة")
        case .billing: text("Subscription and invoice records", "الاشتراك وسجلات الفواتير")
        case .audit: text("Authorized activity records", "سجلات النشاط المصرح بها")
        }
    }

    var unavailable: String {
        text("Unavailable", "غير متاح")
    }

    var readOnly: String {
        text("Read-only", "للقراءة فقط")
    }

    var sample: String {
        text("Sample data — not connected", "بيانات تجريبية — غير متصلة")
    }

    var possibleMore: String {
        text("Only loaded records are shown.", "تُعرض السجلات المحمّلة فقط.")
    }

    var noRecords: String {
        text("No records", "لا توجد سجلات")
    }

    var noMatching: String {
        text("No matching loaded records", "لا توجد سجلات محمّلة مطابقة")
    }

    var noAccess: String {
        FiveLocalization.text("common.accessDenied", language: language)
    }

    var loading: String {
        FiveLocalization.text("common.loading", language: language)
    }

    var retry: String {
        FiveLocalization.text("common.retry", language: language)
    }

    var close: String {
        FiveLocalization.text("common.close", language: language)
    }

    var search: String {
        FiveLocalization.text("common.search", language: language)
    }

    func count(_ value: PayrollBusinessCount) -> String {
        if case .restricted = value {
            return text("Not permitted", "غير مصرح به")
        }
        guard case let .verified(count) = value, value.validCount else { return unavailable }
        return FiveLocale.formatInteger(count, locale: language.locale)
    }

    func amount(_ value: PayrollBusinessAmount) -> String {
        if case .restricted = value {
            return text("Not permitted", "غير مصرح به")
        }
        guard let money = value.verifiedMoney else { return unavailable }
        let number = FiveLocale.formatDecimal(money.decimal, locale: language.locale,
                                              fractionDigits: money.fractionDigits)
        guard !number.isEmpty else { return unavailable }
        return "\(number) \(FiveLocalization.isolateLTR(money.currency))"
    }

    func date(_ value: String?) -> String {
        guard let value, let date = FiveLocalization.dateOnly(value, language: language) else { return unavailable }
        return date
    }

    func period(_ value: String) -> String {
        let parts = value.split(separator: "-")
        guard parts.count == 2, let year = Int(parts[0]), let month = Int(parts[1]),
              (1 ... 9999).contains(year), (1 ... 12).contains(month) else { return unavailable }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        guard let date = calendar.date(from: .init(year: year, month: month, day: 1)) else { return unavailable }
        let formatter = DateFormatter()
        formatter.locale = FiveLocale.westernDigits(for: language.locale)
        formatter.calendar = calendar
        formatter.timeZone = .gmt
        formatter.setLocalizedDateFormatFromTemplate("MMM y")
        return formatter.string(from: date)
    }

    func status(_ value: PayrollBusinessRunStatus) -> String {
        switch value {
        case .draft: text("Draft", "مسودة")
        case .review: text("In review", "قيد المراجعة")
        case .approved: text("Approved", "معتمدة")
        case .paid: text("Paid", "مدفوعة")
        case .unavailable: unavailable
        }
    }

    func status(_ value: String) -> String {
        switch value {
        case "active": text("Active", "نشط")
        case "paid": text("Paid", "مدفوعة")
        case "open": text("Open", "مفتوحة")
        case "cancelled": text("Cancelled", "ملغاة")
        default: unavailable
        }
    }

    func report(_ key: PayrollBusinessReportKey) -> String {
        switch key {
        case .headcount: text("Headcount", "عدد الموظفين")
        case .payrollSummary: text("Payroll summary", "ملخص الرواتب")
        case .leaveRequests: text("Leave requests", "طلبات الإجازة")
        case .projects: text("Projects", "المشروعات")
        case .assets: text("Assets", "الأصول")
        case .tasks: text("Tasks", "المهام")
        case .auditTrail: text("Audit trail", "سجل التدقيق")
        }
    }

    func available(_ value: Bool) -> String {
        value ? text("Available", "متاح") : unavailable
    }
}
