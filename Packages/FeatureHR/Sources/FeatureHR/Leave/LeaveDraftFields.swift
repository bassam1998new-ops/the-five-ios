import CoreNetwork
import DesignSystem
import SwiftUI

/// The leave type of a draft, with what is left next to each type once the balance is known.
struct LeaveTypeRow: View {
    @Bindable var draft: LeaveDraft
    let types: LiveLoad<[LeaveType]>
    let problems: [String: String]
    let retry: () async -> Void

    private var copy: LeaveCopy {
        LeaveCopy(language: draft.context.language)
    }

    var body: some View {
        if types.value?.isEmpty == true {
            EmployeeNote(text: copy.text("types.none"))
        } else if types.value == nil, let problem = types.problem {
            LiveProblemView(problem: problem, language: draft.context.language, retry: retry)
        } else {
            VStack(alignment: .leading) {
                Picker(copy.text("request.type"), selection: $draft.typeID) {
                    ForEach(types.value ?? []) { type in
                        Text(label(type)).tag(UUID?.some(type.id))
                    }
                }
                .accessibilityIdentifier("leave-type")
                if let message = problems["leaveTypeId"] {
                    LeaveWarning(message: message)
                }
            }
        }
    }

    private func label(_ type: LeaveType) -> String {
        guard let balance = draft.balances.value?.items.first(where: { $0.typeID == type.id }) else { return type.name }
        return copy.text("request.typeLeft", type.name, copy.days(balance.remaining))
    }
}

/// The first and last day of a leave draft, in the server's calendar, with its refusals under them.
struct LeaveDateFields: View {
    let draft: LeaveDraft
    let problems: [String: String]
    var ownLayout = false

    private var copy: LeaveCopy {
        LeaveCopy(language: draft.context.language)
    }

    var body: some View {
        Group {
            if ownLayout {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: CGFloat.five.space12) {
                        dateColumn(
                            "request.from",
                            path: \.start,
                            range: draft.startRange,
                            id: "leave-from",
                            field: "startDate"
                        )
                        endColumn
                    }
                    VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                        dateColumn(
                            "request.from",
                            path: \.start,
                            range: draft.startRange,
                            id: "leave-from",
                            field: "startDate"
                        )
                        endColumn
                    }
                }
            } else {
                DatePicker(
                    copy.text("request.from"), selection: day(\.start), in: draft.startRange, displayedComponents: .date
                )
                .accessibilityIdentifier("leave-from")
                error("startDate")
                DatePicker(
                    copy.text("request.to"), selection: day(\.end), in: draft.start.date..., displayedComponents: .date
                )
                .accessibilityIdentifier("leave-to")
                error("endDate")
            }
        }
        .environment(\.calendar, LeaveDay.calendar)
        .environment(\.timeZone, .gmt)
        .environment(\.locale, FiveLocale.westernDigits(for: draft.context.language.locale))
    }

    private func dateColumn(
        _ key: String, path: ReferenceWritableKeyPath<LeaveDraft, LeaveDay>,
        range: ClosedRange<Date>, id: String, field: String
    ) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            dateLabel(key)
            DatePicker(copy.text(key), selection: day(path), in: range, displayedComponents: .date)
                .datePickerStyle(.compact)
                .labelsHidden()
                .accessibilityLabel(copy.text(key))
                .accessibilityIdentifier(id)
                .frame(minHeight: CGFloat.five.minTapTarget)
            error(field)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var endColumn: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            dateLabel("request.to")
            DatePicker(
                copy.text("request.to"),
                selection: day(\.end),
                in: draft.start.date...,
                displayedComponents: .date
            )
            .datePickerStyle(.compact)
            .labelsHidden()
            .accessibilityLabel(copy.text("request.to"))
            .accessibilityIdentifier("leave-to")
            .frame(minHeight: CGFloat.five.minTapTarget)
            error("endDate")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func dateLabel(_ key: String) -> some View {
        Text(copy.text(key))
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.inkSecondary)
            .accessibilityHidden(true)
    }

    private func day(_ path: ReferenceWritableKeyPath<LeaveDraft, LeaveDay>) -> Binding<Date> {
        let draft = draft
        return Binding(get: { draft[keyPath: path].date }, set: { draft[keyPath: path] = LeaveDay($0) })
    }

    @ViewBuilder
    private func error(_ field: String) -> some View {
        if let message = problems[field] {
            LeaveWarning(message: message)
        }
    }
}

/// The optional note of a leave draft.
struct LeaveNoteField: View {
    @Bindable var draft: LeaveDraft
    let problems: [String: String]
    let isLocked: Bool

    private var copy: LeaveCopy {
        LeaveCopy(language: draft.context.language)
    }

    var body: some View {
        Text(copy.text("request.note"))
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.inkSecondary)
            .accessibilityHidden(true)
        TextField(copy.text("request.note"), text: $draft.reason, axis: .vertical)
            .lineLimit(3...)
            .padding(CGFloat.five.space12)
            .background(Color.five.canvas, in: FiveRadius.continuous(FiveRadius.chip))
            .overlay {
                FiveRadius.continuous(FiveRadius.chip).strokeBorder(Color.five.hairline, lineWidth: 1)
            }
            .disabled(isLocked)
            .accessibilityLabel(copy.text("request.note"))
            .accessibilityIdentifier("leave-note")
        if draft.reason.count > LeaveDraft.reasonLimit {
            LeaveWarning(message: copy.text("request.noteTooLong"))
        }
        if let message = problems["reason"] {
            LeaveWarning(message: message)
        }
    }
}

/// One line that says why a leave form cannot be sent as it is.
struct LeaveWarning: View {
    let message: String

    var body: some View {
        Text(message)
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.destructive)
            .fixedSize(horizontal: false, vertical: true)
    }
}
