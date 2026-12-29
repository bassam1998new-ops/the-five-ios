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
                BoardMenuFilter(
                    title: copy("filter"), selection: $model.filter,
                    options: [nil] + ProjectStatus.known.map(Optional.some),
                    name: { $0.map { ProjectStatusText.name($0, copy) } ?? copy("status.all") }, showsTitle: true
                )
                .accessibilityIdentifier("projects-filter")
                if model.list.value?.canManage == true {
                    FiveButton(copy("add"), isDisabled: model.write.isLocked, systemName: "plus") {
                        model.write.clear()
                        form = ProjectFormModel(
                            context: model.context,
                            project: nil,
                            write: model.write,
                            reload: model.load
                        )
                    }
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
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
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
            FiveRecordRow(
                project.name, subtitle: ProjectStatusText.dates(project, copy),
                leading: .symbol("square.stack.3d.up"), showsChevron: true
            ) {
                BoardRecordBadge(
                    title: ProjectStatusText.name(project.status, copy),
                    tone: BoardRecordPresentation.projectTone(project.status)
                )
            }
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
