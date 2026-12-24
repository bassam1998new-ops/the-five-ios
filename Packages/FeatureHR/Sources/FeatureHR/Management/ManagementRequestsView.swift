import CoreNetwork
import DesignSystem
import SwiftUI

public struct ManagementRequestsView: View {
    @State private var selection: ManagementApprovalKey?
    private let model: ManagementReadModel
    private let copy: ManagementCopy

    public init(model: ManagementReadModel, language: FiveAppLanguage) {
        self.model = model
        copy = ManagementCopy(language: language)
    }

    public var body: some View {
        List {
            if !model.approvalKinds.isEmpty {
                Section { filters }
                ForEach(model.visibleApprovalKinds, id: \.self) { kind in
                    Section(copy.kind(kind)) { content(kind) }
                }
            } else {
                Section {
                    if case .denied = model.grants.approvals {
                        ManagementStateRow(copy.common("accessDenied"), icon: "lock")
                    } else {
                        ManagementStateRow(copy.text("requestsUnavailable"), icon: "exclamationmark.circle")
                    }
                }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #else
        .listStyle(.inset)
        #endif
        .searchable(
            text: Binding(get: { model.approvalSearch }, set: { model.setApprovalSearch($0) }),
            prompt: Text(copy.common("search"))
        )
        .accessibilityIdentifier("management-requests")
        .task(id: model.accessRevision) { await model.loadApprovals() }
        .refreshable { await model.loadApprovals() }
        .onChange(of: model.accessRevision) { _, _ in selection = nil }
        .sheet(item: $selection) { key in
            ManagementPresentation(copy: copy, close: closeDetail) {
                if let row = model.approvalRecord(key) {
                    Section {
                        ManagementDetailField(title: copy.text("kind"), value: copy.kind(row.id.kind))
                        ManagementDetailField(title: copy.text("status"), value: copy.status(row.status))
                        ManagementDetailField(title: copy.text("created"), value: copy.instant(row.createdAt))
                        Text(copy.text("readOnly")).font(Font.five.hint)
                    }
                    Section {
                        Text(row.title).font(Font.five.sectionTitle).accessibilityAddTraits(.isHeader)
                        if !row.subtitle.isEmpty {
                            ManagementDetailField(title: copy.text("note"), value: row.subtitle)
                        }
                    }
                    .accessibilityIdentifier("management-request-detail")
                } else {
                    ManagementStateRow(copy.text("detailUnavailable"), icon: "exclamationmark.circle")
                }
            }
        }
    }

    private func closeDetail() {
        selection = nil
    }

    @ViewBuilder
    private var filters: some View {
        Picker(
            copy.text("kind"),
            selection: Binding(get: { model.approvalKind }, set: { model.setApprovalKind($0) })
        ) {
            Text(copy.text("kind.all")).tag(nil as ManagementApprovalKind?)
            ForEach(model.approvalKinds, id: \.self) { kind in
                Text(copy.kind(kind)).tag(Optional(kind))
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("management-request-kind")
        Picker(
            copy.text("status"),
            selection: Binding(get: { model.approvalStatus }, set: { model.setApprovalStatus($0) })
        ) {
            ForEach(ManagementApprovalStatus.allCases, id: \.self) { status in
                Text(copy.text("status.\(status.rawValue)"))
                    .tag(status)
                    .accessibilityIdentifier("management-request-status-\(status.rawValue)")
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("management-request-status")
    }

    @ViewBuilder
    private func content(_ kind: ManagementApprovalKind) -> some View {
        switch model.approvals[kind] ?? .idle {
        case .idle, .loading: ProgressView(copy.common("loading"))
        case .denied: ManagementStateRow(copy.common("accessDenied"), icon: "lock")
        case .unavailable:
            ManagementStateRow(
                copy.text("requestsUnavailable"), icon: "exclamationmark.circle", retryLabel: copy.common("retry"),
                retry: { Task { await model.loadApprovals() } }
            )
        case .empty: ManagementStateRow(copy.text("requestsEmpty"), icon: "checklist")
        case let .content(window):
            if window.coverage == .receivedOnly {
                Text(copy.text("requestsReceived")).font(Font.five.hint).foregroundStyle(Color.five.inkSecondary)
            }
            let rows = model.approvalRows(for: kind)
            if rows.isEmpty {
                ManagementStateRow(copy.text("requestsNoMatch"), icon: "magnifyingglass")
            } else {
                ForEach(rows) { row in
                    Button {
                        selection = row.id
                    } label: {
                        ManagementRecordRow(
                            title: row.title, subtitle: row.subtitle, status: copy.status(row.status), opensDetail: true
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("management-request-row")
                }
            }
        }
    }
}
