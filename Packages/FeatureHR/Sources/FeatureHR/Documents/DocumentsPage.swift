import CoreNetwork
import DesignSystem
import QuickLook
import SwiftUI

struct DocumentsPage: View {
    @State private var model: DocumentsModel
    @State private var upload: DocumentUploadModel?
    @State private var showsUpload = false
    @State private var requestedDocument: EmployeeDocument?
    @Environment(\.scenePhase) private var scenePhase
    private let person: PersonModel?

    init(
        context: HRFeatureContext, audience: DocumentsAudience, person: PersonModel? = nil,
        admission: PersonDossierAdmission? = nil
    ) {
        self.person = person
        _model = State(initialValue: DocumentsModel(context: context, audience: audience, admission: admission))
    }

    private var copy: DocumentsCopy {
        DocumentsCopy(language: model.context.language)
    }

    var body: some View {
        styledList
            .searchable(text: $model.search, prompt: copy(model.names.isEmpty ? "search" : "search.people"))
            .task { await model.load() }
            .refreshable { await model.load() }
            .task(id: requestedDocument?.id) {
                guard let document = requestedDocument else { return }
                await model.open(document)
                if !Task.isCancelled {
                    requestedDocument = nil
                }
            }
            .onDisappear {
                requestedDocument = nil
                if model.preview.url == nil { model.retireDossier() }
            }
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .background, model.audience == .mine {
                    requestedDocument = nil
                    model.backgroundOwn()
                }
            }
            .task(id: scenePhase == .active) {
                if scenePhase == .active { await model.activateOwn() }
            }
            .quickLookPreview(Bindable(model.preview).url)
            .sheet(isPresented: $showsUpload, onDismiss: closeUpload) {
                if let upload {
                    DocumentUploadSheet(
                        model: upload, copy: copy, uploaded: model.load, close: { showsUpload = false }
                    )
                    .environment(\.layoutDirection, copy.language.layoutDirection)
                }
            }
    }

    @ViewBuilder
    private var styledList: some View {
        if model.audience == .mine {
            documentList.fiveBoardList()
        } else {
            documentList
        }
    }

    private var documentList: some View {
        List {
            if let person, let record = person.record.value, record.id == model.personID {
                Section {
                    Text(record.name)
                        .font(Font.five.headline)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("person-documents-subject")
                    if person.canUploadDocument {
                        PersonDocumentUpload(model: person, person: record, uploaded: model.load)
                    }
                }
            }
            if model.canUpload, model.documents.value != nil {
                Section {
                    if model.audience == .mine {
                        FiveButton(copy("upload.button"), systemName: "arrow.up.doc", action: openUpload)
                            .accessibilityIdentifier("documents-upload")
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    } else {
                        Button(action: openUpload) {
                            Label(copy("upload.button"), systemImage: "arrow.up.doc")
                                .frame(minHeight: CGFloat.five.minTapTarget)
                        }
                        .accessibilityIdentifier("documents-upload")
                    }
                }
            }
            if model.documents.value?.isEmpty == false {
                filters
            }
            Section {
                RecordRows(load: model.documents, language: copy.language, retry: model.load) { all in
                    if let problem = model.preview.problem {
                        Text(problem.message ?? copy("open.failed"))
                            .font(Font.five.secondary)
                            .foregroundStyle(Color.five.destructive)
                            .accessibilityIdentifier("documents-open-failed")
                    }
                    if model.isBoundedOwnList { EmployeeNote(text: copy("list.boundedOwn")) }
                    if model.isBoundedPersonList {
                        Text(PeopleCopy(language: copy.language).text("record.documentsBound"))
                            .font(Font.five.secondary)
                            .foregroundStyle(Color.five.inkSecondary)
                            .accessibilityIdentifier("person-documents-bounded")
                    }
                    if model.rows.isEmpty {
                        FiveEmptyRow(systemName: "folder", text: copy(all.isEmpty ? "empty" : "noMatch"))
                            .accessibilityIdentifier("documents-empty")
                    }
                    ForEach(model.rows) { row($0) }
                }
            }
        }
    }

    private func openUpload() {
        upload = upload ?? DocumentUploadModel(context: model.context)
        showsUpload = true
    }

    private func closeUpload() {
        // An upload whose answer is still unknown is kept, so it can be checked.
        if upload?.write.unconfirmedDraft == nil {
            upload = nil
        }
    }

    private var filters: some View {
        Section {
            Picker(selection: $model.kindFilter) {
                Text(copy("filter.allTypes")).tag(DocumentKind?.none)
                ForEach(DocumentKind.known, id: \.self) { Text(copy.kind($0)).tag(DocumentKind?.some($0)) }
            } label: {
                Text(copy("filter.type"))
            }
            .accessibilityIdentifier("documents-type-filter")
            Picker(selection: $model.statusFilter) {
                ForEach(DocumentStatusFilter.allCases, id: \.self) { filter in
                    Text(copy(filter == .all ? "filter.all" : "status.\(filter.rawValue)")).tag(filter)
                }
            } label: {
                Text(copy("filter.status"))
            }
            .accessibilityIdentifier("documents-status-filter")
        }
    }

    private func row(_ document: EmployeeDocument) -> some View {
        let expiry = model.expiry(of: document)
        return Button {
            requestedDocument = document
        } label: {
            if model.audience == .mine {
                OwnDocumentRow(
                    document: document, owner: model.names[document.employeeID], expiry: expiry,
                    isOpening: model.preview.openingID == document.id, copy: copy
                )
            } else {
                DocumentRow(
                    document: document, owner: model.names[document.employeeID], expiry: expiry,
                    isOpening: model.preview.openingID == document.id, copy: copy
                )
            }
        }
        .disabled(requestedDocument != nil || model.preview.openingID != nil)
        .accessibilityHint(copy("open"))
        .accessibilityIdentifier("documents-row")
    }
}

struct DocumentRow: View {
    let document: EmployeeDocument
    let owner: String?
    let expiry: DocumentExpiry
    let isOpening: Bool
    let copy: DocumentsCopy

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            if let owner {
                Text(owner)
                    .font(Font.five.secondary.weight(.semibold))
                    .foregroundStyle(Color.five.ink)
            }
            Text(document.title)
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)
            Text(copy.kind(document.kind))
            if let issued = document.issuedDay {
                Text(copy("issued.on").replacingOccurrences(of: "%@", with: copy.day(issued)))
            }
            Text(copy.status(expiry))
                .font(Font.five.secondary.weight(.semibold))
                .foregroundStyle(expiry == .expired ? Color.five.destructive : Color.five.ink)
            if let line = copy.expiryLine(document.expiryDay, expiry: expiry) {
                Text(line)
            }
            if isOpening {
                ProgressView(copy("opening"))
            }
        }
        .font(Font.five.secondary)
        .foregroundStyle(Color.five.inkSecondary)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
