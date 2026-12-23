import Testing
@testable import CoreAuth

struct CoreAuthTests {
    @Test func sessionStartsSignedOut() async {
        let session = AuthSession()
        let signedIn = await session.isSignedIn()
        #expect(signedIn == false)
    }
}
