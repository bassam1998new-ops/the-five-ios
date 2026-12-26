import CoreAuth
@testable import CoreNetwork
import Foundation
import Testing

@Suite("Exact session navigation projection")
struct HRSpaceProjectionTests {
    private let employeeID = "00000000-0000-4000-8000-000000000201"
    private let otherID = "00000000-0000-4000-8000-000000000202"

    private func projection(_ kind: String, id: String? = nil, management: Bool = true) -> [String: Any] {
        var employee: [String: Any] = ["kind": kind]
        if let id {
            employee["employee_id"] = id
        }
        return ["management_home": management, "employee_space": employee]
    }

    private func response(
        _ spaces: [String: Any]?, employeeID: String? = nil, changed: [String: Any] = [:]
    ) throws -> Components.Schemas.SessionResponse.dataPayload {
        var record: [String: Any] = [
            "actor_id": "fixture-actor", "org_id": "fixture-org", "phase": "enforced",
            "revision": 2, "membership_generation": 8,
            "effective_sections": ["home", "people"], "section_scopes": ["home": "mine", "people": "team"],
            "employee_id": employeeID.map { $0 as Any } ?? NSNull(),
        ]
        record.merge(changed) { _, replacement in replacement }
        var data: [String: Any] = [
            "user_id": "fixture-actor", "email": "fixture@example.invalid", "session_id": "fixture-session",
            "aal": "aal2", "org_id": "fixture-org", "org_name": "Sample Company", "lifecycle": "active",
            "person_id": "fixture-person", "authority": record,
        ]
        if let spaces {
            data["hr_spaces"] = spaces
        }
        let envelope: [String: Any] = [
            "ok": true, "data": data, "meta": ["requestId": "fixture-request", "serverTime": "2030-01-01T00:00:00Z"],
        ]
        return try JSONDecoder().decode(
            Components.Schemas.SessionResponse.self, from: JSONSerialization.data(withJSONObject: envelope)
        ).data
    }

    @Test func theGrantedLinkedIDMatchesTheRecordAndTheExactHomeFlag() throws {
        let id = try #require(UUID(uuidString: employeeID))
        let record = try #require(SessionAuthorityProjection.authority(
            response(projection("linked", id: employeeID, management: false), employeeID: employeeID)
        ))
        #expect(record.hrSpaces == HRSpaceAdmission(managementHome: false, employee: .linked(id)))
        #expect(record.employeeID == id && record.membershipGeneration == 8 && record.revision == 2)
        #expect(record.reaches["people"] == .team)
    }

    @Test func aLegacySessionAndInconsistentIdentitiesAreUnverified() throws {
        #expect(try SessionAuthorityProjection.authority(response(nil, employeeID: employeeID)) == nil)
        #expect(try SessionAuthorityProjection.authority(
            response(projection("linked", id: otherID), employeeID: employeeID)
        ) == nil)
        #expect(try SessionAuthorityProjection.authority(response(projection("linked", id: employeeID))) == nil)
        #expect(try SessionAuthorityProjection.authority(
            response(projection("limited"), employeeID: employeeID)
        ) == nil)
        #expect(try SessionAuthorityProjection.authority(
            response(projection("linked", id: "bad-id"), employeeID: employeeID)
        ) == nil)
    }

    @Test func malformedGeneratedProjectionCannotBeDecoded() {
        let bad: [[String: Any]] = [
            projection("linked"),
            projection("limited", id: employeeID),
            projection("none", id: employeeID),
            projection("unknown"),
            ["employee_space": ["kind": "none"]],
            ["management_home": "true", "employee_space": ["kind": "none"]],
            ["management_home": true, "employee_space": ["kind": "none"], "granted": true],
        ]
        for item in bad {
            #expect(throws: DecodingError.self) { try response(item) }
        }
    }

    @Test func confirmedNoneDiscardsEvenAWellFormedStaleLink() throws {
        let record = try #require(SessionAuthorityProjection.authority(
            response(projection("none"), employeeID: employeeID)
        ))
        #expect(record.hrSpaces == HRSpaceAdmission(managementHome: true, employee: .none))
        #expect(record.employeeID == nil)
        let limited = try #require(SessionAuthorityProjection.authority(response(projection("limited"))))
        #expect(limited.hrSpaces == HRSpaceAdmission(managementHome: true, employee: .limited))
        #expect(limited.employeeID == nil)
    }

    @Test func actorOrganizationRevisionAndMembershipMustMatchCurrentRecord() throws {
        let spaces = projection("limited")
        let invalidRecords: [[String: Any]] = [
            ["actor_id": "wrong-actor"], ["org_id": "wrong-org"], ["phase": "legacy"],
            ["membership_generation": -1], ["membership_generation": 9_007_199_254_740_992],
            ["membership_generation": "1"], ["revision": -1], ["revision": 9_007_199_254_740_992],
            ["section_scopes": ["people": "unknown"]],
        ]
        for changed in invalidRecords {
            #expect(try SessionAuthorityProjection.authority(response(spaces, changed: changed)) == nil)
        }
    }

    @Test func anExplicitHomeOrMeRefusalCannotBeOverruledByAContradictoryProjection() throws {
        #expect(try SessionAuthorityProjection.authority(response(
            projection("limited"), changed: ["section_scopes": ["home": "none"]]
        )) == nil)
        #expect(try SessionAuthorityProjection.authority(response(
            projection("limited"), changed: ["section_scopes": ["me": "none"]]
        )) == nil)
        // The real server may deny Management Home whilst admitting independently verified Employee access.
        let linked = try #require(SessionAuthorityProjection.authority(response(
            projection("linked", id: employeeID, management: false), employeeID: employeeID,
            changed: ["section_scopes": ["home": "none"]]
        )))
        #expect(linked.employeeID != nil && linked.hrSpaces?.managementHome == false)
    }
}
