import CoreNetwork
import DesignSystem
import SwiftUI

/// A native date grid and a large-text alternative. The agenda is made from the same server rows.
struct CalendarMonthView: View {
    let period: CalendarPeriod
    let counts: [String: Int]
    let today: String
    let selected: String?
    let incomplete: Bool
    let copy: WorkCopy
    let select: (String) -> Void

    @Environment(\.dynamicTypeSize) private var textSize

    private var month: CalendarMonthLayout {
        CalendarMonthLayout(period: period)
    }

    var body: some View {
        if textSize.isAccessibilitySize {
            dateMenu
        } else {
            ViewThatFits(in: .horizontal) {
                grid.frame(minWidth: 7 * CGFloat.five.minTapTarget)
                dateMenu
            }
        }
    }

    private var grid: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(minimum: CGFloat.five.minTapTarget), spacing: 0), count: 7),
            spacing: CGFloat.five.space4
        ) {
            ForEach(Array(period.weekdayLabels(copy.language).enumerated()), id: \.offset) { _, label in
                Text(label)
                    .font(Font.five.caption)
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityHidden(true)
            }
            ForEach(month.slots.indices, id: \.self) { index in
                if let date = month.slots[index] {
                    button(date)
                } else {
                    Color.clear
                        .frame(minHeight: CGFloat.five.minTapTarget)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    /// A native menu avoids 31 oversized rows before the agenda on narrow or large-text layouts.
    private var dateMenu: some View {
        Menu {
            ForEach(month.dates, id: \.self) { date in
                let day = WorkplaceTime.day(of: date)
                let title = "\(period.dayLabel(date, copy.language)) · \(countLabel(day))"
                Button {
                    select(day)
                } label: {
                    if day == selected {
                        Label(title, systemImage: "checkmark")
                    } else {
                        Text(title)
                    }
                }
                .accessibilityIdentifier("calendar-day-\(day)")
            }
        } label: {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Label(copy("month.chooseDay"), systemImage: "calendar")
                    .font(Font.five.headline)
                if let selected, let date = WorkplaceTime.noon(of: selected) {
                    Text("\(period.dayLabel(date, copy.language)) · \(countLabel(selected))")
                        .font(Font.five.secondary)
                }
            }
            .padding(.horizontal, CGFloat.five.space8)
            .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
        }
        .accessibilityIdentifier("calendar-date-menu")
    }

    private func countLabel(_ day: String) -> String {
        let count = counts[day, default: 0]
        if incomplete {
            return count == 0 ? copy("month.count.unknown") : copy("month.count.incomplete", copy.number(count))
        }
        return copy.plural("month.count", count)
    }

    private func button(_ date: Date) -> some View {
        let day = WorkplaceTime.day(of: date)
        return CalendarDateButton(
            period: period, date: date, count: counts[day, default: 0], countLabel: countLabel(day),
            incomplete: incomplete, isSelected: day == selected, isToday: day == today, copy: copy
        ) {
            select(day)
        }
    }
}

private struct CalendarDateButton: View {
    let period: CalendarPeriod
    let date: Date
    let count: Int
    let countLabel: String
    let incomplete: Bool
    let isSelected: Bool
    let isToday: Bool
    let copy: WorkCopy
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            label
                .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget)
                .contentShape(Rectangle())
                .background(
                    isSelected ? Color.five.primaryAction : Color.clear,
                    in: FiveRadius.continuous(FiveRadius.chip)
                )
                .overlay {
                    if isToday, !isSelected {
                        FiveRadius.continuous(FiveRadius.chip)
                            .strokeBorder(Color.five.ink, lineWidth: 1)
                    }
                }
                .foregroundStyle(isSelected ? Color.five.onPrimaryAction : Color.five.ink)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(period.dayLabel(date, copy.language))
        .accessibilityValue(isToday ? "\(copy("today")), \(countLabel)" : countLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("calendar-day-\(WorkplaceTime.day(of: date))")
    }

    private var label: some View {
        VStack(spacing: 2) {
            Text(copy.number(period.calendar.component(.day, from: date)))
                .font(Font.five.numbers(.body.weight(isToday || isSelected ? .bold : .regular)))
            Text(count == 0 ? (incomplete ? copy("month.grid.unknownMark") : " ") : copy.number(count))
                .font(Font.five.numbers(.caption2))
                .foregroundStyle(isSelected ? Color.five.onPrimaryAction : Color.five.inkSecondary)
        }
    }
}
