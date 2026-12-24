import CoreNetwork
import DesignSystem
import SwiftUI

struct RoleDetailView: View {
    let model: RolesModel
    let id: UUID
    let language: FiveAppLanguage
    @State private var confirming: RoleAction?
    @State private var form: RoleFormModel?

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
                actions(detail.role)
            }
        }
        .navigationTitle(copy("role.title"))
        .task { await model.open(id) }
        .refreshable { await model.open(id, fresh: false) }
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
            Text(role.title)
                .font(Font.five.headline)
                .accessibilityAddTraits(.isHeader)
            FiveStatusBadge(kind: role.status.badge, label: copy.status(role.status))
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
        let isOpen = write?.unconfirmedDraft != nil
        if role.status != .archived || isOpen {
            Section {
                if let write {
                    LiveWriteNotice(write, language: language) { _ in }
                }
                if write?.isSending == true {
                    ProgressView(copy("action.saving"))
                        .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget)
                } else if !isOpen {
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
