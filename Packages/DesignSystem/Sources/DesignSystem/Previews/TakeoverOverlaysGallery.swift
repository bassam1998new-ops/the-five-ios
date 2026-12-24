#if DEBUG
import SwiftUI

/// Manual fixture controls let a simulator capture each result deterministically.
public struct TakeoverOverlaysGallery: View {
    public enum Scenario: String {
        case ready
        case sheet
        case confirmation
    }

    private enum RequestStage: Equatable {
        case ready
        case pending
        case failed
        case receipt
    }

    private let arabic: Bool
    @State private var stage: RequestStage = .ready
    @State private var showsConfirmation: Bool
    @State private var showsSheet: Bool
    @State private var didFailOnce = false

    public init(arabic: Bool = false, scenario: Scenario = .ready) {
        self.arabic = arabic
        _showsConfirmation = State(initialValue: scenario == .confirmation)
        _showsSheet = State(initialValue: scenario == .sheet)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space16) {
            Text(local("Overlays and safe actions", "النوافذ والإجراءات الآمنة"))
                .font(Font.five.sectionTitle)
                .accessibilityAddTraits(.isHeader)
            Text(local(
                "Preview only. Nothing is sent or deleted.",
                "معاينة فقط. لن يتم إرسال أو حذف أي شيء."
            ))
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.inkSecondary)
            requestContent
            FiveButton(local("Open details sheet", "فتح نافذة التفاصيل"), role: .secondary) {
                showsSheet = true
            }
            .accessibilityIdentifier("preview-open-sheet")
        }
        .foregroundStyle(Color.five.ink)
        .fiveDestructiveConfirmation(
            isPresented: $showsConfirmation,
            copy: FiveConfirmationCopy(
                title: local("Remove this draft?", "هل تريد إزالة هذه المسودة؟"),
                explanation: local(
                    "This example affects only the preview draft.",
                    "يؤثر هذا المثال على مسودة المعاينة فقط."
                ),
                confirmTitle: local("Remove draft", "إزالة المسودة"),
                cancelTitle: local("Cancel", "إلغاء")
            ),
            onConfirm: {
                if stage == .ready {
                    stage = .pending
                }
            }
        )
        .sheet(isPresented: $showsSheet) {
            FiveNativeActionSheet(
                title: local("Request details", "تفاصيل الطلب"),
                closeTitle: local("Done", "تم")
            ) {
                VStack(alignment: .leading, spacing: CGFloat.five.space16) {
                    Text(local("This sheet can scroll when text is larger.", "يمكن تمرير النافذة عند تكبير النص."))
                        .font(Font.five.headline)
                    ForEach(1 ... 8, id: \.self) { index in
                        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                            let number = FiveLocale.formatInteger(index, locale: galleryLocale)
                            Text(verbatim: "\(local("Example item", "عنصر تجريبي")) \(number)")
                                .font(Font.five.headline)
                            Text(local(
                                "A longer description demonstrates wrapping with larger accessibility text.",
                                "وصف أطول يوضّح التفاف النص عند استخدام أحجام الخط الأكبر لسهولة الوصول."
                            ))
                            .font(Font.five.secondary)
                            .foregroundStyle(Color.five.inkSecondary)
                        }
                        Divider()
                    }
                }
            }
            .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
            .environment(\.locale, galleryLocale)
        }
    }

    @ViewBuilder
    private var requestContent: some View {
        switch stage {
        case .ready:
            FiveButton(local("Remove draft", "إزالة المسودة"), role: .destructive) {
                showsConfirmation = true
            }
            .accessibilityIdentifier("preview-remove-draft")
        case .pending:
            FiveDataStatePanel(
                state: .loading,
                title: local("Removing draft", "جارٍ إزالة المسودة"),
                detail: local(
                    "The request is in progress. Don’t submit it again.",
                    "الطلب قيد التنفيذ. لا ترسله مجددًا."
                )
            )
            FiveButton(local("Remove draft", "إزالة المسودة"), role: .destructive, isLoading: true) {}
            FiveButton(local("Complete preview request", "إكمال الطلب التجريبي"), role: .secondary) {
                if didFailOnce {
                    stage = .receipt
                } else {
                    didFailOnce = true
                    stage = .failed
                }
            }
            .accessibilityIdentifier("preview-complete-request")
        case .failed:
            FiveDataStatePanel(
                state: .unavailable,
                title: local("No confirmation received", "لم يصل تأكيد"),
                detail: local(
                    "Retry the same simulated request. No successful removal has been recorded.",
                    "أعد محاولة الطلب التجريبي نفسه. لم يتم تسجيل إزالة ناجحة."
                ),
                actionTitle: local("Try again", "إعادة المحاولة"),
                onAction: { stage = .pending }
            )
        case .receipt:
            FiveDataStatePanel(
                state: .success,
                title: local("Draft removed", "تمت إزالة المسودة"),
                detail: local(
                    "Preview receipt #1. No real draft was changed.",
                    "إيصال المعاينة رقم 1. لم تتغير أي مسودة حقيقية."
                )
            )
            .accessibilityIdentifier("preview-removal-receipt")
            FiveButton(local("Reset preview", "إعادة ضبط المعاينة"), role: .ghost) {
                didFailOnce = false
                stage = .ready
            }
        }
    }

    private var galleryLocale: Locale {
        Locale(identifier: arabic ? "ar_SA" : "en_US")
    }

    private func local(_ english: String, _ arabicText: String) -> String {
        arabic ? arabicText : english
    }
}
#endif
