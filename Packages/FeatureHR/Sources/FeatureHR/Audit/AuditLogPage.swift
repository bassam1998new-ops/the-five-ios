import CoreNetwork
import DesignSystem
import Foundation
import SwiftUI

/// The workspace change history. Nothing here can be edited.
struct AuditLogPage: View {
    @State private var model: AuditModel
    @State private var opened: String?
    @State private var search = ""

    init(context: HRFeatureContext) {
        _model = State(initialValue: AuditModel(context: context))
    }

    private var language: FiveAppLanguage {
        model.context.language
    }

    private var copy: AuditCopy {
        AuditCopy(language: language)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: CGFloat.five.space16) {
                filters
                LiveStateView(
                    model.log, language: language, retry: { await model.load() }, content: { list($0) }
                )
            }
            .padding(CGFloat.five.screenMargin)
        }
        .background(Color.five.canvas)
        // Coming back from an entry must not throw away the older pages already shown.
        .task {
            if model.log.value == nil {
                await model.load()
            }
        }
        .refreshable { await model.load() }
        .searchable(text: $search, prompt: copy.text("search.prompt"))
        .navigationDestination(item: $opened) { id in
            if let entry = model.entry(id) {
                AuditEntryView(entry: entry, copy: copy) { action in
                    opened = nil
                    Task { await model.apply(AuditFilter(entity: model.filter.entity, action: action)) }
                }
            } else {
                ContentUnavailableView(copy.text("detail.unavailable"), systemImage: "doc.text.magnifyingglass")
                    .accessibilityIdentifier("audit-detail-unavailable")
            }
        }
        .accessibilityIdentifier("audit-page")
    }

    private var entityChoice: Binding<String?> {
        Binding(
            get: { model.filter.entity },
            set: { entity in
                Task { await model.apply(AuditFilter(entity: entity, action: model.filter.action)) }
            }
        )
    }

    private var filters: some View {
        FiveSurface {
            VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                EmployeeNote(text: copy.text("appendOnly"))
                BoardMenuFilter(
                    title: copy.text("filter.entity"), selection: entityChoice,
                    options: [nil] + AuditCopy.entities.map(Optional.some),
                    name: { $0.map(copy.entity) ?? copy.text("filter.all") }, showsTitle: true
                )
                .accessibilityIdentifier("audit-entity-filter")
                if model.filter.action != nil {
                    EmployeeNote(text: copy.text("filter.action.on"))
                    button("filter.action.clear", identifier: "audit-action-clear") {
                        await model.apply(AuditFilter(entity: model.filter.entity))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func list(_ page: AuditPage) -> some View {
        let shown = model.rows(page, search: search)
        let isSearching = !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if isSearching {
            EmployeeCard(title: nil) {
                EmployeeNote(text: copy.text(page.hasMore ? "search.partial" : "search.loaded"))
                FinanceFact(
                    label: copy.text("search.matches"),
                    value: FiveLocale.formatInteger(shown.count, locale: language.locale)
                )
            }
            .accessibilityIdentifier("audit-search-scope")
        }
        if page.entries.isEmpty {
            EmployeeCard(title: nil) {
                EmployeeNote(text: copy.text("empty"))
                    .accessibilityIdentifier("audit-empty")
            }
        } else if shown.isEmpty {
            EmployeeCard(title: nil) {
                EmployeeNote(text: copy.text("search.noMatch"))
                    .accessibilityIdentifier("audit-no-matches")
            }
        } else {
            ForEach(shown) { entry in
                FiveSurface {
                    AuditRow(entry: entry, copy: copy) {
                        if model.entry(entry.id) != nil { opened = entry.id }
                    }
                    .disabled(model.entry(entry.id) == nil)
                }
            }
        }
        if let problem = model.moreProblem {
            EmployeeNote(text: problem.message ?? copy.text("more.failed"))
        }
        if model.isLoadingMore {
            ProgressView(copy.text("more.loading"))
        } else if page.hasMore, model.log.problem == nil {
            button("more", identifier: "audit-load-more") { await model.loadMore() }
        }
    }

    private func button(_ key: String, identifier: String, action: @escaping () async -> Void) -> some View {
        Button(copy.text(key)) {
            Task { await action() }
        }
        .font(Font.five.button)
        .foregroundStyle(Color.five.ink)
        .frame(minHeight: CGFloat.five.minTapTarget)
        .accessibilityIdentifier(identifier)
    }
}
