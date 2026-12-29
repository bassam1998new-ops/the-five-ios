import CoreNetwork
import DesignSystem
import QuickLook
import SwiftUI

struct ApprovalDetailView: View {
    let model: ApprovalsModel
    let id: ApprovalItem.ID
    let language: FiveAppLanguage
    @State private var confirmingApproval = false
    @State private var rejecting = false
    @State private var asking = false
    @State private var withdrawing = false
    @State private var proof: ProofReviewModel
    @Environment(\.dynamicTypeSize) private var textSize

    init(model: ApprovalsModel, id: ApprovalItem.ID, language: FiveAppLanguage) {
        self.model = model
        self.id = id
        self.language = language
        _proof = State(initialValue: model.proofReview(id.id))
    }

    private var copy: ApprovalsCopy {
        ApprovalsCopy(language: language)
    }

    private var requested: EvidenceRequest? {
        model.item(id).flatMap { model.proofToOpen($0) }
    }

    var body: some View {
        List {
            ApprovalNotices(model: model, language: language)
            if let item = model.item(id) {
                subject(item)
                facts(item)
                ApprovalExchange(item: item, language: language)
                if let requested {
                    ProofReviewSection(
                        model: proof, wasSent: requested.received.contains { $0 != .location }, language: language
                    )
                }
                decision(item)
                withdrawalRow(item)
            } else if model.notice != .withdrawn(id) {
                Text(copy(model.notice == .asked(id) ? "detail.asked" : "detail.gone"))
                    .font(Font.five.body)
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityIdentifier(
                        model.notice == .asked(id) ? "approval-waits-for-answer" : "approval-gone"
                    )
            }
            if model.recoverable.contains(id) {
                Section {
                    Button(copy("list.checkOriginal")) { Task { await model.recover(id) } }
                        .frame(minHeight: CGFloat.five.minTapTarget)
                }
            }
        }
        .fiveBoardList()
        .accessibilityIdentifier("approval-detail")
        .navigationTitle(copy("detail.title"))
        .sheet(item: Binding(get: { proof.shown }, set: {
            if $0 == nil {
                proof.close()
            }
        })) { shown in
            ProofViewerSheet(content: shown.content, language: language) { proof.close() }
        }
        .task(id: requested) {
            if requested != nil {
                await proof.load()
            }
        }
        .onDisappear { proof.close() }
        .quickLookPreview(Bindable(model.requestProof).url)
        .sheet(isPresented: $rejecting) {
            ApprovalRejectSheet(kind: id.kind, language: language) { reason in
                Task { await model.decide(id, .reject, note: reason) }
            }
        }
        .sheet(isPresented: $withdrawing) {
            if case let .leave(request) = model.item(id) {
                UndoApprovalSheet(
                    write: model.withdrawal, language: language,
                    send: { await model.withdraw(request.id, note: $0) },
                    checked: { await model.readAfterWithdrawal(request.id) },
                    summary: {
                        Text(withdrawalSummary(request))
                            .font(Font.five.body)
                    }
                )
            }
        }
        .sheet(isPresented: $asking) {
            ApprovalAskSheet(kind: id.kind, language: language) { note, proof in
                Task { await model.ask(id, note: note, proof: proof) }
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

    private func subject(_ item: ApprovalItem) -> some View {
        Section {
            FiveRecordRow(
                copy.name(item), subtitle: copy.kind(item), detail: FiveLocalization.isolateLTR(item.number),
                leading: .initials(ManagementRecordPresentation.initials(copy.name(item)))
            ) {
                if case let .leave(request) = item {
                    FiveStatusBadge(kind: request.status.badge, label: copy.status(request.status))
                }
            }
            .accessibilityAddTraits(.isHeader)
        }
    }

    private func facts(_ item: ApprovalItem) -> some View {
        Section {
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
                if request.evidence == nil {
                    optionalFact("detail.question", request.question)
                }
            case let .details(request):
                fact("detail.newValue", request.value)
                optionalFact("detail.reason", request.reason)
            case let .service(request):
                ForEach(request.lines(copy.requests), id: \.self) { Text($0).font(Font.five.body) }
            case .payslipQuestion:
                EmptyView() // The dedicated question page is the only detail/answer route.
            }
            fact("detail.received", copy.received(item.createdAt))
            if case let .service(request) = item {
                RequestProofButton(
                    request: request, preview: model.requestProof, copy: copy.requests,
                    access: model.api.managementAdmitted { model.currentItem(id) == item },
                    stillCurrent: { model.currentItem(id) == item }
                )
            }
        } footer: {
            Text(copy("detail.deviceTime"))
        }
    }

    private func withdrawalSummary(_ request: TeamLeaveRequest) -> String {
        "\(copy.name(.leave(request))) · \(copy.day(request.startDate)) – \(copy.day(request.endDate))"
    }

    @ViewBuilder
    private func withdrawalRow(_ item: ApprovalItem) -> some View {
        let canWithdraw = model.currentItem(id) == item && !model.intents.isOpen(id)
        if case let .leave(request) = item, request.canUndo, canWithdraw, model.withdrawal.isOpen(to: request.id) {
            Section {
                Button(LeaveCopy(language: language).text("undo.button"), role: .destructive) {
                    model.withdrawal.clear()
                    withdrawing = true
                }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("approval-undo")
            }
        }
    }

    @ViewBuilder
    private func decision(_ item: ApprovalItem) -> some View {
        let write = model.writes[id]
        let ask = model.asks[id]
        let isOpen = write?.unconfirmedDraft != nil
        let isAskOpen = ask?.unconfirmedDraft != nil
        if item.canDecide || isOpen || isAskOpen {
            Section {
                if let write {
                    LiveWriteNotice(write, language: language) { _ in }
                }
                if let ask {
                    LiveWriteNotice(ask, language: language) { _ in
                        Task { await model.asked(id) }
                    }
                }
                if ask?.isSending == true {
                    ProgressView(copy("ask.busy"))
                        .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget)
                } else if !isOpen, !isAskOpen, model.currentItem(id) == item, !model.intents.isOpen(id) {
                    buttons(item, isSending: write?.isSending == true)
                }
            }
        }
    }

    private var approveKey: String {
        switch id.kind {
        case .leave, .service: "action.approve"
        case .attendance: "action.accept"
        case .details: "action.markDone"
        case .payslipQuestion: "question.title"
        }
    }

    @ViewBuilder
    private func buttons(_ item: ApprovalItem, isSending: Bool) -> some View {
        if case .details = item {
            // Marking it done records the answer only. The person's record is changed elsewhere.
            Text(copy("details.changeFirst"))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("approval-change-first")
        }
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
            let layout = textSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: CGFloat.five.space8))
                : AnyLayout(HStackLayout(spacing: CGFloat.five.space8))
            layout {
                FiveButton(copy("action.reject"), role: .destructive) {
                    rejecting = true
                }
                .accessibilityIdentifier("approval-reject")
                FiveButton(copy(approveKey), isDisabled: item.needsWitness) {
                    confirmingApproval = true
                }
                .accessibilityIdentifier("approval-approve")
            }
            if id.kind.canAsk {
                FiveButton(copy("ask.action"), role: .secondary) {
                    asking = true
                }
                .accessibilityIdentifier("approval-ask")
            }
        }
    }
}

private extension ApprovalDetailView {
    @ViewBuilder
    func optionalFact(_ key: String, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            fact(key, value)
        }
    }

    func fact(_ key: String, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: CGFloat.five.space12) {
                Text(copy(key))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                    .fixedSize()
                Spacer(minLength: CGFloat.five.space8)
                Text(value)
                    .font(Font.five.body)
                    .foregroundStyle(Color.five.ink)
                    .multilineTextAlignment(.trailing)
                    .fixedSize()
            }
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(copy(key))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                Text(value)
                    .font(Font.five.body)
                    .foregroundStyle(Color.five.ink)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}
