import CoreAuth
@testable import CoreNetwork
import Foundation
import Testing

@Suite("Hiring adapter")
struct HiringAPITests {
    private func signedIn(_ person: PreviewPerson = .owner) async throws -> SignedIn {
        try await SignedIn(person, server: PreviewServer(enabling: ["hiring"]))
    }

    @Test func aLostCreateIsSentOnce() async throws {
        let setup = try await signedIn()
        var fields = HiringRoleFields()
        fields.title = "Sample Engineer"
        fields.salaryMin = Decimal(string: "12500.5")
        await setup.server.failNext("/hiring/roles", .answerLost)
        let lost = await setup.api.createHiringRole(setup.scope, fields)
        #expect(throws: APIProblem.self) { try lost.get() }
        let roles = try await setup.api.hiringRoles(setup.scope).get().roles
        let saved = roles.filter { $0.title == "Sample Engineer" }
        #expect(saved.map(\.salaryMin) == [Decimal(string: "12500.5")])
        #expect(await setup.server.requests.filter { $0 == "POST /v1/hiring/roles" }.count == 1)
        #expect(await setup.server.writeKeys.count == 1)
    }

    @Test func salaryIsOnlyWhatTheServerSends() async throws {
        let setup = try await signedIn()
        let open = try await setup.api.hiringCandidates(setup.scope).get().candidates
        #expect(open.contains { $0.expectedSalary == 20000 })
        await setup.server.setReach("payroll", "none", for: .owner)
        let hidden = try await setup.api.hiringCandidates(setup.scope).get().candidates
        #expect(hidden.allSatisfy { $0.currentSalary == nil && $0.expectedSalary == nil })
    }

    @Test func refusalsAndAMissingFeatureStayTyped() async throws {
        let lead = try await signedIn(.lead)
        let refused = await lead.api.hiringCandidates(lead.scope)
        #expect(throws: APIProblem(.denied, message: "Hiring authority required.")) { try refused.get() }
        let off = try await SignedIn(.owner)
        switch await off.api.hiringRoles(off.scope) {
        case .success: Issue.record("the real server does not offer hiring yet")
        case let .failure(problem): #expect(problem.kind == .notAvailable)
        }
    }

    @Test func aMalformedRowFailsInsteadOfGuessing() {
        var row = Components.Schemas.HiringLinksListResponse.dataPayload.linksPayloadPayload(
            id: UUID().uuidString, roleId: UUID().uuidString, label: "Sample", labelAr: "", channel: "Other",
            status: "active", isDefault: false, archivedAt: nil, createdAt: "yesterday", updatedAt: "yesterday"
        )
        #expect(throws: APIProblem.self) { try HiringLink(row) }
        row.createdAt = "2026-01-02T10:00:00Z"
        row.roleId = "not-an-id"
        #expect(throws: APIProblem.self) { try HiringLink(row) }
    }

    @Test func onlyASecureMeetingLinkOpens() {
        func link(_ text: String) -> URL? {
            HiringInterview.sample(place: text).meetingLink
        }
        #expect(link("https://meet.example.invalid/a") != nil)
        #expect(link("http://meet.example.invalid/a") == nil)
        #expect(link("javascript:alert(1)") == nil)
        #expect(link("Sample office") == nil)
    }
}

private extension HiringInterview {
    static func sample(place: String) -> HiringInterview {
        HiringInterview(
            id: UUID(), applicationID: nil, kind: .video, status: .scheduled, title: nil, roleTitle: nil,
            candidateName: nil, candidateEmail: nil, locationOrLink: place, startsAt: nil, endsAt: nil,
            isArchived: false, stamp: "synthetic-revision", canRecordOutcome: false, canReschedule: false,
            canCancel: false
        )
    }
}
