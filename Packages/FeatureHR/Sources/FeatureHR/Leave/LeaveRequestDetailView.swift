import CoreNetwork
import DesignSystem
import SwiftUI

struct LeaveRequestDetailView: View {
    let model: LeaveModel
    let id: UUID
    @State private var isConfirming = false

    private var copy: LeaveCopy {
        LeaveCopy(language: model.context.language)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: CGFloat.five.space16) {
                if let request = model.request(id) {
                    content(request)
                } else {
                    LiveStateView(
                        model.requests, language: model.context.language, retry: { await model.loadRequests() },
                        content: { _ in EmployeeNote(text: copy.text("detail.missing")) }
                    )
                }
            }
            .padding(CGFloat.five.screenMargin)
        }
        .background(Color.five.canvas)
        .navigationTitle(copy.text("detail.title"))
        .refreshable { await model.refresh() }
        // A check of an unconfirmed withdrawal can also end in a refusal.
        .onChange(of: model.cancelWrite(for: id).problem) { _, _ in
            if model.changedElsewhere != id {
                Task { await model.withdrawRefused(id) }
            }
        }
    }

    @ViewBuilder
    private func content(_ request: LeaveRequest) -> some View {
        if model.changedElsewhere == request.id {
            EmployeeNote(text: copy.text("withdraw.stale"))
                .accessibilityIdentifier("leave-stale")
        }
        summary(request)
        notes(request)
        activity(request)
        withdrawal(request)
    }

    private func summary(_ request: LeaveRequest) -> some View {
        EmployeeCard(title: copy.typeName(request)) {
            FiveStatusBadge(kind: copy.badge(request.status), label: copy.status(request.status))
            Text(copy.range(request.startDate, request.endDate))
                .font(Font.five.rowTitle)
                .foregroundStyle(Color.five.ink)
            EmployeeNote(text: copy.days(request.workdays))
            EmployeeNote(text: copy.text("detail.sent", copy.day(of: request.createdAt)))
            EmployeeNote(text: copy.text(request.status == .approved ? "detail.balanceCounted" : balanceKey(request)))
        }
        .accessibilityIdentifier("leave-detail")
    }

    private func balanceKey(_ request: LeaveRequest) -> String {
        request.status.isOpen ? "detail.balanceWaiting" : "detail.balanceUntouched"
    }

    @ViewBuilder
    private func notes(_ request: LeaveRequest) -> some View {
        if let reason = request.reason {
            EmployeeCard(title: copy.text("detail.yourNote")) {
                EmployeeNote(text: reason)
            }
        }
        if request.status == .rejected {
            EmployeeCard(title: copy.text("detail.rejectionReason")) {
                EmployeeNote(text: request.decisionNote ?? copy.text("detail.noReason"))
            }
        } else if let note = request.decisionNote {
            EmployeeCard(title: copy.text("detail.decisionNote")) {
                EmployeeNote(text: note)
            }
        }
        if request.status == .moreInfo {
            EmployeeCard(title: nil) {
                EmployeeNote(text: copy.text("detail.moreInfo"))
            }
        }
    }

    private func activity(_ request: LeaveRequest) -> some View {
        EmployeeCard(title: copy.text("detail.activity")) {
            EmployeeNote(text: "\(copy.text("activity.sent")) · \(copy.day(of: request.createdAt))")
            if let decided = request.decidedAt, !request.status.isOpen {
                EmployeeNote(text: "\(copy.text("activity.\(request.status.rawValue)")) · \(copy.day(of: decided))")
            }
        }
    }

    @ViewBuilder
    private func withdrawal(_ request: LeaveRequest) -> some View {
        let write = model.cancelWrite(for: request.id)
        if request.status.isOpen, write.unconfirmedDraft == nil {
            FiveButton(
                copy.text(write.isSending ? "withdraw.busy" : "withdraw.action"), role: .destructive,
                isDisabled: write.isSending
            ) {
                isConfirming = true
            }
            .accessibilityIdentifier("leave-withdraw")
            .confirmationDialog(copy.text("withdraw.title"), isPresented: $isConfirming, titleVisibility: .visible) {
                Button(copy.text("withdraw.confirm"), role: .destructive) {
                    Task { await model.withdraw(request.id) }
                }
                Button(copy.text("withdraw.keep"), role: .cancel) {}
            } message: {
                Text(copy.text("withdraw.message"))
            }
        }
        LiveWriteNotice(write, language: model.context.language) { id in
            Task { await model.withdrawConfirmed(id) }
        }
        if request.status == .cancelled, case .confirmed = write.phase {
            EmployeeNote(text: copy.text("withdraw.done"))
                .accessibilityIdentifier("leave-withdrawn")
        }
    }
}
