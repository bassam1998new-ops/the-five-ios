import CoreAuth
@testable import CoreNetwork
import Foundation
import Testing

@Suite("Membership is verified before a space is considered")
struct MembershipGenerationTests {
    /// Use the generated response decoder, not a preconstructed Swift permission object.
    private func read(
        generation: String?, actor: String = "user", org: String = "org", employee: String = "null"
    ) throws -> SessionAuthority? {
        let member = generation.map { #""membership_generation":\#($0),"# } ?? ""
        // Supply an independently valid projection so these tests isolate the authority field.
        let own = employee == "null" ? #"{"kind":"limited"}"# : #"{"kind":"linked","employee_id":\#(employee)}"#
        let fixtureEmail = PreviewPerson.employee.email
        let wire = #"""
        {"user_id":"user","email":"\#(fixtureEmail)","session_id":"session","aal":"aal1",
         "org_id":"org","org_name":"Sample","lifecycle":"active","person_id":"person",
         "hr_spaces":{"management_home":true,"employee_space":\#(own)},"authority":{
          \#(member)"phase":"enforced","revision":1,"role":"hr","title":null,
          "actor_id":"\#(actor)","org_id":"\#(org)","employee_id":\#(employee),"base_sections":["home"],
          "effective_sections":["home"],"section_scopes":{"home":"mine"},"team_scope_denials":[],"live_bundles":[]}}
        """#
        let session = try JSONDecoder().decode(
            Components.Schemas.SessionResponse.dataPayload.self, from: Data(wire.utf8)
        )
        return SessionAuthorityProjection.authority(session)
    }

    @Test(arguments: ["null", "-1", "1.5", "true", #""1""#, "9007199254740992"])
    func malformedMembershipIsRefused(_ rawJSON: String) throws {
        #expect(try read(generation: rawJSON) == nil)
    }

    @Test func missingMembershipIsNotTheFirstMembership() throws {
        #expect(try read(generation: nil) == nil)
    }

    @Test(arguments: ["0", "1", "9007199254740991"])
    func presentValidMembershipAllowsProjectionButDoesNotCreateAnEmployeeLink(_ rawJSON: String) throws {
        let value = try #require(try read(generation: rawJSON))
        #expect(value.employeeID == nil)
        #expect(value.hrSpaces == HRSpaceAdmission(managementHome: true, employee: .limited))
        let generation = try #require(Int(rawJSON))
        #expect(value.membershipGeneration == generation)
    }

    @Test func validMembershipDoesNotOverrideActorOrganizationOrEmployeeIdentity() throws {
        let employee = UUID()
        #expect(try read(generation: "1", actor: "other") == nil)
        #expect(try read(generation: "1", org: "other") == nil)
        #expect(try read(generation: "1", employee: #""not-an-id""#) == nil)
        #expect(try read(generation: "1", employee: #""\#(employee.uuidString)""#)?.employeeID == employee)
    }
}
