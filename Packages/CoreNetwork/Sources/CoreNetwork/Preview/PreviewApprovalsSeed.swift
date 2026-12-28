#if DEBUG
import Foundation

/// Invented rows. Leave rows carry `team`, `balanceShort` and `periods` for the preview's own rules.
enum PreviewApprovalsSeed {
    static func id(_ head: String) -> String {
        "\(head)-0000-4000-8000-000000000000"
    }

    /// One invented leave request. A nil person is someone who never signs in to the preview.
    private struct Leave {
        var head: String
        var person: PreviewPerson?
        var name: String
        var type = "Annual leave"
        /// First and last day, counted from today.
        var days: (Int, Int)
        var count: Double
        var age: Int
        var status = "pending"
        var extra: [String: PreviewJSON] = [:]
    }

    private struct Correction {
        var head: String
        var person: PreviewPerson?
        var name: String
        var kind: String
        var time: String
        var age: Int
        var witness = false
        var question: PreviewJSON = .null
        var evidence: PreviewJSON = .null
    }

    static func leave() -> [PreviewJSON] {
        let paidMonth = PreviewJSON.string(String(PreviewClock.day(-20).prefix(7)))
        return [
            Leave(
                head: "a1f3c2d0", person: .employee, name: "Mona Sample", days: (10, 12), count: 2.5, age: 1,
                extra: [
                    "messages": [
                        message("question", "Who covers your work?", -1), message("reply", "Youssef does.", 0),
                    ],
                ]
            ),
            Leave(
                head: "b2e4d1c0", name: "Youssef Example", type: "Unpaid leave", days: (-20, -19), count: 2, age: 2,
                extra: ["periods": [paidMonth]]
            ),
            Leave(
                head: "c3d5e2b0", name: "Nour Example", type: "Sick leave", days: (3, 4), count: 2, age: 3,
                extra: ["balanceShort": true]
            ),
            Leave(head: "d4c6f3a0", person: .lead, name: "Layla Sample", days: (20, 24), count: 5, age: 4),
            Leave(head: "e5b7a490", person: .owner, name: "Omar Sample", days: (30, 31), count: 2, age: 5),
            Leave(
                head: "a7b9c670", name: "Salma Example", days: (-1, 1), count: 3, age: 9, status: "approved"
            ),
            Leave(
                head: "f6a8b580", person: .employee, name: "Mona Sample", days: (-40, -39), count: 2, age: 45,
                status: "approved"
            ),
            Leave(
                head: "a7999670", name: "Youssef Example", days: (15, 15), count: 1, age: 6, status: "more_info",
                extra: ["messages": [message("question", "Can this wait a week?", -5)]]
            ),
        ].map(row)
    }

    static func corrections() -> [PreviewJSON] {
        [
            Correction(head: "1a2b3c4d", person: .employee, name: "Mona Sample", kind: "in", time: "09:05", age: 1),
            Correction(head: "2b3c4d5e", name: "Youssef Example", kind: "out", time: "17:30", age: 2, witness: true),
            Correction(
                head: "3c4d5e6f", name: "Nour Example", kind: "in", time: "08:55", age: 3, question: "Which door?",
                evidence: answered(PreviewAttendance.request("Which door?", ["photo"]))
            ),
        ].map(row)
    }

    /// The employee has sent everything that was asked for.
    private static func answered(_ request: PreviewJSON) -> PreviewJSON {
        var request = request
        request["status"] = "answered"
        request["received"] = request["proof"]
        request["answeredAt"] = .string(PreviewClock.instant(-1))
        return request
    }

    static func message(_ kind: String, _ text: String, _ age: Int) -> PreviewJSON {
        ["kind": .string(kind), "text": .string(text), "createdAt": .string(PreviewClock.instant(age))]
    }

    private static func employeeID(_ person: PreviewPerson?, _ head: String) -> PreviewJSON {
        .string(person?.employeeID ?? id(head))
    }

    private static func row(_ leave: Leave) -> PreviewJSON {
        // The lead's team is everyone here except the owner and the lead.
        let inTeam = leave.person != .owner && leave.person != .lead
        var fields: [String: PreviewJSON] = [
            "id": .string(id(leave.head)), "employeeId": employeeID(leave.person, "99999999"),
            "employeeName": .string(leave.name), "leaveTypeId": .string(id("77777777")),
            "leaveTypeName": .string(leave.type), "startDate": .string(PreviewClock.day(leave.days.0)),
            "endDate": .string(PreviewClock.day(leave.days.1)), "workdays": .number(leave.count),
            "status": .string(leave.status), "reason": "Family plans", "decisionNote": nil, "decidedAt": nil,
            "createdAt": .string(PreviewClock.instant(-leave.age)), "canDecide": false, "team": .bool(inTeam),
            "messages": [],
        ]
        fields.merge(leave.extra) { _, new in new }
        return .object(fields)
    }

    private static func row(_ correction: Correction) -> PreviewJSON {
        [
            "id": .string(id(correction.head)), "employeeId": employeeID(correction.person, "88888888"),
            "employeeName": .string(correction.name), "kind": .string(correction.kind),
            "date": .string(PreviewClock.day(-correction.age)), "time": .string(correction.time),
            "reason": "The reader did not record me", "question": correction.question,
            "evidenceRequest": correction.evidence, "needsWitness": .bool(correction.witness),
            "createdAt": .string(PreviewClock.instant(-correction.age)), "status": "pending",
        ]
    }
}
#endif
