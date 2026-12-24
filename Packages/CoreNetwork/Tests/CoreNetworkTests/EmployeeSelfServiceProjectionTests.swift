import CoreAuth
@testable import CoreNetwork
import CoreObservability
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

struct EmployeeSelfServiceProjectionTests {
    @Test func heldProviderCannotReadAnyDomain() async throws {
        let subject = try sampleSubject()
        let api = HeldEmployeeSelfServiceAPI()
        #expect(await api.profile(scope: subject.scope, includeEmployeeDetails: true) == .unavailable)
        #expect(await api.attendanceMonth(subject: subject, month: "2026-12") == .unavailable)
        #expect(await api.attendanceDay(subject: subject, date: "2026-12-24") == .unavailable)
        #expect(await api.payslips(subject: subject, year: "2026") == .unavailable)
        #expect(await api.payslipDetail(subject: subject, id: subject.employeeID) == .unavailable)
        #expect(await api.documents(subject: subject) == .unavailable)
    }

    @Test func datesRequireGregorianDayAndActualInstant() {
        #expect(EmployeeDateKey.isDay("2024-02-29"))
        #expect(!EmployeeDateKey.isDay("2026-02-29"))
        #expect(!EmployeeDateKey.isDay("2026-2-03"))
        #expect(!EmployeeDateKey.isMonth("2026-13"))
        #expect(EmployeeDateKey.isYear("2026"))
        #expect(EmployeeDateKey.instant("2026-12-24T08:30:00+02:00") != nil)
        #expect(EmployeeDateKey.instant("2026-12-24T08:30:00") == nil)
    }

    #if DEBUG
    @Test func exactProfileEchoAndAccountOnlyProjection() throws {
        let subject = try sampleSubject()
        let payload = try decode(Components.Schemas.ProfileResponse.self, profile)
        let account = EmployeeSelfServiceProjection.profile(
            payload,
            scope: subject.scope,
            includeEmployeeDetails: false
        )
        guard case let .success(value) = account else {
            Issue.record("Expected verified sample account identity")
            return
        }
        #expect(value.name == "Sample employee")
        #expect(value.employmentDetails == nil)
        let full = EmployeeSelfServiceProjection.profile(payload, scope: subject.scope, includeEmployeeDetails: true)
        guard case let .success(linked) = full else {
            Issue.record("Expected independently admitted sample employment")
            return
        }
        #expect(linked.employmentDetails?.department == "Sample department")
        let foreign = SessionScope(
            userID: subject.scope.userID, sessionID: subject.scope.sessionID, organizationID: "sample-foreign-org",
            personID: subject.scope.personID, generation: subject.scope.generation
        )
        #expect(EmployeeSelfServiceProjection
            .profile(payload, scope: foreign, includeEmployeeDetails: true) == .unavailable)
    }

    @Test func attendanceDateAndLimitedCoverageNeverInventMinutes() throws {
        let subject = try sampleSubject()
        let payload = try decode(Components.Schemas.AttendanceMeResponse.self, attendance)
        let result = EmployeeSelfServiceProjection.attendanceMonth(payload, subject: subject, requestedMonth: "2026-12")
        guard case let .success(window) = result else {
            Issue.record("Expected synthetic month")
            return
        }
        #expect(window.coverage == .limited)
        #expect(window.summary?.absent == .verified(0))
        #expect(window.days.first?.workedMinutes == .unavailable)
        #expect(window.days.first?.checkInAt == nil)
        #expect(EmployeeSelfServiceProjection
            .attendanceMonth(payload, subject: subject, requestedMonth: "2026-11") == .unavailable)
    }

    @Test func rejectsUnknownOrDraftPayslipStatusAndForeignDetailID() throws {
        let subject = try sampleSubject()
        let published = try decode(Components.Schemas.PayslipsMeResponse.self, payslips)
        let response = EmployeeSelfServiceProjection.payslips(published, subject: subject, requestedYear: "2026")
        guard case let .success(window) = response else {
            Issue.record("Expected synthetic visible payslip")
            return
        }
        #expect(window.items.count == 1)
        #expect(window.items.first?.deductions == .verified(0))
        #expect(window.items.first?.publication == .verifiedPublished)
        for status in ["draft", "unrecognized"] {
            let other = try decode(
                Components.Schemas.PayslipsMeResponse.self, payslips.replacingOccurrences(of: "paid", with: status)
            )
            #expect(EmployeeSelfServiceProjection
                .payslips(other, subject: subject, requestedYear: "2026") == .unavailable)
        }
        let row = try decode(Components.Schemas.PayslipDetailResponse.self, payslipDetail)
        #expect(EmployeeSelfServiceProjection.payslipDetail(row, subject: subject, requestedID: UUID()) == .unavailable)
        let selected = try #require(window.items.first?.id)
        let detail = EmployeeSelfServiceProjection.payslipDetail(row, subject: subject, requestedID: selected)
        guard case let .success(value) = detail else {
            Issue.record("Expected exact synthetic record")
            return
        }
        #expect(value.earnings.count == 1)
        #expect(value.summary.id == selected)
    }

    @Test func documentsRejectEntireForeignResponseAndRetainOnlyMetadata() throws {
        let subject = try sampleSubject()
        let payload = try decode(Components.Schemas.DocumentsListResponse.self, documents)
        let result = EmployeeSelfServiceProjection.documents(payload, subject: subject)
        guard case let .success(window) = result else {
            Issue.record("Expected exact synthetic document metadata")
            return
        }
        #expect(window.coverage == .limited)
        #expect(window.items.first?.employeeID == subject.employeeID)
        #expect(window.items.first?.expiresAt == nil)
        #expect(
            EmployeeSelfServiceProjection.documents(
                payload, subject: OwnEmployeeSubject(scope: subject.scope, employeeID: UUID())
            ) == .unavailable
        )
    }

    @Test func generatedFixtureTransportUsesExactOperationsAndNoScopeOverride() async throws {
        let subject = try sampleSubject()
        let transport = SelfServiceFixtureTransport(responses: [
            "getOwnProfile": profile, "getAttendanceMe": attendance, "getAttendanceMeDay": attendanceDay,
            "listMyPayslips": payslips, "getMyPayslipDetail": payslipDetail, "listDocuments": documents,
        ])
        let api = GeneratedEmployeeSelfServiceFixtureAPI(
            network: NetworkClient(observability: Observability()),
            authorization: SelfServiceFixtureAuthorization(scope: subject.scope),
            transport: transport
        )
        let selected = try #require(UUID(uuidString: slipID))
        guard case .success = await api.profile(scope: subject.scope, includeEmployeeDetails: false),
              case .success = await api.attendanceMonth(subject: subject, month: "2026-12"),
              case .success = await api.attendanceDay(subject: subject, date: "2026-12-24"),
              case .success = await api.payslips(subject: subject, year: "2026"),
              case .success = await api.payslipDetail(subject: subject, id: selected),
              case .success = await api.documents(subject: subject)
        else {
            Issue.record("Expected generated synthetic responses")
            return
        }
        let requests = await transport.requests()
        #expect(requests.map(\.id) == [
            "getOwnProfile", "getAttendanceMe", "getAttendanceMeDay", "listMyPayslips", "getMyPayslipDetail",
            "listDocuments",
        ])
        #expect(requests.allSatisfy { $0.host == "employee-self-service.example.invalid" && !$0.hasScopeOverride })
        #expect(requests[1].path.contains("month=2026-12"))
        #expect(requests[2].path.contains("date=2026-12-24"))
        #expect(requests[3].path.contains("year=2026"))
        #expect(requests[4].path.hasSuffix(slipID))
        #expect(requests[5].path.contains("employeeId=" + subject.employeeID.uuidString.lowercased()))
        let nonsynthetic = SessionScope(
            userID: "not-sample", sessionID: subject.scope.sessionID, organizationID: subject.scope.organizationID,
            personID: subject.scope.personID, generation: UUID()
        )
        #expect(await api.profile(scope: nonsynthetic, includeEmployeeDetails: true) == .authenticationRequired)
        #expect(await transport.requests().count == 6)
    }

    private func decode<Value: Decodable>(_ type: Value.Type, _ value: String) throws -> Value {
        try JSONDecoder().decode(type, from: Data(value.utf8))
    }
    #endif

    private func sampleSubject() throws -> OwnEmployeeSubject {
        let scope = SessionScope(
            userID: "sample-user", sessionID: "sample-session", organizationID: "sample-org",
            personID: "sample-person", generation: UUID()
        )
        return try OwnEmployeeSubject(scope: scope, employeeID: #require(UUID(uuidString: employeeID)))
    }

    private let employeeID = "00000000-0000-4000-8000-000000000001"
    private let slipID = "00000000-0000-4000-8000-000000000002"
    private let profile = #"""
    {"ok":true,"data":{"userId":"sample-user","personId":"sample-person","orgId":"sample-org",
    "fullName":"Sample employee","email":"sample\u0040example.invalid","phone":"sample phone","emergencyContact":null,
    "locale":"en","avatarUrl":null,"role":"Sample label","jobTitle":"Sample job","department":"Sample department"},
    "meta":{"requestId":"sample-request","serverTime":"2026-12-24T00:00:00Z"}}
    """#
    private let attendance = #"""
    {"ok":true,"data":{"month":"2026-12","summary":{"present":1,"late":0,"absent":0,"leave":0,"totalMinutes":0},
    "days":[{"date":"2026-12-24","status":"present","checkInAt":null,"checkOutAt":null,
    "workedMinutes":null,"placeName":null}]},"meta":{"requestId":"sample-request","serverTime":"2026-12-24T00:00:00Z"}}
    """#
    private let attendanceDay = #"""
    {"ok":true,"data":{"date":"2026-12-24","status":"present","checkInAt":"2026-12-24T07:00:00Z",
    "checkOutAt":null,"workedMinutes":null,"events":[{"id":"sample-event","kind":"check_in",
    "recordedAt":"2026-12-24T07:00:00Z","source":null,"placeName":null}],"correctionPending":false},
    "meta":{"requestId":"sample-request","serverTime":"2026-12-24T00:00:00Z"}}
    """#
    private let payslips = #"""
    {"ok":true,"data":{"items":[{"id":"00000000-0000-4000-8000-000000000002",
    "runId":"00000000-0000-4000-8000-000000000003","period":"2026-12","currency":"EGP",
    "grossAmount":1200,"deductionsAmount":0,"netAmount":1200,"status":"paid","issuedAt":null,"hasPdf":false}]},
    "meta":{"requestId":"sample-request","serverTime":"2026-12-24T00:00:00Z"}}
    """#
    private let payslipDetail = #"""
    {"ok":true,"data":{"id":"00000000-0000-4000-8000-000000000002",
    "runId":"00000000-0000-4000-8000-000000000003","period":"2026-12","currency":"EGP",
    "grossAmount":1200,"deductionsAmount":0,"netAmount":1200,
    "earnings":[{"label":"Sample earnings","kind":"earning","amount":1200}],"deductions":[],
    "status":"paid","issuedAt":null,"hasPdf":false,"note":null},
    "meta":{"requestId":"sample-request","serverTime":"2026-12-24T00:00:00Z"}}
    """#
    private let documents = #"""
    {"ok":true,"data":{"items":[{"id":"00000000-0000-4000-8000-000000000004",
    "employeeId":"00000000-0000-4000-8000-000000000001","title":"Sample document","category":"Sample",
    "issuedAt":"2026-12-24","expiresAt":null,"createdAt":null}]},
    "meta":{"requestId":"sample-request","serverTime":"2026-12-24T00:00:00Z"}}
    """#
}

#if DEBUG
struct EmployeeSelfServiceReviewFixtureTests {
    @Test func reviewedFixtureBindsOnlyExactLinkedScopeAndOwnSubject() async throws {
        let scope = reviewScope("employee")
        let employeeID = try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000011"))
        let auth = SelfServiceFixtureAuthorization(scope: scope)
        let api = try #require(EmployeeSelfServiceReviewFixture.makeAPI(
            scope: scope, ownEmployeeID: employeeID, authorization: auth
        ))
        #expect(EmployeeSelfServiceReviewFixture
            .makeAPI(scope: scope, ownEmployeeID: UUID(), authorization: auth) == nil)
        let month = reviewMonth()
        let subject = OwnEmployeeSubject(scope: scope, employeeID: employeeID)
        let foreign = OwnEmployeeSubject(scope: scope, employeeID: UUID())
        #expect(await api.attendanceMonth(subject: foreign, month: month) == .unavailable)
        guard case let .success(attendance) = await api.attendanceMonth(subject: subject, month: month),
              let day = attendance.days.first
        else {
            Issue.record("Expected exact native review attendance")
            return
        }
        #expect(attendance.subject == subject)
        guard case .success = await api.attendanceDay(subject: subject, date: day.date),
              case let .success(payslips) = await api.payslips(subject: subject, year: String(month.prefix(4))),
              let selected = payslips.items.first,
              case .success = await api.payslipDetail(subject: subject, id: selected.id),
              case let .success(documents) = await api.documents(subject: subject),
              case let .success(profile) = await api.profile(scope: scope, includeEmployeeDetails: true)
        else {
            Issue.record("Expected generated review fixture read journeys")
            return
        }
        #expect(documents.items.first?.employeeID == employeeID)
        #expect(profile.employmentDetails != nil)
        let next = reviewScope("employee")
        #expect(await api.profile(scope: next, includeEmployeeDetails: true) == .authenticationRequired)
    }

    @Test func reviewFixtureUnlinkedAccountNeverReturnsPersonalData() async throws {
        for variant in ["limited", "work"] {
            let scope = reviewScope(variant)
            let auth = SelfServiceFixtureAuthorization(scope: scope)
            let api = try #require(EmployeeSelfServiceReviewFixture.makeAPI(
                scope: scope, ownEmployeeID: nil, authorization: auth
            ))
            let foreign = OwnEmployeeSubject(scope: scope, employeeID: UUID())
            #expect(await api.attendanceMonth(subject: foreign, month: reviewMonth()) == .unavailable)
            #expect(await api.payslips(subject: foreign, year: String(reviewMonth().prefix(4))) == .unavailable)
            #expect(await api.documents(subject: foreign) == .unavailable)
            #expect(await api.profile(scope: scope, includeEmployeeDetails: true) == .unavailable)
            guard case let .success(account) = await api.profile(scope: scope, includeEmployeeDetails: false) else {
                Issue.record("Expected exact account-only profile")
                return
            }
            #expect(account.employmentDetails == nil)
        }
        for variant in ["management", "denied", "unrecognized"] {
            let scope = reviewScope(variant)
            let auth = SelfServiceFixtureAuthorization(scope: scope)
            let denied = EmployeeSelfServiceReviewFixture.makeAPI(scope: scope, ownEmployeeID: nil, authorization: auth)
            #expect(denied == nil)
        }
    }

    private func reviewScope(_ variant: String) -> SessionScope {
        SessionScope(
            userID: "sample-space-user-" + variant, sessionID: "sample-space-session-" + variant,
            organizationID: "sample-space-org-" + variant, personID: "sample-space-person-" + variant,
            generation: UUID()
        )
    }

    private func reviewMonth() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .gmt
        formatter.dateFormat = "yyyy-MM"
        return formatter.string(from: Date())
    }
}
#endif

private actor SelfServiceFixtureAuthorization: SessionAuthorizationProviding {
    let scope: SessionScope
    let revision = UUID()

    init(scope: SessionScope) {
        self.scope = scope
    }

    func authorizedCredential(for scope: SessionScope) async throws -> SessionCredential {
        guard scope == self.scope else { throw SessionError.staleSession }
        return SessionCredential(scope: scope, accessToken: "synthetic", revision: revision)
    }

    func refreshCredential(after rejected: SessionCredential) async throws -> SessionCredential {
        throw SessionError.unavailable
    }

    func isCurrent(_ value: SessionScope) async -> Bool {
        value == scope
    }

    func rejectCredential(_ rejected: SessionCredential) async {}
}

private actor SelfServiceFixtureTransport: ClientTransport {
    struct Record: Sendable {
        let id: String
        let host: String?
        let path: String
        let hasScopeOverride: Bool
    }

    let responses: [String: String]
    private var records: [Record] = []

    init(responses: [String: String]) {
        self.responses = responses
    }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        records.append(Record(
            id: operationID, host: baseURL.host, path: request.path ?? "",
            hasScopeOverride: ["X-Workplace-Id", "X-Org-Id"].contains { alias in
                guard let field = HTTPField.Name(alias) else { return false }
                return request.headerFields[field] != nil
            }
        ))
        guard let response = responses[operationID] else {
            return (HTTPResponse(status: .notFound), nil)
        }
        return (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(response))
    }

    func requests() -> [Record] {
        records
    }
}
