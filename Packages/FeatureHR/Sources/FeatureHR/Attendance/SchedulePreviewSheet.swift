import CoreNetwork
import DesignSystem
import SwiftUI

/// What a change would do, and the button that does it.
struct SchedulePreviewSheet: View {
    @Bindable var model: ScheduleChangeModel
    let copy: AttendanceCopy
    let saved: () async -> Void
    let close: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                if model.write.isSaved {
                    receipt
                } else if let preview = model.preview {
                    summary(preview)
                    people(preview)
                    actions(preview)
                } else if let problem = model.problem {
                    Text(problem.message ?? copy("schedule.failed"))
                        .foregroundStyle(Color.five.destructive)
                        .accessibilityIdentifier("schedule-preview-failed")
                } else {
                    ProgressView(copy("schedule.previewing"))
                }
            }
            .navigationTitle(copy("schedule.preview"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("request.close"), action: close)
                        .accessibilityIdentifier("schedule-close")
                }
            }
        }
    }

    private var receipt: some View {
        Section {
            Label(copy("schedule.saved"), systemImage: "checkmark.circle")
                .font(Font.five.headline)
                .accessibilityIdentifier("schedule-saved")
            Button(copy("request.done"), action: close)
                .frame(minHeight: CGFloat.five.minTapTarget)
        }
    }

    private func summary(_ preview: SchedulePreview) -> some View {
        Section {
            LabeledContent(copy("schedule.people"), value: copy.number(preview.targetCount))
                .accessibilityIdentifier("schedule-target-count")
            LabeledContent(copy("schedule.affected"), value: copy.number(preview.affectedCount))
            ForEach(ScheduleFinding.allCases.filter { preview.findings[$0] != nil }, id: \.self) { finding in
                LabeledContent(
                    copy("schedule.finding.\(finding.rawValue)"), value: copy.number(preview.findings[finding] ?? 0)
                )
            }
            if case .shift = model.change {
                Text(copy("schedule.startsToday"))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
            }
        }
    }

    private func people(_ preview: SchedulePreview) -> some View {
        Section(copy("team.people")) {
            ForEach(preview.people) { person in
                VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                    Text(person.name)
                    Text(copy(person.changes ? "schedule.changes" : "schedule.unchanged"))
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                }
                .accessibilityElement(children: .combine)
            }
            if preview.targetCount > preview.people.count {
                Text(copy("schedule.more").replacingOccurrences(
                    of: "%@", with: copy.number(preview.targetCount - preview.people.count)
                ))
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityIdentifier("schedule-more-people")
            }
        }
    }

    private func actions(_ preview: SchedulePreview) -> some View {
        Section {
            if !preview.canApply {
                Text(copy("schedule.reason.\(Self.reasonKey(preview.reason))"))
                    .foregroundStyle(Color.five.destructive)
                    .accessibilityIdentifier("schedule-reason")
            } else {
                if preview.customCount > 0 {
                    Toggle(isOn: $model.replacesCustom) {
                        Text(copy("schedule.replaceCustom").replacingOccurrences(
                            of: "%@", with: copy.number(preview.customCount)
                        ))
                    }
                    .disabled(model.waitsForAnswer)
                }
                if preview.futureCount > 0 {
                    Toggle(isOn: $model.replacesFuture) {
                        Text(copy("schedule.replaceFuture").replacingOccurrences(
                            of: "%@", with: copy.number(preview.futureCount)
                        ))
                    }
                    .disabled(model.waitsForAnswer)
                }
                LiveWriteNotice(model.write, language: copy.language) { _ in
                    Task { await saved() }
                }
                if model.write.unconfirmedDraft == nil {
                    Button(model.write.isSending ? copy("request.sending") : copy("schedule.confirm")) {
                        Task {
                            await model.confirm()
                            if model.write.isSaved {
                                await saved()
                            }
                        }
                    }
                    .font(Font.five.button)
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .disabled(model.confirmation == nil || model.write.isSending)
                    .accessibilityIdentifier("schedule-confirm")
                }
            }
        }
    }

    static func reasonKey(_ reason: String?) -> String {
        let known = [
            "missing_hours", "payroll_review_required", "leave_review_required", "schedule_review_required",
            "no_changes",
        ]
        return reason.flatMap { known.contains($0) ? $0 : nil } ?? "other"
    }
}
