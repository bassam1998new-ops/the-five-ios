#if DEBUG
import Foundation

/// How the server treats a change that carries a retry key. It keeps a few fields of the answer, or the
/// refusal, and a repeat of the same key gets only those back.
struct PreviewReplays: Sendable {
    /// Where a kept field comes from.
    private enum Source: Sendable {
        case data(String)
        case text(String)
        /// A task's state is kept in words, from its completion time.
        case taskState
    }

    private struct Saved: Sendable {
        let body: PreviewJSON
        let reply: PreviewReply
    }

    private var saved: [String: Saved] = [:]

    /// The answer, and whether it is a repeat of a stored one.
    mutating func reply(to call: PreviewRequest, _ answer: () -> PreviewReply) -> (PreviewReply, Bool) {
        // The server knows the person before it looks at the key.
        let isWhole = Self.whole.contains(call.operationID)
        guard let fields = Self.stored[call.operationID] ?? (isWhole ? [:] : nil), let person = call.person
        else { return (answer(), false) }
        guard let key = call.key, UUID(uuidString: key) != nil else {
            return (.refusal(400, "validation_error", "A valid UUID Idempotency-Key header is required."), false)
        }
        let identity = "\(person.rawValue) \(call.operationID) \(key.lowercased())"
        if let earlier = saved[identity] {
            guard earlier.body == call.body else {
                let message = "This Idempotency-Key was already used with a different request payload."
                return (.refusal(409, "idempotency_conflict", message), false)
            }
            return (earlier.reply, true)
        }
        let result = answer()
        let remembered = isWhole ? Self.success(result) : Self.kept(result, fields)
        saved[identity] = remembered.map { Saved(body: call.body, reply: $0) }
        return (result, false)
    }

    private static func success(_ reply: PreviewReply) -> PreviewReply? {
        switch reply {
        case .success, .created: reply
        default: nil
        }
    }

    /// Nil when the server keeps nothing, so the same key runs again.
    private static func kept(_ reply: PreviewReply, _ fields: [String: Source]) -> PreviewReply? {
        switch reply {
        case let .success(data): .success(ref(data, fields, status: 200))
        case let .created(data): .created(ref(data, fields, status: 201))
        case let .failure(status, _, _): status < 500 && status != 401 && status != 426 ? reply : nil
        case .file: nil
        }
    }

    private static func ref(_ data: PreviewJSON, _ fields: [String: Source], status: Int) -> PreviewJSON {
        let values = fields.compactMapValues { source -> PreviewJSON? in
            switch source {
            case let .data(name): data[name] == .null ? nil : data[name]
            case let .text(value): .string(value)
            case .taskState: .string(data["doneAt"] == .null ? "open" : "done")
            }
        }
        return .object(values.isEmpty ? ["status": .number(Double(status))] : values)
    }

    private static let id: [String: Source] = ["id": .data("id")]
    private static let idStatus: [String: Source] = ["id": .data("id"), "status": .data("status")]
    private static let deleted: [String: Source] = ["id": .data("id"), "state": .text("deleted")]

    private static func idStatus(_ status: String) -> [String: Source] {
        ["id": .data("id"), "status": .text(status)]
    }

    private static func hiring(_ kind: String, status: String? = nil) -> [String: Source] {
        ["id": .data("id"), "kind": .text(kind), "status": status.map(Source.text) ?? .data("status")]
    }

    /// Keyed, but the key names the attempt itself: its own handler answers a repeat.
    private static let ownReplay: Set<String> = [
        "createCheckinAttempt",
        // The original database operation keeps and returns its exact v4 receipt after rechecking authority.
        "postAttendanceShiftsIdTemplate",
        // One calculation per key: the handler answers a repeat by reading the run.
        "postPayrollRunsIdCalculate",
        // Likewise: a repeated key only reads the run, so a newer review is never undone.
        "postPayrollRunsIdReopen",
        // Safe to run again: the handler sees that the location already arrived.
        "postAttendanceCorrectionsIdLocation",
        // A repeated key returns the original saved per-person pay-item receipt.
        "postPayrollRunsIdPeopleEmployeeIdPayitems",
        "patchPayrollRunsIdPeopleEmployeeIdPayitemsItemId",
        "postPayrollRunsIdPeopleEmployeeIdPayitemsItemIdRemove",
    ]

    /// The server remembers a success whole and frees the key after a refusal.
    private static let whole: Set<String> = [
        "postLeaveTeamRequests", "postLeaveRequestsIdUnapprove", "postAccessrequestsIdDecision",
        "postHiringCandidatesIdNotes", "postHiringRolesIdApplications",
        "postPeople", "patchPeopleIdDetails", "postPeopleIdSigninReset", "postPeopleIdSigninRemove",
        "postProjectsIdMembers", "deleteProjectsIdMembersMemberId",
        "postHiringCandidates", "postHiringCandidatesIdCv", "postPayslipsQuestionsIdAnswer",
    ]

    /// One entry for every other operation the contract gives a key, holding only the fields the server's
    /// allow-list lets through. An empty entry means it keeps just the status code.
    private static let stored: [String: [String: Source]] = [
        "createAccessRequest": idStatus("pending"),
        "deleteOwnAccount": ["status": .text("deleted")],
        "signOutAllOtherSessions": [:],
        "updateOwnProfile": [:],
        "markNotificationsRead": [:],
        "registerPushToken": ["status": .text("registered")],
        "postApprovalsAttendanceIdDecision": ["id": .data("id"), "kind": .data("kind"), "status": .data("status")],
        "postApprovalsLeaveIdDecision": ["id": .data("id"), "kind": .data("kind"), "status": .data("status")],
        "createAttendanceCorrection": idStatus,
        "postAttendanceShiftsIdAssignment": ["shiftId": .data("shiftId")],
        "postAttendanceWorkingdays": ["week": .data("week")],
        "decideAttendanceCorrection": idStatus,
        "createAttendancePlace": ["id": .data("id"), "status": .text("active")],
        "createLeaveRequest": idStatus("pending"),
        "postLeaveRequestsIdQuestion": idStatus("more_info"),
        "postLeaveRequestsIdReply": idStatus,
        "postAttendanceCorrectionsIdQuestion": idStatus("open"),
        "cancelLeaveRequest": idStatus("cancelled"),
        "decideLeaveRequest": idStatus,
        "createHrPayrollRun": idStatus("draft"),
        "performHrPayrollRunAction": idStatus,
        "updateHrPayrollSettings": idStatus("updated"),
        "updatePersonRecord": idStatus("updated"),
        "registerDocument": ["id": .data("id"), "recordId": .data("employeeId"), "status": .text("registered")],
        "signUpload": ["storagePath": .data("storagePath"), "bucket": .data("bucket")],
        "updateCompanySettings": idStatus,
        "cancelDinaRun": [:],
        "createDinaMemory": id,
        "actOnDinaAutomation": ["id": .data("id"), "state": .data("state")],
        "patchHiringCandidatesId": id,
        "postHiringCandidatesIdArchive": id,
        "postHiringCandidatesIdRestore": id,
        "postHiringApplicationsIdScorecards": id,
        "createHiringRole": hiring("hiring_role"),
        "updateHiringRole": hiring("hiring_role"),
        "archiveHiringRole": hiring("hiring_role", status: "archived"),
        "transitionHiringCandidateStage": [
            "id": .data("applicationId"), "recordId": .data("candidateId"), "kind": .text("hiring_stage"),
            "state": .data("toStage"),
        ],
        "createHiringInterview": hiring("hiring_interview")
            .merging(["recordId": .data("applicationId")]) { first, _ in first },
        "updateHiringInterview": hiring("hiring_interview"),
        "createHiringLink": hiring("hiring_link").merging(["recordId": .data("roleId")]) { first, _ in first },
        "createTask": id,
        "updateTask": ["id": .data("id"), "state": .taskState],
        "deleteTask": deleted,
        "createCalendarEvent": id,
        "updateCalendarEvent": idStatus,
        "deleteCalendarEvent": deleted,
        "createProject": id,
        "updateProject": idStatus,
        "createAsset": id,
        "updateAsset": idStatus,
        "createSupportTicket": id,
        "postSupportTicketsIdReplies": id,
        "postPayslipsMeIdProblem": ["requestId": .data("requestId")],
        "postRequestsDetails": id,
        "postRequestsDetailsIdCancel": id,
        "postRequestsDetailsIdDecision": id,
        "postRequestsServices": id,
        "postRequestsServicesIdCancel": id,
        "postRequestsServicesIdDecision": id,
    ]

    /// The keyed operations, so a test can hold them against the contract.
    static var operations: Set<String> {
        ownReplay.union(whole).union(stored.keys)
    }
}
#endif
