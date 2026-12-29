import CoreNetwork
import DesignSystem
import SwiftUI

/// The server's working-day count for the chosen dates, next to what is left.
struct LeaveQuoteRows: View {
    let form: LeaveDraft
    let copy: LeaveCopy
    /// The words for asking for more than is left.
    var overKey = "quote.over"
    var prominent = false
    let retry: () -> Void

    var body: some View {
        if let problem = form.dateProblem {
            warning(copy.text(key(problem)))
        } else {
            switch form.quote {
            case .counting:
                HStack(spacing: CGFloat.five.space8) {
                    ProgressView()
                    Text(copy.text("quote.counting"))
                }
                .accessibilityElement(children: .combine)
            case let .failed(problem):
                warning(problem.kind == .unreachable ? copy.text("quote.failed") : problem.message
                    ?? copy.text("quote.failed"))
                Button(copy.text("quote.retry"), action: retry)
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("leave-quote-retry")
            case let .ready(quote):
                ready(quote)
            }
        }
    }

    @ViewBuilder
    private func ready(_ quote: LeaveWorkdays) -> some View {
        if prominent {
            Text(line(quote))
                .font(Font.five.title3)
                .foregroundStyle(Color.five.primaryAction)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("leave-quote")
        } else {
            Text(line(quote))
                .font(Font.five.rowTitle)
                .foregroundStyle(Color.five.ink)
                .accessibilityIdentifier("leave-quote")
        }
        if quote.workdays == 0 {
            warning(copy.text("quote.zero"))
        }
        if quote.standardWeekendDays > 0 {
            EmployeeNote(text: copy.text("quote.standardWeekend"))
        }
        if form.isOverBalance {
            warning(copy.text(overKey))
                .accessibilityIdentifier("leave-over-balance")
        }
    }

    private func line(_ quote: LeaveWorkdays) -> String {
        let days = copy.days(Decimal(quote.workdays))
        guard let balance = form.balance else { return days }
        return copy.text("quote.available", days, copy.days(balance.remaining))
    }

    private func key(_ problem: LeaveDraft.DateProblem) -> String {
        switch problem {
        case .endBeforeStart: "dates.order"
        case .tooLong: "dates.tooLong"
        case .outsideWindow: "dates.window"
        }
    }

    private func warning(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.triangle")
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.destructive)
            .fixedSize(horizontal: false, vertical: true)
    }
}
