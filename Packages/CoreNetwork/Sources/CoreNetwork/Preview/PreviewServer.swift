#if DEBUG
import Foundation
import HTTPTypes
import OpenAPIRuntime

/// An in-process stand-in for the server, used by previews, UI tests and package tests.
///
/// The app runs its real network, session and feature code against it. Each area answers from its
/// own file; add one by writing a `PreviewHandler` and listing it in `handlers`. All data is invented.
public actor PreviewServer: ClientTransport {
    /// What goes wrong with the next matching request.
    public enum Fault: Sendable {
        case offline
        /// The change is saved, but the answer never arrives.
        case answerLost
        case refused(status: Int, code: String)
        /// Captures this fake response and delays only its return. Never available in Release.
        case held(PreviewResponseHold)
    }

    static let handlers: [PreviewHandler] = [
        // Storage links carry no account token, so they answer before the account checks.
        PreviewDocuments.storage,
        PreviewAccountArea.closedAccountGate,
        PreviewAccounts.handle,
        PreviewAccountArea.handle,
        PreviewNotifications.handle,
        // Before leave, which refuses the team list this one answers.
        PreviewApprovals.handle,
        PreviewTeamLeave.handle, PreviewLeave.handle,
        PreviewPayslips.handle,
        PreviewRequests.handle,
        // Before the older attendance answers, which share the path.
        PreviewAttendanceSetup.handle,
        PreviewAttendance.handle,
        PreviewDocuments.handle,
        PreviewPeople.handle,
        PreviewAccessRequests.handle,
        PreviewSearch.handle,
        PreviewOversight.handle,
        PreviewReportCharts.handle,
        PreviewHiring.handle,
        PreviewTasks.handle,
        PreviewProjects.handle,
        PreviewCalendar.handle,
        PreviewAssets.handle,
        PreviewCompany.handle,
        PreviewHelp.handle,
        PreviewPayroll.handle,
        PreviewDina.handle,
        PreviewCheckin.handle,
    ]

    private struct PendingFault {
        let path: String
        let fault: Fault
        var skip: Int
    }

    private var state = PreviewState()
    private var faults: [PendingFault] = []
    private var replays = PreviewReplays()
    /// Method and path of every request, for tests.
    public private(set) var requests: [String] = []
    /// Idempotency key of every write, for tests.
    public private(set) var writeKeys: [String] = []

    /// `enabling` switches on features the real server still answers with `not_available`.
    /// Tests may pin only the paid-report clock; a normal preview uses the current Cairo month.
    public init(enabling features: Set<String> = [], maintenance: Bool = false, paidReportNow: Date? = nil) {
        state.features.formUnion(features)
        state.maintenance = maintenance
        state.paidReportNow = paidReportNow
    }

    /// Fails the next request whose path contains `path`, after letting `skipping` of them through.
    public func failNext(_ path: String, _ fault: Fault, skipping: Int = 0) {
        faults.append(PendingFault(path: path, fault: fault, skip: skipping))
    }

    /// Changes the published configuration of the in-process fake service, not account authority.
    public func setLaunchFeature(_ feature: String, enabled: Bool) {
        if enabled {
            state.features.insert(feature)
        } else {
            state.features.remove(feature)
        }
    }

    public func setLaunchMaintenance(_ enabled: Bool) {
        state.maintenance = enabled
    }

    /// Makes the server refuse to delete this person's account for the given reason.
    public func blockDeletion(_ reason: String, for person: PreviewPerson) {
        state.deletionBlocks[person] = reason
    }

    /// Simulates another device signing in after a confirmed sign-out-all operation.
    public func signInAnotherSampleDevice(for person: PreviewPerson) {
        PreviewAccountArea.signInAnotherDevice(person, &state)
    }

    /// A new synthetic launch configuration, without changing the signed-in account or its authority.
    public func setBillingEnabled(_ enabled: Bool) {
        if enabled {
            state.features.insert("billing")
        } else {
            state.features.remove("billing")
        }
    }

    /// What the sample check-in engine answers from now on.
    public func setCheckin(_ scenario: PreviewCheckinScenario) {
        state.checkin = scenario
    }

    /// A fresh sample iOS configuration and its check-in route agree on this test-only switch.
    public func setCheckinFeatureEnabled(_ enabled: Bool) {
        if enabled {
            state.features.insert("checkin")
        } else {
            state.features.remove("checkin")
        }
    }

    /// Changes the sample work schedule, so an earlier workday count is out of date.
    public func changeWorkSchedule() {
        state.tables["leaveSchedule", default: []].append(.null)
    }

    /// Invalidates a sample run after its original answer was lost.
    public func invalidatePayrollCalculation(_ id: UUID) {
        var rows = PreviewPayroll.runs(&state)
        guard let index = rows.firstIndex(where: { $0["id"].text == id.uuidString.lowercased() }) else { return }
        rows[index]["inputVersion"] = .number((rows[index]["inputVersion"].double ?? 0) + 1)
        rows[index]["calculationVersion"] = .null
        rows[index]["calculationState"] = "stale"
        rows[index]["calculatedAt"] = .null
        state.tables["payrollRuns"] = rows
    }

    /// Changes what the signed-in person may open, as an administrator would.
    public func setReach(_ section: String, _ reach: String, for person: PreviewPerson) {
        state.reachChanges[person, default: [:]][section] = reach
    }

    /// Simulates an older server or a session whose current link could not be verified.
    public func omitHRSpaces(_ omit: Bool, for person: PreviewPerson) {
        if omit {
            state.missingHRSpaces.insert(person)
        } else {
            state.missingHRSpaces.remove(person)
        }
    }

    /// The authority record still has the old link, but the server cannot verify the employee.
    public func retireEmployeeLink(for person: PreviewPerson) {
        state.staleEmployeeLinks.insert(person)
    }

    public func restoreEmployeeLink(for person: PreviewPerson) {
        state.staleEmployeeLinks.remove(person)
    }

    public func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let content = if let body {
            try await Data(collecting: body, upTo: 11 * 1024 * 1024)
        } else {
            Data()
        }
        let call = PreviewRequest(request, body: PreviewJSON(content), operationID: operationID)
        requests.append("\(call.method) \(call.path)")
        if let key = call.key {
            writeKeys.append(key)
        }
        let fault = nextFault(for: call.path)
        switch fault {
        case .offline: throw URLError(.notConnectedToInternet)
        case let .refused(status, code): return encoded(.refusal(status, code))
        case .answerLost:
            _ = reply(call)
            throw URLError(.networkConnectionLost)
        case let .held(hold):
            let (result, isStored) = reply(call)
            await hold.waitForRelease()
            return encoded(result, isStored: isStored)
        case nil:
            let (result, isStored) = reply(call)
            return encoded(result, isStored: isStored)
        }
    }

    private func nextFault(for path: String) -> Fault? {
        guard let index = faults.firstIndex(where: { path.contains($0.path) }) else { return nil }
        if faults[index].skip > 0 {
            faults[index].skip -= 1
            return nil
        }
        return faults.remove(at: index).fault
    }

    private func reply(_ call: PreviewRequest) -> (PreviewReply, Bool) {
        // A closed account is refused before any stored answer is looked at.
        if let refusal = PreviewAccountArea.closedAccountGate(call, &state) {
            return (refusal, false)
        }
        return replays.reply(to: call) { answer(call) }
    }

    private func answer(_ call: PreviewRequest) -> PreviewReply {
        for handler in Self.handlers {
            if let reply = handler(call, &state) {
                return reply
            }
        }
        return .refusal(501, "not_available", "This is not available in the app yet.")
    }

    private func encoded(_ reply: PreviewReply, isStored: Bool = false) -> (HTTPResponse, HTTPBody?) {
        let status: Int
        let payload: PreviewJSON
        switch reply {
        case let .file(bytes, type):
            return (
                HTTPResponse(status: .ok, headerFields: [.contentType: type]),
                HTTPBody(bytes)
            )
        case let .success(data), let .created(data):
            status = if case .created = reply {
                201
            } else {
                200
            }
            payload = [
                "ok": true, "data": data, "meta": ["requestId": "preview", "serverTime": .string(PreviewClock.now)],
            ]
        case let .failure(code, name, message):
            status = code
            payload = [
                "ok": false,
                "error": ["code": .string(name), "message": .string(message), "requestId": "preview"],
            ]
        }
        let data = (try? JSONSerialization.data(withJSONObject: payload.foundation)) ?? Data()
        var headers: HTTPFields = [.contentType: "application/json"]
        if isStored, let name = HTTPField.Name(APIProblem.replayedHeader) {
            headers[name] = "true"
        }
        return (HTTPResponse(status: .init(code: status), headerFields: headers), HTTPBody(data))
    }
}

/// Bounded synthetic transport synchronization; no request, account or response content is stored here.
public actor PreviewResponseHold {
    private var reached = false
    private var released = false

    public init() {}

    public func waitForArrival() async -> Bool {
        for _ in 0 ..< 200 {
            if reached {
                return true
            }
            try? await Task.sleep(for: .milliseconds(50))
            if Task.isCancelled {
                return false
            }
        }
        return false
    }

    public func release() {
        released = true
    }

    fileprivate func waitForRelease() async {
        reached = true
        for _ in 0 ..< 200 {
            if released || Task.isCancelled {
                return
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }
}

typealias PreviewHandler = @Sendable (PreviewRequest, inout PreviewState) -> PreviewReply?

enum PreviewReply: Sendable {
    case success(PreviewJSON)
    case created(PreviewJSON)
    /// Raw bytes, as a storage host answers.
    case file(Data, String)
    case failure(Int, String, String)

    static func refusal(_ status: Int, _ code: String, _ message: String = "The sample server refused this.") -> Self {
        .failure(status, code, message)
    }
}

struct PreviewRequest: Sendable {
    let method: String
    /// Without the query, for example `/v1/leave/requests`.
    let path: String
    let query: [String: String]
    let body: PreviewJSON
    let operationID: String
    let token: String?
    let key: String?

    init(_ request: HTTPRequest, body: PreviewJSON, operationID: String) {
        let parts = URLComponents(string: request.path ?? "")
        method = request.method.rawValue
        path = parts?.path ?? ""
        query = Dictionary((parts?.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { _, last in last }
        self.body = body
        self.operationID = operationID
        token = request.headerFields[.authorization].map { String($0.dropFirst("Bearer ".count)) }
        key = HTTPField.Name("Idempotency-Key").flatMap { request.headerFields[$0] }
    }

    /// The person whose token this is. A refused or missing token has none.
    var person: PreviewPerson? {
        token.flatMap { token in PreviewPerson.allCases.first { token.hasPrefix("access-\($0.rawValue)-") } }
    }

    /// Path pieces after `prefix`, or nil when the path does not start with it.
    func pieces(after prefix: String) -> [String]? {
        guard path == prefix || path.hasPrefix(prefix + "/") else { return nil }
        return path.dropFirst(prefix.count).split(separator: "/").map(String.init)
    }
}

/// Everything the preview server remembers. Areas keep their rows in `tables` under their own names.
struct PreviewState: Sendable {
    var features: Set<String> = ["leave", "payslips"]
    var checkin = PreviewCheckinScenario()
    var maintenance = false
    var paidReportNow: Date?
    var reachChanges: [PreviewPerson: [String: String]] = [:]
    var missingHRSpaces: Set<PreviewPerson> = []
    var staleEmployeeLinks: Set<PreviewPerson> = []
    var deletionBlocks: [PreviewPerson: String] = [:]
    var acceptedTerms: Set<PreviewPerson> = []
    var signIns = 0
    var tables: [String: [PreviewJSON]] = [:]

    mutating func rows(_ name: String, seed: () -> [PreviewJSON]) -> [PreviewJSON] {
        if let rows = tables[name] {
            return rows
        }
        let rows = seed()
        tables[name] = rows
        return rows
    }
}

enum PreviewClock {
    static var now: String {
        Date().formatted(.iso8601)
    }

    /// A calendar day `days` from today in the workspace time zone.
    static func day(_ days: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Africa/Cairo") ?? .gmt
        let date = calendar.date(byAdding: .day, value: days, to: Date()) ?? Date()
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func instant(_ days: Int) -> String {
        Date().addingTimeInterval(Double(days) * 86400).formatted(.iso8601)
    }

    static func id(_ number: Int) -> String {
        String(format: "00000000-0000-4000-8000-%012d", number)
    }
}
#endif
