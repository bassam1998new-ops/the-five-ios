import CoreNetwork
import DesignSystem
import SwiftUI

/// The server's home figures, shown only where that feature is on.
struct ManagementDashboardSections: View {
    let load: LiveLoad<ManagementDashboard>
    let language: FiveAppLanguage
    let retry: () async -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    private var copy: ApprovalsCopy {
        ApprovalsCopy(language: language)
    }

    var body: some View {
        if load.value == nil || load.problem != nil {
            Section {
                LiveStateView(load, language: language, retry: retry) { _ in EmptyView() }
            }
        }
        if let value = load.value {
            // No current management overview can mean an older server OR a withdrawn board.
            // Never fall back to the legacy combined pending total.
            if value.overview != nil {
                week(value)
            }
            // The existing server cannot distinguish unavailable unread count from zero.
            // Only show a positive returned personal count.
            if value.unreadNotifications > 0 {
                Section {
                    figure("home.unread", copy.number(value.unreadNotifications))
                }
            }
        }
        if let activity = load.value?.activity, !activity.isEmpty {
            Section(copy("home.activity")) {
                ForEach(activity) { row in
                    FiveRecordRow(
                        row.title, subtitle: copy.received(row.occurredAt), leading: .symbol("clock")
                    )
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    @ViewBuilder
    private func week(_ value: ManagementDashboard) -> some View {
        if value.weekNotCounted || value.daysPresent != nil || value.daysLate != nil {
            Section(copy("home.week")) {
                LazyVGrid(
                    columns: Array(
                        repeating: GridItem(.flexible(), spacing: CGFloat.five.space8),
                        count: textSize.isAccessibilitySize ? 1 : 2
                    ),
                    spacing: CGFloat.five.space8
                ) {
                    if value.weekNotCounted {
                        figure("home.present", copy("home.notCounted"))
                        figure("home.late", copy("home.notCounted"))
                    } else {
                        if let present = value.daysPresent {
                            figure("home.present", copy.number(present))
                        }
                        if let late = value.daysLate {
                            figure("home.late", copy.number(late))
                        }
                    }
                }
            }
        }
    }

    private func figure(_ key: String, _ value: String) -> some View {
        FiveMetricTile(copy(key), value: value)
            .accessibilityElement(children: .combine)
    }
}
