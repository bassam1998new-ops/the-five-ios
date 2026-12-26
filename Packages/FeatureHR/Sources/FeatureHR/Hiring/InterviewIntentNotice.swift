import CoreNetwork
import DesignSystem
import SwiftUI

/// Render the same per-row intent truthfully in either route. Only the owner can retry it.
struct InterviewIntentNotice: View {
    let intent: InterviewIntent
    let language: FiveAppLanguage
    var canRetry = true
    let retry: () async -> Void

    private var copy: HiringCopy { HiringCopy(language: language) }

    var body: some View {
        if intent.isSending {
            ProgressView(copy("applicationInterview.checking"))
                .accessibilityIdentifier("application-interview-checking")
        } else if !intent.isRetired {
            if intent.write.unconfirmedDraft != nil {
                HiringNote(copy("applicationInterview.unconfirmed"), symbol: "exclamationmark.circle")
                    .accessibilityIdentifier("application-interview-unconfirmed")
                if let notice = intent.notice { text(notice) }
                Button(copy("recheck.action")) { Task { await retry() } }
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .disabled(!canRetry)
                    .accessibilityIdentifier("application-interview-retry")
            } else if let notice = intent.notice {
                text(notice)
            } else if let problem = intent.write.problem {
                HiringNote(LiveCopy.title(problem, language: language))
                    .accessibilityIdentifier("application-interview-refused")
            }
        }
    }

    private func text(_ notice: InterviewIntent.Notice) -> some View {
        let key = switch notice {
        case .confirmed: "applicationInterview.confirmed"
        case .earlierReceipt: "applicationInterview.earlier"
        case .changed: "applicationInterview.changed"
        case .observed: "applicationInterview.observed"
        case .unavailable: "applicationInterview.unavailable"
        }
        return HiringNote(copy(key)).accessibilityIdentifier("application-interview-notice")
    }
}
