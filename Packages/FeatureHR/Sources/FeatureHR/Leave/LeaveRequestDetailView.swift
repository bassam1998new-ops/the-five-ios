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
        LeaveReplyCard(model: model, request: request)
        activity(request)
        withdrawal(request)
    }

    private func summary(_ request: LeaveRequest) -> some View {
        EmployeeBoardCard(title: copy.typeName(request), symbol: "calendar", accent: Color.five.primaryAction) {
            FiveStatusBadge(kind: copy.badge(request.status), label: copy.status(request.status))
            Text(copy.range(request.startDate, request.endDate))
                .font(Font.five.cardTitle)
                .foregroundStyle(Color.five.ink)
            Text(copy.days(request.workdays))
                .font(Font.five.title2)
                .monospacedDigit()
                .foregroundStyle(Color.five.ink)
            Divider()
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
            EmployeeBoardCard(title: copy.text("detail.yourNote"), symbol: "text.bubble") {
                EmployeeNote(text: reason)
            }
        }
        if request.status == .rejected {
            EmployeeBoardCard(
                title: copy.text("detail.rejectionReason"),
                symbol: "text.bubble",
                accent: Color.five.destructive
            ) {
                EmployeeNote(text: request.decisionNote ?? copy.text("detail.noReason"))
            }
        } else if let note = request.decisionNote {
            EmployeeBoardCard(title: copy.text("detail.decisionNote"), symbol: "text.bubble") {
                EmployeeNote(text: note)
            }
        }
    }

    private func activity(_ request: LeaveRequest) -> some View {
        EmployeeBoardCard(title: copy.text("detail.activity"), symbol: "clock") {
            activityRow(copy.text("activity.sent"), date: request.createdAt, symbol: "paperplane")
            if let decided = request.decidedAt, !request.status.isOpen {
                Divider()
                activityRow(copy.text("activity.\(request.status.rawValue)"), date: decided, symbol: "clock")
            }
        }
    }

    private func activityRow(_ title: String, date: Date, symbol: String) -> some View {
        FiveRecordRow(title, subtitle: copy.day(of: date), leading: .symbol(symbol))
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
        LiveWriteNotice(write, language: model.context.language) { _ in
            Task { await model.withdrawConfirmed(request.id) }
        }
        if request.status == .cancelled, write.isSaved {
            EmployeeNote(text: copy.text("withdraw.done"))
                .accessibilityIdentifier("leave-withdrawn")
        }
    }
}
