import CoreNetwork
import DesignSystem
import SwiftUI

/// The people on a project; adding and removing show only when the server offers them.
struct ProjectTeamSection: View {
    let model: ProjectDetailModel
    let detail: ProjectDetail
    let copy: WorkCopy
    @State private var adding: ProjectMemberFormModel?
    @State private var removing: ProjectMember?

    var body: some View {
        Section(copy("team")) {
            if detail.members.isEmpty {
                Text(copy("team.empty"))
                    .foregroundStyle(Color.five.inkSecondary)
            }
            ForEach(detail.members) { member in
                row(member)
            }
            if detail.canChangeMembers {
                Button(copy("member.add")) { adding = model.memberForm() }
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .disabled(model.write.isLocked || model.removal.isSending || model.removal.unconfirmedDraft != nil)
                    .accessibilityIdentifier("project-member-add")
                    .sheet(item: $adding) { form in
                        ProjectMemberFormSheet(model: form, copy: copy)
                    }
            }
            LiveWriteNotice(model.removal, language: copy.language) { _ in
                Task { await model.load() }
            }
        }
    }

    private func isAsking(about member: ProjectMember) -> Binding<Bool> {
        Binding(get: { removing?.id == member.id }, set: { if !$0 { removing = nil } })
    }

    private func name(_ member: ProjectMember) -> String {
        model.names[member.employeeID] ?? copy("team.member")
    }

    private func row(_ member: ProjectMember) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            about(member)
            if detail.canChangeMembers {
                Button(copy("member.remove"), role: .destructive) { removing = member }
                    .buttonStyle(.borderless)
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .disabled(model.write.isLocked || model.hasPendingMember || model.removal.isSending
                        || model.removal.unconfirmedDraft != nil)
                    .accessibilityLabel(copy("member.remove.label", name(member)))
                    .accessibilityIdentifier("project-member-remove")
                    .confirmationDialog(
                        copy("member.remove.title"), isPresented: isAsking(about: member), titleVisibility: .visible
                    ) {
                        Button(copy("member.remove"), role: .destructive) {
                            Task { await model.remove(member) }
                        }
                    } message: {
                        Text(copy("member.remove.body", name(member)))
                    }
            }
        }
        .font(Font.five.secondary)
        .foregroundStyle(Color.five.inkSecondary)
    }

    private func about(_ member: ProjectMember) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(name(member))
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
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("project-member")
    }
}
