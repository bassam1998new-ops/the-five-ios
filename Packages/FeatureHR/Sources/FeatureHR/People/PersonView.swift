import CoreContracts
import CoreNetwork
import DesignSystem
import SwiftUI

struct PersonView: View {
    let model: PersonModel
    /// Keeps one model per record, so a pushed page does not lose what it has read.
    let related: @MainActor (UUID) -> PersonModel
    /// False where opening another page would happen behind a sheet.
    var linksToPages = true
    @State private var isEditing = false
    @State private var confirming: PersonStatus?
    @State private var manager: UUID?
    @State private var selectedArea = PersonRecordArea.overview
    @Environment(\.dynamicTypeSize) private var textSize

    private var copy: PeopleCopy {
        PeopleCopy(language: model.context.language)
    }

    private var activeArea: PersonRecordArea {
        model.recordAreas.contains(selectedArea) ? selectedArea : .overview
    }

    private var recordTitle: String {
        activeArea == .overview ? copy.text("person.title") : model.record.value?.name ?? copy.text("person.title")
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.recordAreas.count > 1 {
                areaPicker
                    .padding(.horizontal, CGFloat.five.screenMargin)
                    .padding(.vertical, CGFloat.five.space8)
            }
            areaContent
        }
        .background(Color.five.canvas)
        .navigationTitle(recordTitle)
        .task { await model.load() }
        .onDisappear { model.access.forget() }
        .onChange(of: model.recordAreas) { _, available in
            if !available.contains(selectedArea) { selectedArea = .overview }
        }
        .sheet(isPresented: $isEditing) {
            if let form = model.form {
                PersonFormSheet(model: form)
            }
        }
        .navigationDestination(item: $manager) { id in
            PersonView(model: related(id), related: related, linksToPages: linksToPages)
        }
    }

    @ViewBuilder private var areaPicker: some View {
        let selection = Binding(get: { activeArea }, set: { area in
            if model.recordAreas.contains(area) { selectedArea = area }
        })
        let picker = Picker(copy.text("record.section"), selection: selection) {
            ForEach(model.recordAreas, id: \.self) { area in
                Text(areaName(area)).tag(area)
                    .accessibilityIdentifier("person-area-\(area.rawValue)")
            }
        }
        .frame(minHeight: CGFloat.five.minTapTarget)
        .accessibilityIdentifier("person-record-sections")
        if textSize.isAccessibilitySize {
            picker.pickerStyle(.menu)
        } else {
            picker.pickerStyle(.segmented)
        }
    }

    private func areaName(_ area: PersonRecordArea) -> String {
        switch area {
        case .overview: copy.text("record.overview")
        case .leaves: copy.text("page.leaves")
        case .documents: copy.text("page.documents")
        }
    }

    @ViewBuilder private var areaContent: some View {
        if let admission = model.recordAdmission, let person = model.record.value, activeArea == .leaves {
            PersonLeaveDetailsPage(context: model.context, person: person, admission: admission)
                .id(admission.id)
        } else if let admission = model.recordAdmission, let person = model.record.value, activeArea == .documents {
            DocumentsPage(context: model.context, audience: .person(person.id), person: model, admission: admission)
                .id(admission.id)
        } else {
            overview
        }
    }

    private var overview: some View {
        ScrollView {
            VStack(spacing: CGFloat.five.space16) {
                LiveStateView(
                    model.record, language: model.context.language, retry: { await model.load() },
                    content: { content($0) }
                )
            }
            .padding(CGFloat.five.screenMargin)
        }
        .refreshable { await model.load() }
    }

    @ViewBuilder
    private func content(_ person: PersonRecord) -> some View {
        FiveSurface {
            FiveRecordRow(
                person.name, subtitle: person.title,
                leading: .initials(ManagementRecordPresentation.initials(person.name))
            ) {
                FiveStatusBadge(kind: PeopleCopy.badge(person.status), label: copy.status(person.status))
            }
        }
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("person-header")
        work(person)
        contact(person)
        actions(person)
        PersonAccessCard(model: model.access, person: person)
        if model.canUploadDocument {
            PersonDocumentUpload(model: model, person: person)
        }
        pages
    }

    private func work(_ person: PersonRecord) -> some View {
        FiveSurface {
            VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                FiveSectionHeading(copy.text("person.work"))
                fact("person.jobTitle", person.title)
                fact("person.department", person.department)
                fact("person.branch", person.branch)
                fact("person.code", person.code)
                fact("person.startDate", person.startDate.map(copy.day))
                fact("person.endDate", person.endDate.map(copy.day))
                if let name = person.managerName {
                    if let id = person.managerID {
                        Button { manager = id } label: { fact("person.manager", name) }
                            .frame(minHeight: CGFloat.five.minTapTarget)
                            .accessibilityIdentifier("person-manager")
                    } else {
                        fact("person.manager", name)
                    }
                }
            }
        }
    }

    private func contact(_ person: PersonRecord) -> some View {
        FiveSurface {
            VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                FiveSectionHeading(copy.text("person.contact"))
                if person.email == nil, person.phone == nil {
                    EmployeeNote(text: copy.text("person.noContact"))
                }
                fact("person.phone", person.phone)
                if let url = person.phone.flatMap(PersonContactLink.call) {
                    contactLink("person.call", symbol: "phone", url: url)
                        .accessibilityIdentifier("person-call")
                }
                fact("person.email", person.email)
                if let url = person.email.flatMap(PersonContactLink.email) {
                    contactLink("person.sendEmail", symbol: "envelope", url: url)
                        .accessibilityIdentifier("person-email")
                }
            }
        }
    }

    private func contactLink(_ key: String, symbol: String, url: URL) -> some View {
        Link(destination: url) {
            Label(copy.text(key), systemImage: symbol)
                .font(Font.five.button)
                .foregroundStyle(Color.five.ink)
                .frame(minHeight: CGFloat.five.minTapTarget)
        }
    }

    @ViewBuilder
    private func fact(_ key: String, _ value: String?) -> some View {
        if let value {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(copy.text(key))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                Text(value)
                    .font(Font.five.rowTitle)
                    .foregroundStyle(Color.five.ink)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private func actions(_ person: PersonRecord) -> some View {
        if let savedKey = model.savedKey {
            EmployeeNote(text: copy.text(savedKey))
                .accessibilityIdentifier("person-saved")
        }
        LiveWriteNotice(model.write, language: model.context.language) { _ in
            Task { await model.confirmed() }
        }
        if model.canEdit, !model.isLocked {
            FiveButton(copy.text("person.edit")) {
                model.beginEdit()
                isEditing = true
            }
            .accessibilityIdentifier("person-edit")
            ForEach(model.statusChoices, id: \.self) { status in
                statusButton(status, name: person.name)
            }
        }
    }

    private func statusButton(_ status: PersonStatus, name: String) -> some View {
        let key = PeopleCopy.key(status)
        let presented = Binding(get: { confirming == status }, set: { shown in
            if !shown {
                confirming = nil
            }
        })
        return FiveButton(copy.text("action.\(key)"), role: status == .offboarded ? .destructive : .secondary) {
            confirming = status
        }
        .accessibilityIdentifier("person-status-\(key.replacingOccurrences(of: "_", with: "-"))")
        .confirmationDialog(
            copy.text("confirm.\(key).title", name), isPresented: presented, titleVisibility: .visible
        ) {
            Button(copy.text("action.\(key)"), role: status == .offboarded ? .destructive : nil) {
                Task { await model.setStatus(status) }
            }
            Button(copy.text("confirm.back"), role: .cancel) {}
        } message: {
            Text(copy.text("confirm.\(key).body"))
        }
    }

    @ViewBuilder
    private var pages: some View {
        if linksToPages, !model.relatedPages.isEmpty {
            FiveSurface {
                VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                    FiveSectionHeading(copy.text("person.pages"))
                    ForEach(model.relatedPages, id: \.self) { page in
                        Button(pageName(page)) { model.context.open(page) }
                            .font(Font.five.button)
                            .foregroundStyle(Color.five.ink)
                            .frame(minHeight: CGFloat.five.minTapTarget)
                    }
                }
            }
        }
    }

    private func pageName(_ page: HRSpaceDestination) -> String {
        page == .management(.attendance) ? copy.text("page.attendance") : copy.text("page.assets")
    }
}
