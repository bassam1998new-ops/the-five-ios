import CoreNetwork
import DesignSystem
import QuickLook
import SwiftUI

struct PayslipDetailView: View {
    let model: PayslipsModel
    let id: UUID
    @State private var privacy = AmountPrivacy.shared
    @State private var requestedPDF = false
    @Environment(\.scenePhase) private var scenePhase

    private var copy: PayslipsCopy {
        PayslipsCopy(language: model.context.language)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: CGFloat.five.space16) {
                if model.detail.problem?.kind == .notFound {
                    notAvailable
                } else {
                    LiveStateView(
                        model.detail, language: model.context.language, retry: { await model.loadDetail(id) },
                        content: { detail in
                            if detail.summary.id == id {
                                content(detail)
                                PayslipProblemSection(model: model.problemModel(for: id))
                            }
                        }
                    )
                }
            }
            .padding(CGFloat.five.screenMargin)
        }
        .background(Color.five.canvas)
        .navigationTitle(copy.text("detail.title"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) { AmountPrivacyButton(copy: copy) }
        }
        .task(id: scenePhase == .active) {
            guard scenePhase == .active else { return }
            await model.activateDetail(id)
        }
        .task(id: requestedPDF) {
            guard requestedPDF, scenePhase == .active else { return }
            await model.openPDF(id)
            if !Task.isCancelled { requestedPDF = false }
        }
        .refreshable {
            await model.loadDetail(id)
            await model.problemModel(for: id).load()
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .background {
                requestedPDF = false
                model.retireForBackground()
            }
        }
        .onChange(of: model.canOpenPDF) { _, available in
            if !available { requestedPDF = false; model.removePDF() }
        }
        .quickLookPreview(pdfSelection)
        .onDisappear {
            requestedPDF = false
            // Quick Look can cover this page. Leave its active copy alone until it is closed.
            model.closeDetail(id)
        }
    }

    private var pdfSelection: Binding<URL?> {
        Binding(get: { model.canOpenPDF ? model.pdfURL : nil }, set: { url in
            if url == nil {
                model.removePDF()
            }
        })
    }

    private var notAvailable: some View {
        EmployeeBoardCard(title: copy.text("detail.missing.title"), symbol: "doc.text") {
            EmployeeNote(text: copy.text("detail.missing.detail"))
        }
        .accessibilityIdentifier("payslip-missing")
    }

    @ViewBuilder
    private func content(_ detail: PayslipDetail) -> some View {
        header(detail)
        lines(
            copy.text("detail.earnings"), detail.earnings,
            total: (copy.text("detail.totalEarnings"), detail.totalEarnings), currency: detail.summary.currency
        )
        lines(
            copy.text("detail.deductions"), detail.deductions,
            total: (copy.text("detail.totalDeductions"), detail.totalDeductions), currency: detail.summary.currency
        )
        if model.canOpenPDF {
            pdfButton
        } else if model.pdfFeatureRefused {
            EmployeeNote(text: copy.text("pdf.featureUnavailable"))
                .accessibilityIdentifier("payslip-pdf-unavailable")
        }
    }

    private func header(_ detail: PayslipDetail) -> some View {
        EmployeeBoardCard(accent: Color.five.primaryAction) {
            Text(copy.month(detail.summary.period))
                .font(Font.five.cardTitle)
                .foregroundStyle(Color.five.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("payslip-detail")
            if let company = detail.companyName {
                EmployeeNote(text: company)
            }
            if let name = detail.employeeName {
                EmployeeNote(text: name)
            }
            Divider()
            Text(copy.text("detail.net"))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
            AmountText(
                amount: detail.summary.net,
                currency: detail.summary.currency,
                copy: copy,
                font: .five.largeTitle
            )
            FiveStatusBadge(
                kind: detail.summary.paidAt == nil ? .draft : .approved, label: copy.status(detail.summary.paidAt)
            )
            if let payment = payment(detail) {
                EmployeeNote(text: payment)
            }
        }
    }

    private func payment(_ detail: PayslipDetail) -> String? {
        let parts = [detail.paymentMethod.map(copy.method), detail.account.map { "\u{2066}\($0)\u{2069}" }]
            .compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func lines(
        _ title: String, _ lines: [PayslipLine], total: (label: String, amount: Decimal), currency: String
    ) -> some View {
        EmployeeBoardCard(title: title) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                AmountRow(label: label(line), amount: line.amount, currency: currency, copy: copy)
            }
            Divider()
            AmountRow(label: total.label, amount: total.amount, currency: currency, copy: copy)
        }
    }

    private func label(_ line: PayslipLine) -> String {
        model.context.isArabic && !line.arabicLabel.isEmpty ? line.arabicLabel : line.label
    }

    private var pdfButton: some View {
        VStack(spacing: CGFloat.five.space8) {
            FiveButton(copy.text("pdf.open"), role: .secondary, isLoading: model.isOpeningPDF) {
                requestedPDF = true
            }
            .accessibilityIdentifier("payslip-pdf")
            .disabled(scenePhase != .active || requestedPDF || !model.canRequestPDF)
            if privacy.isHidden {
                EmployeeNote(text: copy.text("pdf.hiddenWarning"))
            }
            if model.requiresPDFReview {
                EmployeeNote(text: copy.text("pdf.changed"))
                    .accessibilityIdentifier("payslip-pdf-review")
            } else if model.pdfProblem != nil {
                EmployeeNote(text: model.pdfProblem?.message ?? copy.text("pdf.failed"))
                    .accessibilityIdentifier("payslip-pdf-problem")
            }
        }
    }
}
