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
                // No management metric is available from the current safe contract.
                ManagementStateRow(copy.text("summaryUnavailable"), icon: "chart.bar.xaxis")
                    .accessibilityIdentifier("management-metrics-unavailable")
            }
            if !model.approvalKinds.isEmpty, let onOpenRequests {
                Section {
                    Button(action: onOpenRequests) {
                        ManagementRecordRow(
                            title: copy.text("openRequests"), subtitle: nil, status: nil, opensDetail: true
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("management-open-requests")
                }
            }
            if case .granted = model.grants.people, let onOpenPeople {
                Section {
                    Button(action: onOpenPeople) {
                        ManagementRecordRow(
                            title: copy.text("openPeople"), subtitle: nil, status: nil, opensDetail: true
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("management-open-people")
                }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #else
        .listStyle(.inset)
        #endif
        .accessibilityIdentifier("management-home")
        .task(id: model.accessRevision) { await model.loadHome() }
        .refreshable { await model.loadHome() }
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
            VStack(alignment: .leading, spacing: CGFloat.five.space8) {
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
            .padding(.vertical, CGFloat.five.space8)
        }
    }
}
