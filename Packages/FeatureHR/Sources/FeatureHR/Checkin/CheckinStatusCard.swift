import CoreNetwork
import DesignSystem
import SwiftUI

/// What is happening with the latest attempt, and the one thing to do next.
struct CheckinStatusCard: View {
    let model: CheckinModel
    let copy: CheckinCopy
    @Environment(\.openURL) private var openURL

    var body: some View {
        if model.isAvailable {
            status
        } else {
            EmployeeBoardCard(title: copy("stopped.title"), symbol: "exclamationmark.circle") {
                Text(copy.message(.reason("not_available")))
                    .accessibilityIdentifier("checkin-feature-unavailable")
                if model.flow.hasUnresolvedAttempt {
                    EmployeeNote(text: copy("unsettled.noAnswer"))
                }
                EmployeeNote(text: copy("next.askHR"))
                attendanceLink
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        switch model.stage {
        case .ready, .scanning, .faceCheck:
            EmptyView()
        case let .busy(busy):
            EmployeeBoardCard {
                ProgressView(copy(key(busy)))
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("checkin-busy")
            }
        case .done:
            result("done", symbol: "checkmark.seal", tint: Color.five.success)
        case .waitingHR:
            result("waiting", symbol: "clock", tint: Color.five.warning)
        case let .unsettled(reason):
            EmployeeBoardCard(title: copy("unsettled.title"), symbol: "clock", accent: Color.five.warning) {
                EmployeeNote(text: copy(reason == .noAnswer ? "unsettled.noAnswer" : "unsettled.processing"))
                if model.canCheckAgain {
                    FiveButton(copy("unsettled.check")) {
                        Task { await model.checkAgain() }
                    }
                    .accessibilityIdentifier("checkin-check-again")
                } else if model.unidentifiedRecovery {
                    EmployeeNote(text: copy("unsettled.unidentified"))
                        .accessibilityIdentifier("checkin-unidentified")
                    attendanceLink
                }
            }
        case let .stopped(notice):
            EmployeeBoardCard(title: copy("stopped.title"), symbol: "exclamationmark.circle") {
                Text(copy.message(notice))
                    .font(Font.five.body)
                    .foregroundStyle(Color.five.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("checkin-reason")
                next(notice.next)
            }
        }
    }

    private func result(_ key: String, symbol: String, tint: Color) -> some View {
        EmployeeBoardCard(accent: tint) {
            HStack(alignment: .top, spacing: CGFloat.five.space12) {
                Image(systemName: symbol)
                    .font(Font.five.title)
                    .foregroundStyle(tint)
                    .padding(CGFloat.five.space12)
                    .background(
                        key == "done" ? Color.five.badgeApprovedBg : Color.five.badgePendingBg,
                        in: FiveRadius.continuous(FiveRadius.chip)
                    )
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                    Text(copy("\(key).title", model.kind))
                        .font(Font.five.cardTitle)
                        .foregroundStyle(Color.five.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("checkin-\(key)")
                    EmployeeNote(text: copy("\(key).note"))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func next(_ step: CheckinNotice.NextStep) -> some View {
        switch step {
        case .tryAgain:
            FiveButton(copy("next.tryAgain", model.kind), isDisabled: !model.canBegin) {
                Task { await model.begin(model.kind) }
            }
            .accessibilityIdentifier("checkin-retry")
        case .openSettings:
            FiveButton(copy("next.settings")) {
                if let url = URL(string: "app-settings:") {
                    openURL(url)
                }
            }
            attendanceLink
        case .askHR:
            EmployeeNote(text: copy("next.askHR"))
            attendanceLink
        case .none:
            attendanceLink
        }
    }

    @ViewBuilder
    private var attendanceLink: some View {
        if model.context.can(.employee(.attendance)) {
            FiveButton(copy("next.attendance"), role: .ghost) {
                model.context.open(.employee(.attendance))
            }
        }
    }

    private func key(_ busy: CheckinModel.Busy) -> String {
        switch busy {
        case .locating: "busy.locating"
        case .readingCode: "busy.readingCode"
        case .starting: "busy.starting"
        case .confirming: "busy.confirming"
        case .saving: "busy.saving"
        case .checking: "busy.checking"
        }
    }
}
