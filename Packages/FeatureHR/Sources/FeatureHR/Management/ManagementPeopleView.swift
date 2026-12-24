import CoreNetwork
import DesignSystem
import SwiftUI

public struct ManagementPeopleView: View {
    @State private var selection: ManagementPersonSubject?
    private let model: ManagementReadModel
    private let copy: ManagementCopy

    public init(model: ManagementReadModel, language: FiveAppLanguage) {
        self.model = model
        copy = ManagementCopy(language: language)
    }

    public var body: some View {
        List {
            if case .granted = model.grants.people {
                Section {
                    Picker(
                        copy.text("status"),
                        selection: Binding(get: { model.peopleStatus }, set: { model.setPeopleStatus($0) })
                    ) {
                        ForEach(ManagementPeopleStatus.allCases, id: \.self) { status in
                            Text(copy.text("status.\(status.rawValue)")).tag(status)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("management-people-status")
                }
            }
            Section { content }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #else
        .listStyle(.inset)
        #endif
        .searchable(
            text: Binding(get: { model.peopleSearch }, set: { model.setPeopleSearch($0) }),
            prompt: Text(copy.common("search"))
        )
        .accessibilityIdentifier("management-people")
        .task(id: model.accessRevision) { await model.loadPeople() }
        .refreshable { await model.loadPeople() }
        .onChange(of: model.accessRevision) { _, _ in selection = nil }
        .sheet(item: $selection, onDismiss: clearDetail) { subject in
            ManagementPresentation(copy: copy, close: closeDetail) {
                personContent(subject)
            }
            .task(id: subject) { await model.loadPerson(subject) }
        }
    }

    private func clearDetail() {
        model.clearPersonDetail()
    }

    private func closeDetail() {
        selection = nil
    }

    @ViewBuilder
    private var content: some View {
        switch model.people {
        case .idle, .loading: ProgressView(copy.common("loading"))
        case .denied: ManagementStateRow(copy.common("accessDenied"), icon: "lock")
        case .unavailable:
            ManagementStateRow(
                copy.text("peopleUnavailable"), icon: "exclamationmark.circle", retryLabel: copy.common("retry"),
                retry: { Task { await model.loadPeople() } }
            )
        case .empty: ManagementStateRow(copy.text("peopleEmpty"), icon: "person.2")
        case let .content(window):
            if window.coverage == .receivedOnly {
                Text(copy.text("peopleReceived")).font(Font.five.hint).foregroundStyle(Color.five.inkSecondary)
            }
            if model.visiblePeople.isEmpty {
                ManagementStateRow(copy.text("peopleNoMatch"), icon: "magnifyingglass")
            } else {
                ForEach(model.visiblePeople) { person in
                    if model.canOpenPerson(person.id) {
                        Button {
                            selection = person.id
                        } label: {
                            row(person, opens: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("management-person-row")
                    } else {
                        row(person, opens: false)
                            .accessibilityIdentifier("management-person-readonly-row")
                    }
                }
            }
            if model.canRevealMorePeople {
                Button(copy.text("loadMore")) { model.revealMorePeople() }
                    .frame(minHeight: CGFloat.five.minTapTarget)
            }
        }
    }

    private func row(_ person: ManagementPerson, opens: Bool) -> some View {
        ManagementRecordRow(
            title: person.name, subtitle: person.jobTitle ?? person.department,
            status: copy.status(person.status), opensDetail: opens
        )
    }

    @ViewBuilder
    private func personContent(_ subject: ManagementPersonSubject) -> some View {
        if model.selectedPerson != subject {
            ProgressView(copy.common("loading"))
        } else {
            switch model.personDetail {
            case .idle, .loading: ProgressView(copy.common("loading"))
            case .denied: ManagementStateRow(copy.common("accessDenied"), icon: "lock")
            case .unavailable, .empty:
                ManagementStateRow(
                    copy.text("detailUnavailable"), icon: "exclamationmark.circle", retryLabel: copy.common("retry"),
                    retry: { Task { await model.loadPerson(subject) } }
                )
            case let .content(detail):
                Section {
                    Text(detail.person.name).font(Font.five.sectionTitle).accessibilityAddTraits(.isHeader)
                    ManagementDetailField(title: copy.text("status"), value: copy.status(detail.person.status))
                    Text(copy.text("readOnly")).font(Font.five.hint)
                }
                Section {
                    optionalField("jobTitle", detail.person.jobTitle)
                    optionalField("department", detail.person.department)
                    optionalField("branch", detail.person.branch)
                    optionalField("manager", detail.managerName)
                    if let start = detail.person.startDate {
                        ManagementDetailField(title: copy.text("startDate"), value: copy.day(start))
                    }
                    if let end = detail.endDate {
                        ManagementDetailField(title: copy.text("endDate"), value: copy.day(end))
                    }
                }
                .accessibilityIdentifier("management-person-detail")
            }
        }
    }

    @ViewBuilder
    private func optionalField(_ key: String, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            ManagementDetailField(title: copy.text(key), value: value)
        }
    }
}
