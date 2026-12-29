import CoreContracts
import CoreNetwork
import DesignSystem
import SwiftUI

/// The actual server's visible counts, with no invented company total or new action.
struct ManagementHomeOverviewSections: View {
    let model: ManagementHomeOverviewModel
    let overview: ManagementHomeOverview?

    private var copy: ApprovalsCopy { ApprovalsCopy(language: model.context.language) }

    var body: some View {
        if let overview {
            tiles(overview)
            approvals(overview)
        } else {
            Section(copy("home.overview")) {
                Text(copy("home.overviewUnavailable"))
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityIdentifier("management-overview-unavailable")
            }
        }
    }

    @ViewBuilder
    private func tiles(_ overview: ManagementHomeOverview) -> some View {
        let visible = model.visibleTiles(overview)
        if !visible.isEmpty {
            Section(copy("home.overview")) {
                ForEach(visible) { tile in
                    tileRow(tile)
                }
            }
        }
    }

    @ViewBuilder
    private func tileRow(_ tile: ManagementHomeOverview.Tile) -> some View {
        let key = "home.overview.\(tile.id.rawValue)"
        let identifier = "management-overview-\(tile.id.rawValue)"
        if let page = model.destination(tile) {
            Button {
                guard model.destination(tile) == page else { return }
                model.context.open(page)
            } label: {
                readingRow(key, tile.reading, opensPage: true)
            }
            .accessibilityIdentifier(identifier)
        } else {
            readingRow(key, tile.reading)
                .accessibilityIdentifier(identifier)
        }
    }

    @ViewBuilder
    private func approvals(_ overview: ManagementHomeOverview) -> some View {
        let leave = model.approvalReading(overview, attendance: false)
        let attendance = model.approvalReading(overview, attendance: true)
        if leave != nil || attendance != nil {
            Section(copy("home.phoneQueues")) {
                if let leave {
                    readingRow("home.phoneQueues.leave", leave)
                        .accessibilityIdentifier("management-overview-leave")
                }
                if let attendance {
                    readingRow("home.phoneQueues.attendance", attendance)
                        .accessibilityIdentifier("management-overview-attendance")
                }
            }
        }
    }

    private func readingRow(
        _ key: String, _ reading: ManagementHomeReading, opensPage: Bool = false
    ) -> some View {
        FiveRecordRow(copy(key), subtitle: value(reading), showsChevron: opensPage)
            .accessibilityElement(children: .combine)
    }

    private func value(_ reading: ManagementHomeReading) -> String {
        switch reading {
        case let .loaded(count): copy.number(count)
        case let .partial(count): copy.format("home.overviewPartial", copy.number(count))
        case .unavailable, .notAdmitted: copy("home.overviewUnavailable")
        }
    }
}
