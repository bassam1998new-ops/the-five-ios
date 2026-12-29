import CoreContracts
import CoreNetwork
import DesignSystem
import SwiftUI

struct RoleDetailView: View {
    let model: RolesModel
    let id: UUID
    let language: FiveAppLanguage
    @State private var confirming: RoleAction?
    @State private var form: RoleFormModel?
    @State private var canReviewCandidates = false

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    private var detail: HiringRoleDetail? {
        model.detail.value.flatMap { $0.role.id == id ? $0 : nil }
    }

    var body: some View {
        List {
            if let done = model.lastDone, done.id == id {
                Section {
                    Label(copy("role.done.\(name(done.action))"), systemImage: "checkmark.circle")
                        .accessibilityIdentifier("role-done")
                }
            }
            if detail == nil || model.detail.problem != nil {
                LiveStateView(model.detail, language: language, retry: { await model.open(id) }, content: { _ in
                    EmptyView()
                })
            }
            if let detail {
                facts(detail)
                if canReviewCandidates, model.detail.problem == nil, detail.role.status != .archived {
                    Section {
                        NavigationLink {
                            RoleCandidateReviewPage(context: model.context, roleID: id)
                        } label: {
                            Label(copy("compare.roleCandidates"), systemImage: "person.2")
                                .frame(minHeight: CGFloat.five.minTapTarget)
                        }
                        .accessibilityIdentifier("role-review-candidates")
                    }
                }
                actions(detail.role)
            }
        }
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .navigationTitle(copy("role.title"))
        .task {
            await model.open(id)
            await checkCandidateRead()
        }
        .refreshable {
            await model.open(id, fresh: false)
            await checkCandidateRead()
        }
        .confirmationDialog(
            confirmTitle, isPresented: Binding(get: { confirming != nil }, set: {
                if !$0 {
                    confirming = nil
                }
            }),
            titleVisibility: .visible
        ) {
            if let action = confirming {
                Button(copy("role.action.\(name(action))"), role: action == .archive ? .destructive : nil) {
                    Task { await model.perform(action, on: id) }
                }
            }
            Button(copy("action.cancel"), role: .cancel) {}
        }
        .sheet(isPresented: Binding(get: { form != nil }, set: {
            if !$0 {
                form = nil
            }
        })) {
            if let form {
                RoleFormView(form: form, language: language) { self.form = nil }
            }
        }
    }

    /// A role count or its visibility is not permission to read candidates. Offer the route only
    /// after the current candidate-section grant and exact role-filtered read both succeed.
    private func checkCandidateRead() async {
        canReviewCandidates = false
        guard model.context.can(.management(.roles)), model.context.can(.management(.candidates)),
              let detail, detail.role.status != .archived,
              model.detail.problem == nil else { return }
        switch await model.api.hiringCandidates(model.scope, roleID: id, limit: 1) {
        case .success:
            if model.context.isCurrent(), !Task.isCancelled { canReviewCandidates = true }
        case let .failure(problem):
            if model.context.isCurrent(), problem.concernsSession { model.context.report(problem) }
        }
    }

    private var confirmTitle: String {
        guard let confirming else { return "" }
        return copy.format("role.confirm.\(name(confirming))", detail?.role.title ?? "")
    }

    private func name(_ action: RoleAction) -> String {
        switch action {
        case .markFilled: "filled"
        case .reopen: "reopen"
        case .archive: "archive"
        }
    }

    private func facts(_ detail: HiringRoleDetail) -> some View {
        let role = detail.role
        return Section {
            FiveRecordRow(role.title, leading: .symbol("briefcase")) {
                FiveStatusBadge(kind: role.status.badge, label: copy.status(role.status))
            }
            .accessibilityAddTraits(.isHeader)
            HiringFact(copy("role.applications"), copy.plural("applications", detail.applicationCount))
            HiringFact(copy("form.department"), role.department)
            HiringFact(copy("form.city"), role.city)
            HiringFact(copy("form.seniority"), role.seniority)
            HiringFact(copy("form.experience"), role.experience)
            HiringFact(copy("form.priority"), copy.priority(role.priority))
            HiringFact(copy("form.vacancies"), copy.number(role.vacancies))
            HiringFact(copy("role.salary"), copy.salary(role.salaryMin, role.salaryMax))
            HiringFact(copy("form.skills"), role.skills.joined(separator: " · "))
            HiringFact(copy("form.deadline"), role.deadline.map(copy.day))
            HiringFact(copy("role.opened"), copy.date(role.openedAt))
        }
    }

    @ViewBuilder
    private func actions(_ role: HiringRole) -> some View {
        let write = model.actions[id]
        if role.status != .archived || write != nil {
            Section {
                if let write {
                    RepeatableWriteNotice(write: write, language: language)
                }
                if write?.isSending == true {
                    ProgressView(copy("action.saving"))
                        .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget)
                } else if write?.isLocked != true, role.status != .archived {
                    FiveButton(copy("role.action.edit"), role: .secondary) {
                        form = model.form(editing: role)
                    }
                    .accessibilityIdentifier("role-edit")
                    FiveButton(copy("role.action.\(role.status == .open ? "filled" : "reopen")"), role: .secondary) {
                        confirming = role.status == .open ? .markFilled : .reopen
                    }
                    .accessibilityIdentifier("role-status")
                    FiveButton(copy("role.action.archive"), role: .destructive) {
                        confirming = .archive
                    }
                    .accessibilityIdentifier("role-archive")
                }
            }
        }
    }
}
