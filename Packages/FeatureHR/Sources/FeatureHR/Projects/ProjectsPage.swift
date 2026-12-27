import CoreNetwork
import DesignSystem
import SwiftUI

struct ProjectsPage: View {
    @State private var model: ProjectsModel
    @State private var form: ProjectFormModel?
    @State private var selected: ProjectRoute?

    init(context: HRFeatureContext) {
        _model = State(initialValue: ProjectsModel(context: context))
    }

    private var copy: WorkCopy {
        WorkCopy(language: model.context.language, table: "Projects")
    }

    var body: some View {
        List {
            Section {
                Picker(copy("filter"), selection: $model.filter) {
                    Text(copy("status.all")).tag(ProjectStatus?.none)
                    ForEach(ProjectStatus.known, id: \.self) {
                        Text(ProjectStatusText.name($0, copy)).tag(ProjectStatus?.some($0))
                    }
                }
                .accessibilityIdentifier("projects-filter")
                if model.list.value?.canManage == true {
                    Button {
                        model.write.clear()
                        form = ProjectFormModel(
                            context: model.context,
                            project: nil,
                            write: model.write,
                            reload: model.load
                        )
                    } label: {
                        Label(copy("add"), systemImage: "plus")
                            .frame(minHeight: CGFloat.five.minTapTarget)
                    }
                    .disabled(model.write.isLocked)
                    .accessibilityIdentifier("projects-add")
                }
                OnceWriteNotice(write: model.write, language: copy.language)
            }
            Section {
                RecordRows(load: model.list, language: copy.language, retry: model.load) { list in
                    if model.rows.isEmpty {
                        FiveEmptyRow(
                            systemName: "square.stack.3d.up",
                            text: copy(list.projects.isEmpty ? "empty" : "noMatch")
                        )
                        .accessibilityIdentifier("projects-empty")
                    }
                    ForEach(model.rows) { row($0) }
                }
            }
        }
        .searchable(text: $model.search, prompt: copy("search"))
        .task(id: model.filter) { await model.load() }
        .refreshable { await model.load() }
        .navigationDestination(item: $selected) { route in
            ProjectDetailView(context: model.context, id: route.id, write: model.write, listChanged: model.load)
        }
        .sheet(item: $form) { form in
            ProjectFormSheet(model: form, copy: copy) { self.form = nil }
        }
    }

    private func row(_ project: Project) -> some View {
        Button {
            selected = ProjectRoute(id: project.id)
        } label: {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(project.name)
                    .font(Font.five.headline)
                    .foregroundStyle(Color.five.ink)
                Text(ProjectStatusText.name(project.status, copy))
                Text(ProjectStatusText.dates(project, copy))
            }
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.inkSecondary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
        .accessibilityIdentifier("projects-row")
    }
}

struct ProjectRoute: Hashable, Identifiable {
    let id: UUID
}

enum ProjectStatusText {
    static func name(_ status: ProjectStatus, _ copy: WorkCopy) -> String {
        if case .other = status {
            return copy("status.other")
        }
        return copy("status.\(status.wireValue)")
    }

    static func dates(_ project: Project, _ copy: WorkCopy) -> String {
        let lines = [
            project.startDay.map { copy("starts.on", copy.day($0)) },
            project.dueDay.map { copy("due.on", copy.day($0)) },
        ].compactMap(\.self)
        return lines.isEmpty ? copy("noDates") : lines.joined(separator: " · ")
    }
}
