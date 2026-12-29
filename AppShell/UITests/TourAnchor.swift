import Foundation
import XCTest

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

/// Dina intentionally replaces the HR bars with its own admitted phone workspace. The ordinary
/// native bar assertions on every other HR route stay unchanged. This gate checks real data doors.
@MainActor
enum DinaTourValidation {
    static func ready(_ journey: AppJourney, title: String) -> Bool {
        let app = journey.app
        let header = journey.element("dina-title")
        guard header.waitForExistence(timeout: 15), header.label.contains(title) else {
            XCTFail("Missing localized Dina workspace title")
            return false
        }
        guard home(journey),
              uniqueButton("dina-back-to-hr", journey),
              uniqueButton("dina-new-chat", journey),
              uniqueButton("dina-history", journey),
              uniqueButton("dina-files-link", journey),
              uniqueButton("dina-tab-more", journey) else { return false }
        XCTAssertTrue(app.tabBars.allElementsBoundByAccessibilityElement.allSatisfy { !$0.isHittable },
                      "Dina must not show the HR tab bar underneath its own dock")
        XCTAssertTrue(app.navigationBars.allElementsBoundByAccessibilityElement.allSatisfy { !$0.isHittable },
                      "Dina must not show the HR navigation bar underneath its own chrome")

        journey.tap("dina-history")
        guard loaded(["dina-chat-row", "dina-chats-empty"], journey, page: "Dina history") else { return false }
        journey.tap("dina-history-close")
        guard home(journey) else { return false }

        journey.tap("dina-files-link")
        guard loaded(["dina-file-row", "dina-files-empty"], journey, page: "Dina attachments") else { return false }
        XCTAssertTrue(journey.button("dina-files-link").isSelected)
        XCTAssertFalse(journey.element("dina-input").exists)
        journey.tap("dina-tab-home")
        guard home(journey) else { return false }

        journey.tap("dina-tab-more")
        guard uniqueButton("dina-memory-link", journey), uniqueButton("dina-automations-link", journey) else {
            return false
        }
        XCTAssertFalse(journey.button("dina-tab-approvals").exists, "No fictitious approvals capability")
        journey.tap("dina-more-close")
        return home(journey)
    }

    private static func home(_ journey: AppJourney) -> Bool {
        let input = journey.element("dina-input")
        let hero = journey.element("dina-chat-empty")
        guard uniqueButton("dina-tab-home", journey),
              input.waitForExistence(timeout: 15), input.isHittable, hero.exists, !hero.frame.isEmpty,
              journey.app.frame.contains(CGPoint(x: hero.frame.midX, y: hero.frame.midY)),
              journey.button("dina-tab-home").isSelected
        else {
            XCTFail("Dina's active chat workspace did not restore")
            return false
        }
        return true
    }

    private static func uniqueButton(_ id: String, _ journey: AppJourney) -> Bool {
        let query = journey.app.buttons.matching(identifier: id)
        guard query.firstMatch.waitForExistence(timeout: 15),
              query.allElementsBoundByAccessibilityElement.count == 1,
              query.firstMatch.isHittable
        else {
            XCTFail("Expected one live Dina control: \(id)")
            return false
        }
        return true
    }

    private static func loaded(_ ids: [String], _ journey: AppJourney, page: String) -> Bool {
        let query = journey.app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier IN %@", argumentArray: [ids])
        )
        guard query.firstMatch.waitForExistence(timeout: 15) else {
            XCTFail("Missing returned data or true empty state on \(page)")
            return false
        }
        journey.settle(page)
        XCTAssertTrue(query.allElementsBoundByAccessibilityElement.contains(where: \.isHittable))
        return true
    }
}
