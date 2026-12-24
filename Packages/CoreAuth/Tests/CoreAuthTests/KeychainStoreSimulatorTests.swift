#if os(iOS) && targetEnvironment(simulator)
@testable import CoreAuth
import Foundation
import Testing

struct KeychainStoreSimulatorTests {
    @Test func isolatedRefreshCredentialRoundTripsAndClears() throws {
        let store = KeychainRefreshCredentialStore(service: "space.thefive.fixture.\(UUID().uuidString)")
        defer { try? store.clear() }
        try store.clear()
        let empty = try store.read()
        #expect(empty == nil)
        try store.write("fixture-refresh-first")
        let first = try store.read()
        #expect(first == "fixture-refresh-first")
        try store.write("fixture-refresh-rotated")
        let updated = try store.read()
        #expect(updated == "fixture-refresh-rotated")
        try store.clear()
        let removed = try store.read()
        #expect(removed == nil)
    }
}
#endif
