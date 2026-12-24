#if DEBUG
import CoreAuth
import CoreObservability
import Foundation
import HTTPTypes
import OpenAPIRuntime

/// In-process review transport for the agreed synthetic account cases only.
/// Does not issue authority, construct sessions, admit routes or create grants.
public enum EmployeeSelfServiceReviewFixture {
    public static func makeAPI(
        scope: SessionScope, ownEmployeeID: UUID?, authorization: any SessionAuthorizationProviding
    ) -> (any EmployeeSelfServiceAPIProviding)? {
        guard let account = Account(scope: scope), account.employeeID == ownEmployeeID else { return nil }
        let binding = GeneratedEmployeeSelfServiceFixtureAPI.Binding(scope: scope, employeeID: ownEmployeeID)
        return GeneratedEmployeeSelfServiceFixtureAPI(
            network: NetworkClient(observability: Observability()),
            authorization: authorization,
            transport: Transport(binding: binding, referenceDate: Date()),
            binding: binding
        )
    }

    private enum Account: String {
        case employee, linked, limited, work

        init?(scope: SessionScope) {
            let prefix = "sample-space-user-"
            guard scope.userID.hasPrefix(prefix),
                  let account = Self(rawValue: String(scope.userID.dropFirst(prefix.count))),
                  scope.sessionID == "sample-space-session-" + account.rawValue,
                  scope.organizationID == "sample-space-org-" + account.rawValue,
                  scope.personID == "sample-space-person-" + account.rawValue
            else { return nil }
            self = account
        }

        var employeeID: UUID? {
            switch self {
            case .employee: UUID(uuidString: "00000000-0000-4000-8000-000000000011")
            case .linked: UUID(uuidString: "00000000-0000-4000-8000-000000000012")
            case .limited, .work: nil
            }
        }
    }
}

private struct Transport: ClientTransport {
    let binding: GeneratedEmployeeSelfServiceFixtureAPI.Binding
    let referenceDate: Date
    private let slipID = "00000000-0000-4000-8000-000000000021"
    private let runID = "00000000-0000-4000-8000-000000000022"
    private let documentID = "00000000-0000-4000-8000-000000000023"

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        guard request.method == .get, body == nil, baseURL.host == "employee-self-service.example.invalid",
              let path = request.path, let url = URLComponents(string: baseURL.absoluteString + path),
              let data = payload(operationID: operationID, url: url)
        else { throw SessionError.forbidden }
        let response: [String: Any] = [
            "ok": true, "data": data,
            "meta": ["requestId": "sample-space-read", "serverTime": date + "T00:00:00Z"],
        ]
        let encoded = try JSONSerialization.data(withJSONObject: response)
        guard let json = String(bytes: encoded, encoding: .utf8) else { throw SessionError.unavailable }
        return (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(json))
    }

    private func payload(operationID: String, url: URLComponents) -> [String: Any]? {
        if operationID == "getOwnProfile" {
            return profile
        }
        guard let employee = binding.employeeID?.uuidString.lowercased() else { return nil }
        switch operationID {
        case "getAttendanceMe", "getAttendanceMeDay":
            return attendancePayload(operationID: operationID, url: url)
        case "listMyPayslips", "getMyPayslipDetail":
            return payslipPayload(operationID: operationID, url: url)
        case "listDocuments":
            guard query("employeeId", url: url) == employee else { return nil }
            return ["items": [document(employee)]]
        default:
            return nil
        }
    }

    private func attendancePayload(operationID: String, url: URLComponents) -> [String: Any]? {
        if operationID == "getAttendanceMe" {
            guard let month = query("month", url: url), EmployeeDateKey.isMonth(month) else { return nil }
            return attendance(month)
        }
        guard query("date", url: url) == date else { return nil }
        return attendanceDay
    }

    private func payslipPayload(operationID: String, url: URLComponents) -> [String: Any]? {
        if operationID == "listMyPayslips" {
            guard let year = query("year", url: url), EmployeeDateKey.isYear(year) else { return nil }
            return ["items": year == self.year ? [slip] : []]
        }
        guard url.path.split(separator: "/").last.map(String.init) == slipID else { return nil }
        return slipDetail
    }

    private func query(_ name: String, url: URLComponents) -> String? {
        let matches = (url.queryItems ?? []).filter { $0.name == name }
        return matches.count == 1 ? matches.first?.value : nil
    }

    private var year: String {
        String(date.prefix(4))
    }

    private var month: String {
        String(date.prefix(7))
    }

    private var date: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .gmt
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: referenceDate)
    }

    private var profile: [String: Any] {
        let linked = binding.employeeID != nil
        let null = NSNull()
        return [
            "userId": binding.scope.userID, "personId": binding.scope.personID, "orgId": binding.scope.organizationID,
            "fullName": linked ? "Sample employee" : "Sample account", "email": null, "phone": null,
            "emergencyContact": null, "locale": "en", "avatarUrl": null, "role": null,
            "jobTitle": linked ? "Sample specialist" as Any : null,
            "department": linked ? "Sample team" as Any : null,
        ]
    }

    private func attendance(_ selectedMonth: String) -> [String: Any] {
        let received = selectedMonth == month
        return [
            "month": selectedMonth,
            "summary": [
                "present": received ? 1 : 0,
                "late": 0,
                "absent": 0,
                "leave": 0,
                "totalMinutes": received ? 480 : 0,
            ],
            "days": received ? [dayRow] : [],
        ]
    }

    private var dayRow: [String: Any] {
        [
            "date": date, "status": "present",
            "checkInAt": date + "T07:30:00Z", "checkOutAt": date + "T15:30:00Z",
            "workedMinutes": 480, "placeName": "Sample office",
        ]
    }

    private var attendanceDay: [String: Any] {
        [
            "date": date, "status": "present",
            "checkInAt": date + "T07:30:00Z", "checkOutAt": date + "T15:30:00Z",
            "workedMinutes": 480, "correctionPending": false,
            "events": [
                event(id: "sample-in", kind: "check_in", time: "T07:30:00Z"),
                event(id: "sample-out", kind: "check_out", time: "T15:30:00Z"),
            ],
        ]
    }

    private func event(id: String, kind: String, time: String) -> [String: Any] {
        ["id": id, "kind": kind, "recordedAt": date + time, "source": NSNull(), "placeName": "Sample office"]
    }

    private var slip: [String: Any] {
        [
            "id": slipID, "runId": runID, "period": month, "currency": "EGP", "grossAmount": 1200,
            "deductionsAmount": 100, "netAmount": 1100, "status": "paid", "hasPdf": false,
            "issuedAt": date + "T00:00:00Z",
        ]
    }

    private var slipDetail: [String: Any] {
        var detail = slip
        detail["earnings"] = [["label": "Sample base pay", "kind": "earning", "amount": 1200]]
        detail["deductions"] = [["label": "Sample deduction", "kind": "deduction", "amount": 100]]
        detail["note"] = NSNull()
        return detail
    }

    private func document(_ employee: String) -> [String: Any] {
        [
            "id": documentID, "employeeId": employee, "title": "Sample employment document",
            "category": "Sample", "issuedAt": date, "expiresAt": NSNull(), "createdAt": date,
        ]
    }
}
#endif
