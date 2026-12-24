import CoreNetwork
import DesignSystem
import SwiftUI

struct ProjectDetailView: View {
    @State private var model: ProjectDetailModel
    @State private var form: ProjectFormModel?
    @State private var confirmsArchive = false
    @Environment(\.dismiss) private var dismiss

    init(context: HRFeatureContext, id: UUID, listChanged: @escaping @MainActor () async -> Void) {
        _model = State(initialValue: ProjectDetailModel(context: context, id: id, listChanged: listChanged))
    }

    private var copy: WorkCopy {
        WorkCopy(language: model.context.language, table: "Projects")
    }

    var body: some View {
        List {
            RecordRows(load: model.detail, language: copy.language, retry: model.load) { detail in
                summary(detail)
                team(detail.members)
                if detail.canManage {
                    actions(detail.project)
                }
            }
        }
        .navigationTitle(model.detail.value?.project.name ?? "")
        .task { await model.load() }
        .refreshable { await model.load() }
        .onChange(of: model.isArchived) { _, archived in
            if archived {
                dismiss()
            }
        }
        .sheet(item: $form) { form in
            ProjectFormSheet(model: form, copy: copy) { self.form = nil }
        }
        .confirmationDialog(copy("archive.title"), isPresented: $confirmsArchive, titleVisibility: .visible) {
            Button(copy("archive"), role: .destructive) {
                Task { await model.archive() }
            }
            .accessibilityIdentifier("project-archive-confirm")
        } message: {
            Text(copy("archive.body"))
        }
    }

    private func summary(_ detail: ProjectDetail) -> some View {
        Section {
            Text(detail.project.name)
                .font(Font.five.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("project-name")
            LabeledContent(copy("filter"), value: ProjectStatusText.name(detail.project.status, copy))
            Text(ProjectStatusText.dates(detail.project, copy))
                .foregroundStyle(Color.five.inkSecondary)
        }
    }

    private func team(_ members: [ProjectMember]) -> some View {
        Section(copy("team")) {
            if members.isEmpty {
                Text(copy("team.empty"))
                    .foregroundStyle(Color.five.inkSecondary)
            }
            ForEach(members) { member in
                VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                    Text(model.names[member.employeeID] ?? copy("team.member"))
                        .font(Font.five.headline)
                        .foregroundStyle(Color.five.ink)
                    if let role = member.role {
                        Text(role)
                    }
                    if let start = member.startDay {
                        Text(copy("from", copy.day(start)))
                    }
                    if let end = member.endDay {
                        Text(copy("until", copy.day(end)))
                    }
                }
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("project-member")
            }
        }
    }

    private func actions(_ project: Project) -> some View {
        Section {
            Picker(copy("filter"), selection: status(project)) {
                ForEach(choices(project), id: \.self) { Text(ProjectStatusText.name($0, copy)).tag($0) }
            }
            .disabled(model.write.isSending)
            .accessibilityIdentifier("project-status")
            Button(copy("edit")) { form = model.form() }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("project-edit")
            Button(copy("archive"), role: .destructive) { confirmsArchive = true }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .disabled(model.write.isSending)
                .accessibilityIdentifier("project-archive")
            OnceWriteNotice(write: model.write, language: copy.language)
        }
    }

    private func status(_ project: Project) -> Binding<ProjectStatus> {
        Binding(get: { project.status }, set: { next in Task { await model.setStatus(next) } })
    }

    private func choices(_ project: Project) -> [ProjectStatus] {
        ProjectStatus.known + (ProjectStatus.known.contains(project.status) ? [] : [project.status])
    }
}

struct ProjectFormSheet: View {
    @Bindable var model: ProjectFormModel
    let copy: WorkCopy
    let close: () -> Void

    var body: some View {
        WorkFormSheet(
            title: copy(model.project == nil ? "add" : "edit"), identifier: "project-form", write: model.write,
            copy: copy, save: model.save, close: close
        ) {
            Section {
                WorkTextField(label: copy("name"), text: $model.name, identifier: "project-form-name")
                Picker(copy("filter"), selection: $model.status) {
                    ForEach(choices, id: \.self) { Text(ProjectStatusText.name($0, copy)).tag($0) }
                }
                .accessibilityIdentifier("project-form-status")
            }
            Section {
                date("start", on: $model.hasStart, $model.start, keeps: model.project?.startDay != nil)
                date("due", on: $model.hasDue, $model.due, keeps: model.project?.dueDay != nil)
            } footer: {
                if model.project?.startDay != nil || model.project?.dueDay != nil {
                    Text(copy("dates.locked"))
                }
            }
            if let key = model.errorKey {
                Text(copy(key))
                    .foregroundStyle(Color.five.destructive)
                    .accessibilityIdentifier("project-form-error")
            }
        }
    }

    private var choices: [ProjectStatus] {
        ProjectStatus.known + (ProjectStatus.known.contains(model.status) ? [] : [model.status])
    }

    @ViewBuilder
    private func date(_ key: String, on: Binding<Bool>, _ value: Binding<Date>, keeps: Bool) -> some View {
        Toggle(copy(key), isOn: on)
            .disabled(keeps)
            .accessibilityIdentifier("project-form-has-\(key)")
        if on.wrappedValue {
            WorkDatePicker(
                label: copy(key), date: value, language: copy.language, identifier: "project-form-\(key)"
            )
        }
    }
}
