#if DEBUG
import Foundation

/// Synthetic Home readings use the existing seeded rows and the preview caller's current reaches.
enum PreviewManagementHome {
    static func overview(_ person: PreviewPerson, _ state: PreviewState) -> PreviewJSON? {
        guard [PreviewPerson.owner, .lead, .office].contains(person),
              PreviewPeople.reach("home", person, state) != "none",
              !state.missingHRSpaces.contains(person)
        else { return nil }
        var copy = state
        let tiles = tiles(person, &copy)
        let leave: PreviewJSON
        if ["all", "team"].contains(PreviewPeople.reach("leaves", person, state)) {
            let rows = PreviewApprovals.leaveRows(&copy).filter {
                $0["status"] == "pending" && PreviewApprovals.visible($0, person, state)
            }
            leave = count(rows.count)
        } else {
            leave = notAdmitted
        }
        let correction: PreviewJSON
        if PreviewPeople.reach("fingerprint", person, state) == "all" {
            let rows = PreviewApprovals.correctionRows(&copy).filter {
                $0["status"] == "pending" && PreviewApprovals.visible($0, person, state)
            }
            correction = count(rows.count)
        } else {
            correction = notAdmitted
        }
        return [
            "evaluatedForCairoDate": .string(PreviewClock.day(0)), "authorityRevision": 1,
            "tiles": .array(tiles), "mobileApprovals": ["leave": leave, "attendanceCorrection": correction],
        ]
    }

    private static func tiles(_ person: PreviewPerson, _ state: inout PreviewState) -> [PreviewJSON] {
        let peopleReach = PreviewPeople.reach("people", person, state)
        var tiles: [PreviewJSON] = []
        if ["all", "team"].contains(peopleReach) {
            let rows = PreviewPeople.rows(&state).filter {
                $0["status"] == "active" && (peopleReach == "all" || $0["managerId"].text == person.employeeID)
            }
            tiles.append(["id": "people", "destination": "people", "reading": count(rows.count)])
        }
        if PreviewPeople.reach("roles", person, state) == "all" {
            let rows = state.rows(PreviewHiring.roleTable, seed: PreviewHiringSeed.roles).filter {
                $0["status"] == "open" && $0["archivedAt"] == .null
            }
            tiles.append(["id": "roles", "destination": "roles", "reading": count(rows.count)])
        }
        if PreviewPeople.reach("candidates", person, state) == "all" {
            let rows = state.rows(PreviewHiring.interviewTable, seed: PreviewHiringSeed.interviews).filter {
                $0["status"] != "cancelled" && $0["archivedAt"] == .null
            }
            let destination: PreviewJSON = PreviewPeople.reach("calendar", person, state) == "all"
                ? "calendar" : .null
            tiles.append(["id": "interviews", "destination": destination, "reading": count(rows.count)])
        }
        return tiles
    }

    private static func count(_ value: Int) -> PreviewJSON {
        ["state": "loaded", "count": .number(Double(value))]
    }

    private static var notAdmitted: PreviewJSON { ["state": "not_admitted"] }
}
#endif
