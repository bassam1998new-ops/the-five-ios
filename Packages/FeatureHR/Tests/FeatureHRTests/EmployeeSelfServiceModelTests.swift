import CoreAuth
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
struct EmployeeSelfServiceModelTests {
    @Test func unknownDeniedAndUnlinkedNeverReadPersonalDomains() async {
        let scope = makeScope()
        let api = SelfServiceModelFixture()
        let model = EmployeeSelfServiceModel(api: api, authorization: SelfServiceModelAuthorization(scope))
        model.setAccess(scope: scope)
        await model.loadAttendance(month: "2026-12")
        await model.loadPayslips(year: "2026")
        await model.loadDocuments()
        #expect(model.attendance == .unavailable)
        #expect(model.payslips == .unavailable)
        #expect(model.documents == .unavailable)
        model.setAccess(scope: scope, ownEmployeeID: UUID(), grants: .init(
            attendance: .denied, payslips: .denied, documents: .denied, profile: .denied
        ))
        await model.loadAttendance(month: "2026-12")
        await model.loadPayslips(year: "2026")
        await model.loadDocuments()
        await model.loadProfile()
        #expect(model.attendance == .denied)
        #expect(model.payslips == .denied)
        #expect(model.documents == .denied)
        #expect(model.profile == .denied)
        model.setAccess(scope: scope, grants: grants)
        await model.loadAttendance(month: "2026-12")
        await model.loadPayslips(year: "2026")
        await model.loadDocuments()
        await model.loadProfile()
        #expect(await api.callCount() == 0)
    }

    @Test func limitedWorkspaceCanReadOnlyAccountAndClearsPersonalData() async {
        let scope = makeScope()
        let api = SelfServiceModelFixture()
        let model = EmployeeSelfServiceModel(api: api, authorization: SelfServiceModelAuthorization(scope))
        model.setAccess(scope: scope, ownEmployeeID: UUID(), grants: grants)
        await model.loadProfile()
        guard case let .content(linked) = model.profile else {
            Issue.record("Expected linked synthetic profile")
            return
        }
        #expect(linked.employmentDetails != nil)
        model.setAccess(scope: scope, grants: .init(
            attendance: .unknown, payslips: .unknown, documents: .unknown, profile: .accountOnly
        ))
        #expect(model.profile == .idle)
        await model.loadProfile()
        guard case let .content(account) = model.profile else {
            Issue.record("Expected account-only synthetic profile")
            return
        }
        #expect(account.employmentDetails == nil)
        await model.loadAttendance(month: "2026-12")
        await model.loadPayslips(year: "2026")
        await model.loadDocuments()
        #expect(await api.callCount() == 2)
    }

    @Test func attendanceDetailRequiresReceivedDayAndExactResponse() async {
        let scope = makeScope()
        let employee = UUID()
        let api = SelfServiceModelFixture()
        let model = EmployeeSelfServiceModel(api: api, authorization: SelfServiceModelAuthorization(scope))
        model.setAccess(scope: scope, ownEmployeeID: employee, grants: grants)
        await model.loadAttendanceDay(date: "2026-12-25")
        #expect(await api.callCount() == 0)
        await model.loadAttendance(month: "2026-12")
        guard case let .content(window) = model.attendance else {
            Issue.record("Expected authorized fixture day")
            return
        }
        #expect(window.subject.employeeID == employee)
        #expect(window.days.first?.workedMinutes == .verified(0))
        await model.loadAttendanceDay(date: "2026-12-25")
        #expect(await api.callCount() == 1)
        await model.loadAttendanceDay(date: "2026-12-24")
        guard case let .content(detail) = model.attendanceDay else {
            Issue.record("Expected exact selected day")
            return
        }
        #expect(detail.day.date == "2026-12-24")
        await api.setWrongDetail()
        await model.loadAttendanceDay(date: "2026-12-24")
        #expect(model.attendanceDay == .unavailable)
    }

    @Test func payslipsRejectUnpublishedRowsAndWrongRun() async {
        let scope = makeScope()
        let api = SelfServiceModelFixture()
        let model = EmployeeSelfServiceModel(api: api, authorization: SelfServiceModelAuthorization(scope))
        model.setAccess(scope: scope, ownEmployeeID: UUID(), grants: grants)
        await api.setUnpublished()
        await model.loadPayslips(year: "2026")
        #expect(model.payslips == .unavailable)
        await api.setPublished()
        await model.loadPayslips(year: "2026")
        guard case let .content(window) = model.payslips, let selected = window.items.first else {
            Issue.record("Expected published fixture row")
            return
        }
        await model.loadPayslipDetail(id: UUID())
        #expect(await api.callCount() == 2)
        await model.loadPayslipDetail(id: selected.id)
        guard case let .content(detail) = model.payslipDetail else {
            Issue.record("Expected exact selected payslip")
            return
        }
        #expect(detail.summary.id == selected.id)
        await api.setWrongDetail()
        await model.loadPayslipDetail(id: selected.id)
        #expect(model.payslipDetail == .unavailable)
    }

    @Test func documentsRequireExactOwnMetadataAndVerifiedCompleteness() async {
        let scope = makeScope()
        let api = SelfServiceModelFixture()
        let model = EmployeeSelfServiceModel(api: api, authorization: SelfServiceModelAuthorization(scope))
        model.setAccess(scope: scope, ownEmployeeID: UUID(), grants: grants)
        await api.setDocumentMode(.foreign)
        await model.loadDocuments()
        #expect(model.documents == .unavailable)
        await api.setDocumentMode(.limitedEmpty)
        await model.loadDocuments()
        #expect(model.documents == .unavailable)
        await api.setDocumentMode(.completeEmpty)
        await model.loadDocuments()
        #expect(model.documents == .empty)
        await api.setDocumentMode(.valid)
        await model.loadDocuments()
        guard case let .content(window) = model.documents, let item = window.items.first else {
            Issue.record("Expected exact document metadata")
            return
        }
        #expect(model.document(id: item.id) == item)
        #expect(model.document(id: UUID()) == nil)
        model.retire()
        #expect(model.document(id: item.id) == nil)
        #expect(model.documents == .idle)
    }

    @Test func authorityRefusalRetiresAllOldResults() async {
        let scope = makeScope()
        let auth = SelfServiceModelAuthorization(scope)
        let api = SelfServiceModelFixture()
        let model = EmployeeSelfServiceModel(api: api, authorization: auth)
        model.setAccess(scope: scope, ownEmployeeID: UUID(), grants: grants)
        await model.loadProfile()
        await model.loadDocuments()
        await api.setDocumentMode(.denied)
        await model.loadDocuments()
        #expect(model.profile == .idle)
        #expect(model.documents == .denied)
        await model.loadAttendance(month: "2026-12")
        #expect(await api.callCount() == 3)
        #expect(model.attendance == .unavailable)
    }

    @Test func lateResponseCannotReplaceNewAccount() async {
        let scope = makeScope()
        let auth = SelfServiceModelAuthorization(scope)
        let api = SelfServiceModelFixture()
        let model = EmployeeSelfServiceModel(api: api, authorization: auth)
        model.setAccess(scope: scope, ownEmployeeID: UUID(), grants: grants)
        await api.deferProfile()
        let read = Task { await model.loadProfile() }
        await api.waitForProfile()
        let next = makeScope()
        await auth.replace(next)
        model.setAccess(scope: next, grants: .unknown)
        await api.finishProfile(scope)
        await read.value
        #expect(model.profile == .idle)
    }

    private var grants: EmployeeSelfServiceGrants {
        .init(attendance: .granted, payslips: .granted, documents: .granted, profile: .employeeDetails)
    }

    private func makeScope() -> SessionScope {
        SessionScope(
            userID: "sample-user", sessionID: "sample-session", organizationID: "sample-org",
            personID: "sample-person", generation: UUID()
        )
    }
}

private actor SelfServiceModelAuthorization: SessionAuthorizationProviding {
    private var scope: SessionScope?

    init(_ scope: SessionScope) {
        self.scope = scope
    }

    func replace(_ value: SessionScope?) {
        scope = value
    }

    func isCurrent(_ value: SessionScope) async -> Bool {
        value == scope
    }

    func authorizedCredential(for scope: SessionScope) async throws -> SessionCredential {
        throw SessionError.signedOut
    }

    func refreshCredential(after rejected: SessionCredential) async throws -> SessionCredential {
        throw SessionError.signedOut
    }

    func rejectCredential(_ rejected: SessionCredential) async {
        if rejected.scope == scope {
            scope = nil
        }
    }
}

private actor SelfServiceModelFixture: EmployeeSelfServiceAPIProviding {
    enum DocumentMode: Equatable, Sendable { case valid, foreign, limitedEmpty, completeEmpty, denied }

    private var calls = 0
    private var wrongDetail = false
    private var published = true
    private var documentMode = DocumentMode.valid
    private var shouldDeferProfile = false
    private var pendingProfile: CheckedContinuation<EmployeeReadResult<OwnSelfProfile>, Never>?
    private var profileWaiter: CheckedContinuation<Void, Never>?
    private let slipID = UUID()
    private let runID = UUID()
    private let documentID = UUID()

    func callCount() -> Int {
        calls
    }

    func setWrongDetail() {
        wrongDetail = true
    }

    func setUnpublished() {
        published = false
    }

    func setPublished() {
        published = true
    }

    func setDocumentMode(_ mode: DocumentMode) {
        documentMode = mode
    }

    func deferProfile() {
        shouldDeferProfile = true
    }

    func waitForProfile() async {
        if pendingProfile != nil {
            return
        }
        await withCheckedContinuation { profileWaiter = $0 }
    }

    func finishProfile(_ scope: SessionScope) {
        pendingProfile?.resume(returning: .success(profileValue(scope, includeEmployeeDetails: true)))
        pendingProfile = nil
    }

    func profile(scope: SessionScope, includeEmployeeDetails: Bool) async -> EmployeeReadResult<OwnSelfProfile> {
        calls += 1
        if shouldDeferProfile {
            return await withCheckedContinuation {
                pendingProfile = $0
                profileWaiter?.resume()
                profileWaiter = nil
            }
        }
        return .success(profileValue(scope, includeEmployeeDetails: includeEmployeeDetails))
    }

    func attendanceMonth(subject: OwnEmployeeSubject, month: String) async -> EmployeeReadResult<OwnAttendanceMonth> {
        calls += 1
        return .success(OwnAttendanceMonth(
            subject: subject, month: month, summary: nil, days: [day("2026-12-24")], coverage: .limited
        ))
    }

    func attendanceDay(subject: OwnEmployeeSubject, date: String) async -> EmployeeReadResult<OwnAttendanceDayDetail> {
        calls += 1
        return .success(OwnAttendanceDayDetail(
            subject: subject, day: day(wrongDetail ? "2026-12-25" : date), events: [],
            correctionPending: false, coverage: .limited
        ))
    }

    func payslips(subject: OwnEmployeeSubject, year: String) async -> EmployeeReadResult<OwnPayslipWindow> {
        calls += 1
        return .success(OwnPayslipWindow(
            subject: subject, year: year, items: [slip(run: runID)], coverage: .limited
        ))
    }

    func payslipDetail(subject: OwnEmployeeSubject, id: UUID) async -> EmployeeReadResult<OwnPayslipDetail> {
        calls += 1
        return .success(OwnPayslipDetail(
            subject: subject, summary: slip(run: wrongDetail ? UUID() : runID),
            earnings: [], deductions: [], note: nil, coverage: .limited
        ))
    }

    func documents(subject: OwnEmployeeSubject) async -> EmployeeReadResult<OwnDocumentWindow> {
        calls += 1
        if documentMode == .denied {
            return .denied
        }
        let item = OwnDocumentValue(
            id: documentID, employeeID: documentMode == .foreign ? UUID() : subject.employeeID,
            title: "Sample document", category: "Sample category",
            issuedAt: nil, expiresAt: nil, createdAt: nil
        )
        let empty = documentMode == .limitedEmpty || documentMode == .completeEmpty
        return .success(OwnDocumentWindow(
            subject: subject, items: empty ? [] : [item],
            coverage: documentMode == .completeEmpty ? .complete : .limited
        ))
    }

    private func profileValue(_ scope: SessionScope, includeEmployeeDetails: Bool) -> OwnSelfProfile {
        OwnSelfProfile(
            scope: scope, name: "Sample person", email: nil, roleLabel: nil,
            employmentDetails: includeEmployeeDetails ? OwnEmploymentDetails(
                phone: nil, jobTitle: nil, department: "Sample department", emergencyName: nil, emergencyPhone: nil
            ) : nil
        )
    }

    private func day(_ date: String) -> OwnAttendanceDayValue {
        OwnAttendanceDayValue(
            date: date, status: "present", checkInAt: nil, checkOutAt: nil, workedMinutes: .verified(0), placeName: nil
        )
    }

    private func slip(run: UUID) -> OwnPayslipSummary {
        OwnPayslipSummary(
            id: slipID, runID: run, period: "2026-12", currency: "EGP", status: "paid", issuedAt: nil,
            gross: .verified(1200), deductions: .verified(0), net: .verified(1200), hasPdf: false,
            publication: published ? .verifiedPublished : .unverified
        )
    }
}
