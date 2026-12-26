import CoreNetwork
import DesignSystem
import SwiftUI

/// Authoritative before/after values and complete population counts, with token-bound pages of names.
struct ShiftTemplateReview: View {
    let preview: ShiftTemplatePreview
    let places: [ShiftTemplatePlace]
    let copy: AttendanceCopy
    let more: () -> Void

    var body: some View {
        Section(copy("template.changed")) {
            ForEach(preview.fields, id: \.self) { field in
                VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                    Text(copy("template.field.\(field.rawValue)"))
                        .font(Font.five.headline)
                    LabeledContent(copy("template.before"), value: display(field, preview.before))
                    LabeledContent(copy("template.after"), value: display(field, preview.after))
                }
                .accessibilityElement(children: .combine)
            }
            if !preview.changedDays.isEmpty {
                LabeledContent(copy("template.changedDays"), value: days(preview.changedDays))
            }
        }
        Section(copy("template.impact")) {
            ForEach(ShiftTemplateFinding.allCases, id: \.self) { finding in
                LabeledContent(copy("template.finding.\(finding.rawValue)"),
                               value: copy.number(preview.impact.counts[finding] ?? 0))
            }
            if preview.impact.companyDayLocked {
                Text(copy("template.companyLocked"))
                    .foregroundStyle(Color.five.destructive)
            }
        }
        Section(copy("team.people")) {
            if preview.people.isEmpty {
                Text(copy("team.empty"))
            }
            ForEach(preview.people) { person in
                VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                    Text(person.name).font(Font.five.headline)
                    Text(copy.day(person.startsOn))
                    if let end = person.endsOn { LabeledContent(copy("template.endsOn"), value: copy.day(end)) }
                    if person.future { Text(copy("template.person.future")) }
                    if person.leaveOverlap { Text(copy("template.person.leave")) }
                    if person.lockedPayroll { Text(copy("template.person.payroll")) }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("shift-template-person-\(person.id.uuidString.lowercased())")
            }
            if preview.nextOffset != nil {
                Text(copy("template.loadedPeople")
                    .replacingOccurrences(of: "%shown", with: copy.number(preview.people.count))
                    .replacingOccurrences(of: "%total", with: copy.number(preview.impact.targetCount)))
                    .font(Font.five.secondary)
                Button(copy("template.morePeople"), action: more)
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("shift-template-more-people")
            }
        }
    }

    private func days(_ days: [Int]) -> String {
        days.map { copy("week.\(WeekDay.allCases[$0].rawValue)") }.joined(separator: copy("week.separator"))
    }

    private func display(_ field: ShiftTemplateField, _ value: ShiftTemplateEdit) -> String {
        switch field {
        case .name: value.name
        case .start: copy.wallClock(value.start)
        case .end: copy.wallClock(value.end)
        case .workdays: days(value.workdays)
        case .placeId:
            if let id = value
                .placeID { places.first(where: { $0.id == id })?.name ?? copy("template.unavailablePlace") }
            else { copy("template.noPlace") }
        case .hasBreak: copy(value.hasBreak ? "template.yes" : "template.no")
        case .paidHours: hours(value.paidHours)
        case .overtimeAfterHours: hours(value.overtimeAfterHours)
        case .weekdayHours:
            if value.weekdayHours.isEmpty { copy("template.shiftHours") }
            else {
                value.weekdayHours.map { row in
                    "\(days([row.day])): \(copy.wallClock(row.start)) – \(copy.wallClock(row.end))"
                }.joined(separator: "\n")
            }
        }
    }

    private func hours(_ amount: Double?) -> String {
        guard let amount else { return copy("template.shiftHours") }
        let formatter = NumberFormatter()
        formatter.locale = FiveLocale.westernDigits(for: copy.language.locale)
        formatter.maximumFractionDigits = 3
        return formatter.string(from: NSNumber(value: amount)) ?? String(amount)
    }
}
