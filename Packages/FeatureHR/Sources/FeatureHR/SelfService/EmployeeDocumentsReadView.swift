import CoreNetwork
import DesignSystem
import SwiftUI

public struct EmployeeDocumentsReadView: View {
    @State private var query = ""
    private let model: EmployeeSelfServiceModel
    private let copy: EmployeeSelfServiceCopy

    public init(model: EmployeeSelfServiceModel, language: FiveAppLanguage) {
        self.model = model
        copy = EmployeeSelfServiceCopy(language: language)
    }

    public var body: some View {
        List {
            if case let .content(window) = model.documents {
                Section {
                    TextField(
                        "",
                        text: $query,
                        prompt: Text(copy.text("employee.documents.search")).foregroundStyle(Color.five.inkSecondary)
                    )
                    .frame(minHeight: 44)
                    .environment(\.layoutDirection, .leftToRight)
                    .multilineTextAlignment(copy.language == .arabic ? .trailing : .leading)
                    .accessibilityLabel(copy.text("employee.documents.search"))
                }
                Section {
                    let rows = filtered(window.items)
                    ForEach(rows) { item in
                        NavigationLink {
                            EmployeeDocumentReadDetailView(model: model, id: item.id, copy: copy)
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: "doc.text")
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(item.title).font(.headline)
                                    Text(item.category).foregroundStyle(.secondary)
                                    if let expires = item.expiresAt {
                                        Text(copy.text("employee.documents.expires") + ": " + copy
                                            .documentDate(expires))
                                            .font(.footnote).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .frame(minHeight: 44, alignment: .leading)
                        }
                        .accessibilityIdentifier("employee-document-row")
                    }
                    if rows.isEmpty {
                        Label(copy.text("employee.documents.noMatches"), systemImage: "magnifyingglass")
                    }
                    EmployeeReadCoverageRow(coverage: window.coverage, copy: copy)
                }
            } else {
                EmployeeReadStatusRow(state: model.documents, copy: copy, retry: reload)
            }
        }
        .navigationTitle(copy.text("employee.documents.title"))
        .employeeReadPresentation(language: copy.language)
        .task(id: model.accessRevision) { await reload() }
        .refreshable { await reload() }
        .onChange(of: model.accessRevision) { _, _ in query = "" }
    }

    private func filtered(_ rows: [OwnDocumentValue]) -> [OwnDocumentValue] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return rows }
        return rows.filter {
            $0.title.localizedCaseInsensitiveContains(needle) || $0.category.localizedCaseInsensitiveContains(needle)
        }
    }

    private func reload() async {
        await model.loadDocuments()
    }
}

private struct EmployeeDocumentReadDetailView: View {
    let model: EmployeeSelfServiceModel
    let id: UUID
    let copy: EmployeeSelfServiceCopy

    var body: some View {
        List {
            if let item = model.document(id: id) {
                Section {
                    Label(item.title, systemImage: "doc.text")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    EmployeeReadField(label: copy.text("employee.documents.category"), value: item.category)
                    EmployeeReadField(
                        label: copy.text("employee.documents.issued"),
                        value: copy.documentDate(item.issuedAt)
                    )
                    EmployeeReadField(
                        label: copy.text("employee.documents.expires"),
                        value: copy.documentDate(item.expiresAt)
                    )
                    EmployeeReadField(
                        label: copy.text("employee.documents.created"),
                        value: copy.documentDate(item.createdAt)
                    )
                }
                Label(copy.text("employee.read.fileUnavailable"), systemImage: "doc")
                    .foregroundStyle(.secondary)
            } else {
                Label(copy.text("employee.read.recordsUnavailable"), systemImage: "exclamationmark.circle")
            }
        }
        .navigationTitle(copy.text("employee.documents.detail"))
        .employeeReadPresentation(language: copy.language)
    }
}
