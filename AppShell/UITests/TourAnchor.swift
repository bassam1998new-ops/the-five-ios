import Foundation

/// Existing page-specific content (or the static navigation root), never a new test-only product view.
enum TourAnchor: Sendable {
    case ids([String], visible: [String]? = nil, scopedToScroll: Bool = false)
    case teamLeave
    case calendar
    case payrollSummary

    func predicate(_ language: String) -> NSPredicate {
        switch self {
        case let .ids(ids, _, _): NSPredicate(format: "identifier IN %@", argumentArray: [ids])
        case .teamLeave:
            NSPredicate(format: "identifier BEGINSWITH %@ OR identifier == %@", "approval-row-lv-", "approvals-empty")
        case .calendar:
            NSPredicate(
                format: "identifier IN %@ OR identifier MATCHES %@",
                argumentArray: [
                    ["calendar-row", "calendar-empty", "calendar-date-menu"], "calendar-day-[0-9]{4}-[0-9]{2}-[0-9]{2}",
                ]
            )
        case .payrollSummary:
            NSPredicate(format: "label ==[c] %@", language == "ar" ? "ملخص" : "Summary")
        }
    }

    func visiblePredicates(_ language: String) -> [NSPredicate] {
        switch self {
        case let .ids(_, visible?, scoped):
            let marker = NSPredicate(format: "identifier IN %@", argumentArray: [visible])
            return scoped ? [marker, predicate(language)] : [marker]
        case .teamLeave: return [NSPredicate(format: "identifier == %@", "team-leave-away")]
        default: return [predicate(language)]
        }
    }

    var needsVisibleLoadedContent: Bool {
        if case let .ids(_, _, scoped) = self { return scoped }
        return false
    }

    var additionalBlockers: [String] {
        switch self {
        case .calendar: ["calendar-day-loading"]
        case let .ids(ids, _, _)
            where ids.contains("candidate-row") || ids.contains("pipeline-row"): ["pipeline-loading"]
        default: []
        }
    }
}
