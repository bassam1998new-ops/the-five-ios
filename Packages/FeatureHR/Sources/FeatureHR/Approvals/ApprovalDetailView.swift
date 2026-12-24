import CoreNetwork
import DesignSystem
import SwiftUI

struct ApprovalDetailView: View {
    let model: ApprovalsModel
    let id: ApprovalItem.ID
    let language: FiveAppLanguage
    @State private var confirmingApproval = false
    @State private var rejecting = false

    private var copy: ApprovalsCopy {
        ApprovalsCopy(language: language)
    }

    var body: some View {
        List {
            ApprovalNotices(model: model, language: language)
            if let item = model.item(id) {
                facts(item)
                decision(item)
            } else {
                Text(copy("detail.gone"))
                    .font(Font.five.body)
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityIdentifier("approval-gone")
            }
        }
        .accessibilityIdentifier("approval-detail")
        .navigationTitle(copy("detail.title"))
        .sheet(isPresented: $rejecting) {
            ApprovalRejectSheet(kind: id.kind, language: language) { reason in
                Task { await model.decide(id, .reject, note: reason) }
            }
        }
        .confirmationDialog(
            copy("confirm.\(id.kind.rawValue)"), isPresented: $confirmingApproval, titleVisibility: .visible
        ) {
            Button(copy("confirm.approve")) {
                Task { await model.decide(id, .approve) }
            }
            Button(copy("action.cancel"), role: .cancel) {}
        }
    }

    private func facts(_ item: ApprovalItem) -> some View {
        Section {
            fact("detail.person", copy.name(item))
            fact("detail.type", copy.kind(item))
            fact("detail.number", FiveLocalization.isolateLTR(item.number))
            switch item {
            case let .leave(request):
                fact("detail.status", copy.status(request.status))
                fact("detail.start", copy.day(request.startDate))
                fact("detail.end", copy.day(request.endDate))
                fact("detail.days", copy.days(request.workdays))
                optionalFact("detail.reason", request.reason)
                optionalFact("detail.note", request.decisionNote)
            case let .correction(request):
                Text(copy.format("correction.title", request.employeeName))
                    .font(Font.five.headline)
                    .accessibilityAddTraits(.isHeader)
                Text(copy.format(
                    "correction.body", request.employeeName, copy.punch(request.punch),
                    copy.time(request.time)
                ))
                .font(Font.five.body)
                .fixedSize(horizontal: false, vertical: true)
                fact("detail.record", copy.punch(request.punch))
                fact("detail.date", copy.day(request.date))
                fact("detail.time", copy.time(request.time))
                optionalFact("detail.reason", request.reason)
                optionalFact("detail.question", request.question)
            }
            fact("detail.received", copy.received(item.createdAt))
        } footer: {
            Text(copy("detail.deviceTime"))
        }
    }

    @ViewBuilder
    private func optionalFact(_ key: String, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            fact(key, value)
        }
    }

    private func fact(_ key: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(copy(key))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
            Text(value)
                .font(Font.five.body)
                .foregroundStyle(Color.five.ink)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func decision(_ item: ApprovalItem) -> some View {
        let write = model.writes[id]
        let isOpen = write?.unconfirmedDraft != nil
        if item.canDecide || isOpen {
            Section {
                if let write {
                    LiveWriteNotice(write, language: language) { _ in }
                }
                if !isOpen {
                    buttons(item, isSending: write?.isSending == true)
                }
            }
        }
    }

    @ViewBuilder
    private func buttons(_ item: ApprovalItem, isSending: Bool) -> some View {
        if item.needsWitness {
            Label(copy("witness"), systemImage: "person.badge.key")
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("approval-witness")
        }
        if isSending {
            ProgressView(copy("busy.\(model.sent[id]?.rawValue ?? "approve")"))
                .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget)
        } else {
            FiveButton(
                copy(id.kind == .leave ? "action.approve" : "action.accept"), isDisabled: item.needsWitness
            ) {
                confirmingApproval = true
            }
            .accessibilityIdentifier("approval-approve")
            FiveButton(copy("action.reject"), role: .destructive) {
                rejecting = true
            }
            .accessibilityIdentifier("approval-reject")
        }
    }
}
