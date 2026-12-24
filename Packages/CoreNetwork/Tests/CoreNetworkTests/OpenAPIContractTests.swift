@testable import CoreNetwork
import Foundation
import Testing

struct OpenAPIContractTests {
    @Test func decodesHealthLiveResponse() throws {
        let decoded = try decode(Components.Schemas.HealthLiveResponse.self, fixture: "health-live")
        #expect(decoded.ok)
        #expect(decoded.data.status == .ok)
        #expect(decoded.meta.requestId == "req_health_live_1")
        #expect(decoded.meta.serverTime == "2026-12-23T12:00:00Z")
    }

    @Test func decodesPushNotificationTypeAndPayload() throws {
        let type = try JSONDecoder().decode(
            Components.Schemas.PushNotificationType.self,
            from: Data(#""leave""#.utf8)
        )
        #expect(type == .leave)

        let payload = try decode(Components.Schemas.PushDataPayload.self, fixture: "push-data-payload")
        #expect(payload.id == "push_1")
        #expect(payload._type == .permissions_updated)
    }

    @Test func decodesNullableMobileConfigFields() throws {
        let decoded = try decode(Components.Schemas.MobileConfigResponse.self, fixture: "mobile-config-nullables")
        #expect(decoded.ok)
        #expect(decoded.data.platform == .ios)
        #expect(decoded.data.maintenanceTitleEn == nil)
        #expect(decoded.data.maintenanceBodyAr == nil)
        #expect(decoded.data.featureFlags.additionalProperties.isEmpty)
    }
}

private func decode<T: Decodable>(_ type: T.Type, fixture: String) throws -> T {
    let url = try #require(
        Bundle.module.url(forResource: fixture, withExtension: "json", subdirectory: "Fixtures")
            ?? Bundle.module.url(forResource: fixture, withExtension: "json")
    )
    return try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
}
