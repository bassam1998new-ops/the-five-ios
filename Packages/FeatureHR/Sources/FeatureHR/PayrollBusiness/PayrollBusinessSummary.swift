import CoreNetwork
import DesignSystem
import SwiftUI

@MainActor
enum PayrollBusinessSummary {
    @ViewBuilder static func overview(_ data: PayrollBusinessOverview, copy: PayrollBusinessCopy) -> some View {
        BusinessReadCard(title: copy.text("Overview", "نظرة عامة")) {
            BusinessMetric(label: copy.text("Payroll runs", "دورات الرواتب"), value: copy.count(data.runs))
            Divider()
            BusinessMetric(label: copy.text("Payroll employees", "موظفو الرواتب"), value: copy.count(data.employees))
        }
        if let run = data.latest {
            BusinessReadCard(title: copy.text("Latest run", "أحدث دورة")) {
                PayrollBusinessRowDetail(row: .run(run), copy: copy)
            }
        } else {
            FiveEmptyState(systemName: "doc.text", title: copy.unavailable,
                           subtitle: copy.text(
                               "Latest run details were not verified.",
                               "لم يتم التحقق من تفاصيل أحدث دورة."
                           ))
        }
    }

    static func settings(_ data: PayrollBusinessSettings, copy: PayrollBusinessCopy) -> some View {
        BusinessReadCard(title: copy.text("Current settings", "الإعدادات الحالية")) {
            BusinessMetric(label: copy.text("Currency", "العملة"), value: data.currency ?? copy.unavailable)
            Divider()
            BusinessMetric(label: copy.text("Payday", "يوم صرف الرواتب"),
                           value: copy.count(data.payday.map { .verified($0) } ?? .unavailable))
            Text(copy.text("Changes require separately verified access.", "تتطلب التغييرات صلاحية موثقة بشكل مستقل."))
                .font(Font.five.hint).foregroundStyle(Color.five.inkSecondary)
        }
    }

    @ViewBuilder static func finance(_ data: PayrollBusinessFinance, copy: PayrollBusinessCopy) -> some View {
        // Customer invoices only: deliberately no payroll, compensation or company-subscription amounts.
        BusinessReadCard(title: copy.text("Customer invoices", "فواتير العملاء")) {
            BusinessMetric(label: copy.text("Paid invoice total", "إجمالي الفواتير المدفوعة"),
                           value: copy.amount(data.paidInvoices), emphasized: true)
            Divider()
            BusinessMetric(label: copy.text("Open invoice total", "إجمالي الفواتير المفتوحة"),
                           value: copy.amount(data.openInvoices))
            Divider()
            BusinessMetric(label: copy.text("Invoices", "الفواتير"), value: copy.count(data.invoiceCount))
        }
        FiveEmptyState(systemName: "doc.text", title: copy.text("Invoice history unavailable", "سجل الفواتير غير متاح"),
                       subtitle: copy.text(
                           "The verified detail source is not available.",
                           "مصدر التفاصيل الموثق غير متاح."
                       ))
    }

    static func company(_ data: PayrollBusinessCompany, copy: PayrollBusinessCopy) -> some View {
        BusinessReadCard(title: copy.text("Company information", "معلومات الشركة")) {
            BusinessMetric(label: copy.text("Workspace", "مساحة العمل"), value: data.name)
            Divider()
            BusinessMetric(label: copy.text("Industry", "المجال"), value: data.industry ?? copy.unavailable)
            Divider()
            BusinessMetric(label: copy.text("Country", "الدولة"), value: data.country ?? copy.unavailable)
            Divider()
            BusinessMetric(label: copy.text("Currency", "العملة"), value: data.currency ?? copy.unavailable)
        }
    }

    static func billing(_ data: PayrollBusinessBilling, copy: PayrollBusinessCopy) -> some View {
        BusinessReadCard(title: copy.text("Current subscription", "الاشتراك الحالي")) {
            BusinessMetric(label: copy.text("Plan", "الباقة"), value: data.planName)
            Divider()
            BusinessMetric(label: copy.text("Status", "الحالة"), value: copy.status(data.status))
            Divider()
            BusinessMetric(label: copy.text("Renewal", "التجديد"), value: copy.date(data.renewalDate))
            Divider()
            BusinessMetric(label: copy.text("Amount", "المبلغ"), value: copy.amount(data.amount))
        }
    }
}

struct BusinessReadCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space12) {
            Text(title).font(Font.five.sectionTitle).accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(CGFloat.five.cardPadding)
        .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.card))
    }
}

struct BusinessMetric: View {
    let label: String
    let value: String
    var emphasized = false

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(label).font(Font.five.secondary).foregroundStyle(Color.five.inkSecondary)
            Text(value)
                .font(emphasized ? Font.five.numbers(Font.five.sectionTitle) : Font.five.body)
                .foregroundStyle(Color.five.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
