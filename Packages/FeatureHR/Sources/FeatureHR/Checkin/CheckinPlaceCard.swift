import CoreNetwork
import DesignSystem
import SwiftUI

/// Where the person is, in words and a symbol, never by colour alone.
struct CheckinPlaceCard: View {
    let model: CheckinModel
    let copy: CheckinCopy

    var body: some View {
        EmployeeBoardCard(title: copy("place.title"), symbol: "location") {
            if model.isLocating {
                ProgressView(copy("busy.locating"))
            } else if let place = model.place {
                summary(place)
            } else {
                EmployeeNote(text: copy("place.unchecked"))
            }
            FiveButton(copy("place.check"), role: .secondary, isDisabled: !model.canBegin) {
                Task { await model.checkLocation() }
            }
            .accessibilityIdentifier("checkin-locate")
        }
    }

    @ViewBuilder
    private func summary(_ place: CheckinPlace) -> some View {
        Label(copy(key(place.state)), systemImage: symbol(place.state))
            .font(Font.five.rowTitle)
            .foregroundStyle(place.state == .inside ? Color.five.badgeApprovedFg : Color.five.badgePendingFg)
            .padding(CGFloat.five.space12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                place.state == .inside ? Color.five.badgeApprovedBg : Color.five.badgePendingBg,
                in: FiveRadius.continuous(FiveRadius.chip)
            )
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("checkin-place-state")
        if place.state == .outside, let distance = place.distanceMeters {
            FinanceFact(label: copy("place.distance"), value: copy.meters(distance))
        }
        if let accuracy = place.accuracyMeters {
            FinanceFact(label: copy("place.accuracy"), value: copy.meters(accuracy))
        }
    }

    private func key(_ state: CheckinPlaceState) -> String {
        switch state {
        case .inside: "place.inside"
        case .uncertain: "place.uncertain"
        case .outside: "place.outside"
        case .stale, .unavailable: "place.inaccurate"
        }
    }

    private func symbol(_ state: CheckinPlaceState) -> String {
        switch state {
        case .inside: "checkmark.circle"
        case .uncertain: "questionmark.circle"
        case .outside: "xmark.circle"
        case .stale, .unavailable: "location.slash"
        }
    }
}
