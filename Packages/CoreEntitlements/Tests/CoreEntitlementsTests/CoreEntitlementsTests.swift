import CoreContracts
@testable import CoreEntitlements
import Testing

struct CoreEntitlementsTests {
    @Test func unknownCapabilityIsDenied() {
        let session = EntitlementSession()
        #expect(session.can("hr.leave.approve") == false)
    }

    @Test func productsAreUnlinkedByDefault() {
        let session = EntitlementSession()
        #expect(session.isLinked(.hr, with: .workplace) == false)
    }
}
