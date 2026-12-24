#if DEBUG
import SwiftUI

/// Local, deterministic draft fixture. It never sends or deletes real records.
struct TakeoverDraftPreviewFlow {
    enum Phase: Equatable {
        case ready
        case pending
        case failed
        case receipt
    }

    private(set) var phase: Phase = .ready
    private(set) var attempts = 0

    mutating func confirmRemoval() {
        guard phase == .ready else {
            return
        }
        attempts = 1
        phase = .pending
    }

    mutating func retryRemoval() {
        guard phase == .failed else {
            return
        }
        attempts += 1
        phase = .pending
    }

    mutating func completePreviewAttempt() {
        guard phase == .pending else {
            return
        }
        phase = attempts == 1 ? .failed : .receipt
    }
}

public struct TakeoverOverlaysGallery: View {
    public enum Scenario: String {
        case ready
        case sheet
        case confirmation
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let arabic: Bool
    @State private var draft = TakeoverDraftPreviewFlow()
    @State private var showsConfirmation: Bool
    @State private var showsSheet: Bool
    @State private var feedback: FiveActionFeedback?

    public init(arabic: Bool = false, scenario: Scenario = .ready) {
        self.arabic = arabic
        _showsConfirmation = State(initialValue: scenario == .confirmation)
        _showsSheet = State(initialValue: scenario == .sheet)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space16) {
            Text(local("Leave request draft", "مسودة طلب إجازة"))
                .font(Font.five.screenTitle)
                .accessibilityAddTraits(.isHeader)
            Text(local(
                "Sample draft. Nothing is sent or deleted outside this preview.",
                "مسودة تجريبية. لن يتم إرسال أو حذف أي شيء خارج المعاينة."
            ))
            .font(Font.five.hint)
            .foregroundStyle(Color.five.inkSecondary)
            VStack(alignment: .leading, spacing: CGFloat.five.space16) {
                requestContent
            }
            .animation(reduceMotion ? nil : FiveMotion.reduceMotionCrossfade, value: draft.phase)
        }
        .foregroundStyle(Color.five.ink)
        .fiveActionFeedback(feedback)
        .fiveDestructiveConfirmation(
            isPresented: $showsConfirmation,
            copy: FiveConfirmationCopy(
                title: local("Remove this leave draft?", "هل تريد إزالة مسودة الإجازة؟"),
                explanation: local(
                    "The sample draft will no longer appear in this preview.",
                    "لن تظهر المسودة التجريبية في هذه المعاينة بعد إزالتها."
                ),
                confirmTitle: local("Remove draft", "إزالة المسودة"),
                cancelTitle: local("Cancel", "إلغاء")
            ),
            onConfirm: { draft.confirmRemoval() }
        )
        .sheet(isPresented: $showsSheet) {
            FiveNativeActionSheet(
                title: local("Request details", "تفاصيل الطلب"),
                closeTitle: local("Close", "إغلاق")
            ) {
                VStack(alignment: .leading, spacing: CGFloat.five.space16) {
                    detailRow(local("Type", "النوع"), local("Annual leave", "إجازة سنوية"))
                    Divider()
                    detailRow(
                        local("Start date", "تاريخ البدء"),
                        local("9 Mar 2026", "9 مارس 2026")
                    )
                    Divider()
                    detailRow(
                        local("End date", "تاريخ الانتهاء"),
                        local("11 Mar 2026", "11 مارس 2026")
                    )
                    Divider()
                    detailRow(local("Requested days", "عدد أيام الإجازة"), requestedDays)
                    Divider()
                    detailRow(local("Status", "الحالة"), local("Draft", "مسودة"))
                    Divider()
                    detailRow(
                        local("Note", "ملاحظة"),
                        local(
                            "Sample request for personal time. This detail is for layout testing only.",
                            "طلب تجريبي لإجازة شخصية. هذه التفاصيل لاختبار التصميم فقط."
                        )
                    )
                }
            }
            .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
            .environment(\.locale, galleryLocale)
        }
        .task(id: draft.phase) {
            guard draft.phase == .pending else {
                return
            }
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                return
            }
            guard !Task.isCancelled else {
                return
            }
            draft.completePreviewAttempt()
            switch draft.phase {
            case .failed:
                feedback = FiveActionFeedback(
                    id: UUID(),
                    kind: .failure,
                    announcement: local(
                        "Sample removal not confirmed. Try again.",
                        "لم يتم تأكيد إزالة المسودة التجريبية. أعد المحاولة."
                    )
                )
            case .receipt:
                feedback = FiveActionFeedback(
                    id: UUID(),
                    kind: .success,
                    announcement: local(
                        "Sample draft removed. No real draft was changed.",
                        "تمت إزالة المسودة التجريبية. لم تتغير أي مسودة حقيقية."
                    )
                )
            case .ready, .pending:
                break
            }
        }
    }

    @ViewBuilder
    private var requestContent: some View {
        switch draft.phase {
        case .ready:
            draftSummary
            FiveButton(local("View details", "عرض التفاصيل"), role: .secondary) {
                showsSheet = true
            }
            .accessibilityIdentifier("preview-open-sheet")
            FiveButton(local("Remove draft", "إزالة المسودة"), role: .destructive) {
                showsConfirmation = true
            }
            .accessibilityIdentifier("preview-remove-draft")
        case .pending:
            FiveDataStatePanel(
                state: .loading,
                title: local("Removing draft", "جارٍ إزالة المسودة"),
                detail: local("Please wait for confirmation.", "يرجى انتظار التأكيد.")
            )
        case .failed:
            FiveDataStatePanel(
                state: .unavailable,
                title: local("No removal confirmed", "لم يتم تأكيد الإزالة"),
                detail: local(
                    "Retry the same sample removal request.",
                    "أعد محاولة طلب إزالة المسودة التجريبية نفسه."
                ),
                actionTitle: local("Try again", "إعادة المحاولة"),
                onAction: { draft.retryRemoval() }
            )
        case .receipt:
            FiveDataStatePanel(
                state: .success,
                title: local("Draft removed", "تمت إزالة المسودة"),
                detail: local(
                    "Sample receipt #1. No real draft was changed.",
                    "إيصال تجريبي رقم 1. لم تتغير أي مسودة حقيقية."
                )
            )
            .accessibilityIdentifier("preview-removal-receipt")
            FiveButton(local("Reset preview", "إعادة ضبط المعاينة"), role: .ghost) {
                draft = TakeoverDraftPreviewFlow()
                feedback = nil
            }
        }
    }

    private var draftSummary: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            Text(local("Annual leave", "إجازة سنوية"))
                .font(Font.five.cardTitle)
            Text(local("9–11 Mar 2026", "9–11 مارس 2026"))
                .font(Font.five.secondary)
            Text(verbatim: "\(requestedDays) \(local("days", "أيام"))")
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
        }
        .padding(CGFloat.five.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.card))
    }

    private var requestedDays: String {
        FiveLocale.formatInteger(3, locale: galleryLocale)
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(label)
                .font(Font.five.headline)
                .foregroundStyle(Color.five.inkSecondary)
            Text(value)
                .font(Font.five.body)
                .foregroundStyle(Color.five.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var galleryLocale: Locale {
        Locale(identifier: arabic ? "ar_SA" : "en_US")
    }

    private func local(_ english: String, _ arabicText: String) -> String {
        arabic ? arabicText : english
    }
}
#endif
