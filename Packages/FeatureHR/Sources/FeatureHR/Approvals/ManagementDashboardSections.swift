import CoreNetwork
import DesignSystem
import SwiftUI

/// The server's home figures, shown only where that feature is on.
struct ManagementDashboardSections: View {
    let load: LiveLoad<ManagementDashboard>
    let language: FiveAppLanguage
    let retry: () async -> Void

    private var copy: ApprovalsCopy {
        ApprovalsCopy(language: language)
    }

    var body: some View {
        Section(copy("home.week")) {
            if load.value == nil || load.problem != nil {
                LiveStateView(load, language: language, retry: retry) { _ in EmptyView() }
            }
            if let value = load.value {
                if value.weekNotCounted {
                    figure("home.present", copy("home.notCounted"))
                    figure("home.late", copy("home.notCounted"))
                }
                if let present = value.daysPresent {
                    figure("home.present", copy.number(present))
                }
                if let late = value.daysLate {
                    figure("home.late", copy.number(late))
                }
                if let pending = value.pendingApprovals {
                    figure("home.pendingLeaveAttendance", copy.number(pending))
                }
                // The existing server cannot distinguish unavailable unread count from zero.
                // Only show a positive returned count; no false "zero unread" claim.
                if value.unreadNotifications > 0 {
                    figure("home.unread", copy.number(value.unreadNotifications))
                }
            }
        }
        if let activity = load.value?.activity, !activity.isEmpty {
            Section(copy("home.activity")) {
                ForEach(activity) { row in
                    VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                        Text(row.title)
                            .font(Font.five.body)
                        Text(copy.received(row.occurredAt))
                            .font(Font.five.secondary)
                            .foregroundStyle(Color.five.inkSecondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func figure(_ key: String, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(copy(key))
                Spacer(minLength: CGFloat.five.space8)
                Text(value).font(Font.five.numbers(Font.five.body))
            }
            VStack(alignment: .leading) {
                Text(copy(key))
                Text(value).font(Font.five.numbers(Font.five.body))
            }
        }
        .foregroundStyle(Color.five.ink)
        .accessibilityElement(children: .combine)
    }
}
