import CoreNetwork
import DesignSystem
import SwiftUI

public struct ManagementHomeView: View {
    private let model: ManagementReadModel
    private let copy: ManagementCopy
    private let onOpenRequests: (() -> Void)?
    private let onOpenPeople: (() -> Void)?

    public init(
        model: ManagementReadModel, language: FiveAppLanguage,
        onOpenRequests: (() -> Void)? = nil, onOpenPeople: (() -> Void)? = nil
    ) {
        self.model = model
        copy = ManagementCopy(language: language)
        self.onOpenRequests = onOpenRequests
        self.onOpenPeople = onOpenPeople
    }

    public var body: some View {
        List {
            Section {
                identity
                    .listRowInsets(identityInsets)
                // No management metric is available from the current safe contract.
                ManagementStateRow(copy.text("summaryUnavailable"), icon: "chart.bar.xaxis")
                    .listRowInsets(summaryInsets)
                    .accessibilityIdentifier("management-metrics-unavailable")
            }
            if requestAction != nil || peopleAction != nil {
                Section {
                    if let requestAction {
                        shortcut(
                            copy.text("openRequests"),
                            identifier: "management-open-requests",
                            action: requestAction
                        )
                    }
                    if let peopleAction {
                        shortcut(copy.text("openPeople"), identifier: "management-open-people", action: peopleAction)
                    }
                }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        #else
        .listStyle(.inset)
        #endif
        .accessibilityIdentifier("management-home")
        .task(id: model.accessRevision) { await model.loadHome() }
        .refreshable { await model.loadHome() }
    }

    private var requestAction: (() -> Void)? {
        model.approvalKinds.isEmpty ? nil : onOpenRequests
    }

    private var peopleAction: (() -> Void)? {
        guard case .granted = model.grants.people else { return nil }
        return onOpenPeople
    }

    private var identityInsets: EdgeInsets {
        EdgeInsets(
            top: CGFloat.five.space8, leading: CGFloat.five.space16,
            bottom: CGFloat.five.space8, trailing: CGFloat.five.space16
        )
    }

    private var summaryInsets: EdgeInsets {
        EdgeInsets(
            top: CGFloat.five.space4, leading: CGFloat.five.space16,
            bottom: CGFloat.five.space4, trailing: CGFloat.five.space16
        )
    }

    private func shortcut(_ title: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ManagementRecordRow(title: title, subtitle: nil, status: nil, opensDetail: true)
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(
            top: 0, leading: CGFloat.five.space16, bottom: 0, trailing: CGFloat.five.space16
        ))
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder
    private var identity: some View {
        switch model.dashboard {
        case .idle, .loading: ProgressView(copy.common("loading"))
        case .denied: ManagementStateRow(copy.common("accessDenied"), icon: "lock")
        case .unavailable, .empty:
            ManagementStateRow(
                copy.text("identityUnavailable"), icon: "exclamationmark.circle", retryLabel: copy.common("retry"),
                retry: { Task { await model.loadDashboard() } }
            )
        case let .content(identity):
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                if let name = identity.organizationName, !name.isEmpty {
                    Text(name)
                        .font(Font.five.sectionTitle)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("management-workspace-name")
                }
                if let name = identity.displayName, !name.isEmpty {
                    Text(name).font(Font.five.secondary).foregroundStyle(Color.five.inkSecondary)
                }
                if identity.organizationName?.isEmpty != false, identity.displayName?.isEmpty != false {
                    Text(copy.text("identityUnavailable")).font(Font.five.secondary)
                }
            }
        }
    }
}
