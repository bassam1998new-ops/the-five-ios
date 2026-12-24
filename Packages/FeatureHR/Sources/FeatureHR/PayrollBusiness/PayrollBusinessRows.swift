import CoreNetwork
import DesignSystem
import SwiftUI

struct PayrollBusinessRowLabel: View {
    let row: PayrollBusinessRow
    let copy: PayrollBusinessCopy

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            switch row {
            case let .run(run):
                Text(copy.period(run.period)).font(Font.five.rowTitle)
                Text(copy.status(run.status)).font(Font.five.hint).foregroundStyle(Color.five.inkSecondary)
                Text(copy.amount(run.net)).font(Font.five.numbers(Font.five.body))
            case let .employee(employee):
                Text(employee.displayName).font(Font.five.rowTitle)
                if let title = employee.jobTitle {
                    secondary(title)
                }
                if let team = employee.teamLabel {
                    secondary(team)
                }
            case let .report(report):
                Text(copy.report(report.key)).font(Font.five.rowTitle)
                secondary(copy.available(report.isAvailable))
            case let .invoice(invoice):
                Text(invoice.number.map(FiveLocalization.isolateLTR) ?? copy.text("Invoice", "فاتورة"))
                    .font(Font.five.rowTitle)
                secondary(copy.date(invoice.issuedDate))
                secondary(copy.status(invoice.status))
                Text(copy.amount(invoice.total)).font(Font.five.numbers(Font.five.body))
            case let .audit(event):
                Text(event.actionLabel).font(Font.five.rowTitle)
                secondary(copy.date(event.date))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func secondary(_ value: String) -> some View {
        Text(value).font(Font.five.secondary).foregroundStyle(Color.five.inkSecondary)
    }
}

struct PayrollBusinessRowDetail: View {
    let row: PayrollBusinessRow
    let copy: PayrollBusinessCopy

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space12) {
            PayrollBusinessRowLabel(row: row, copy: copy)
            Divider()
            switch row {
            case let .run(run):
                BusinessMetric(label: copy.text("Employees", "الموظفون"), value: copy.count(run.employees))
                BusinessMetric(label: copy.text("Gross total", "الإجمالي قبل الخصم"), value: copy.amount(run.gross))
                BusinessMetric(label: copy.text("Deductions", "الخصومات"), value: copy.amount(run.deductions))
                BusinessMetric(
                    label: copy.text("Net total", "صافي الإجمالي"),
                    value: copy.amount(run.net),
                    emphasized: true
                )
            case let .employee(employee):
                BusinessMetric(label: copy.text("Position", "الوظيفة"), value: employee.jobTitle ?? copy.unavailable)
                BusinessMetric(label: copy.text("Team", "الفريق"), value: employee.teamLabel ?? copy.unavailable)
                Text(copy.text(
                    "Individual salary and bank details are not included.",
                    "تفاصيل الراتب الفردي والبنك غير مدرجة."
                ))
                .font(Font.five.hint).foregroundStyle(Color.five.inkSecondary)
            case let .report(report):
                BusinessMetric(label: copy.text("Record count", "عدد السجلات"), value: copy.count(report.recordCount))
                Text(copy.text(
                    "The report body is not available in this read-only view.",
                    "محتوى التقرير غير متاح في عرض القراءة فقط."
                ))
                .font(Font.five.hint).foregroundStyle(Color.five.inkSecondary)
            case let .invoice(invoice):
                BusinessMetric(
                    label: copy.text("Invoice number", "رقم الفاتورة"),
                    value: invoice.number ?? copy.unavailable
                )
                BusinessMetric(label: copy.text("Issued", "تاريخ الإصدار"), value: copy.date(invoice.issuedDate))
                BusinessMetric(
                    label: copy.text("Total", "الإجمالي"),
                    value: copy.amount(invoice.total),
                    emphasized: true
                )
            case let .audit(event):
                BusinessMetric(label: copy.text("Date", "التاريخ"), value: copy.date(event.date))
                Text(copy.text("Private audit metadata is not shown.", "بيانات التدقيق الخاصة غير معروضة."))
                    .font(Font.five.hint).foregroundStyle(Color.five.inkSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("business-read-detail")
    }
}
