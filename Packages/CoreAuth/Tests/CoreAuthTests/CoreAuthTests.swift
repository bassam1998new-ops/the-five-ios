@testable import CoreAuth
import Testing

struct CoreAuthTests {
    @Test func sessionStartsSignedOut() async {
        let session = AuthSession()
        let signedIn = await session.isSignedIn()
        #expect(signedIn == false)
    }
}
