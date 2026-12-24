import CoreContracts
@testable import CoreEntitlements
import Foundation
import Testing

let fixtureNow = Date(timeIntervalSince1970: 1000)
let fixtureHomeGrant = "fixture:home"
let fixtureLeaveGrant = "fixture:own-leave"
let fixtureWorkplaceGrant = "fixture:workplace-home"
let fixtureHome = AppRoute.destination(.hr, .home)
let fixtureLeave = AppRoute.destination(.hr, .ownLeave)
let fixtureWorkplaceHome = AppRoute.destination(.workplace, .home)

func fixtureEntitlementScope(
    user: String = "fixture-user",
    organization: String = "fixture-workspace",
    generation: UUID = UUID()
) -> EntitlementScope {
    EntitlementScope(
        userID: user,
        sessionID: "fixture-session",
        organizationID: organization,
        personID: "fixture-person",
        generation: generation
    )
}

func fixtureEntitlementSnapshot(
    _ scope: EntitlementScope,
    products: [EntitlementProductGrant] = [.init(product: .hr, visibility: .enabled)],
    grants: Set<String> = [fixtureHomeGrant, fixtureLeaveGrant],
    expires: Date = fixtureNow.addingTimeInterval(60)
) -> EntitlementSession {
    EntitlementSession(scope: scope, validUntil: expires, products: products, capabilities: grants)
}

func fixtureRoutingPolicy(_ products: [ProductID] = [.hr]) -> AppRoutingPolicy {
    AppRoutingPolicy(releasedProducts: products, routes: [
        .init(route: fixtureHome, capability: fixtureHomeGrant),
        .init(route: fixtureLeave, capability: fixtureLeaveGrant),
        .init(route: fixtureWorkplaceHome, capability: fixtureWorkplaceGrant),
    ])
}

struct EntitlementStoreTests {
    @Test func exactCapabilitiesAndExpiry() {
        let session = fixtureEntitlementSnapshot(fixtureEntitlementScope())
        #expect(session.can(fixtureHomeGrant, at: fixtureNow))
        #expect(session.can(fixtureLeaveGrant, at: fixtureNow))
        #expect(!session.can("Owner", at: fixtureNow))
        #expect(!session.can("fixture:HOME", at: fixtureNow))
        #expect(!session.can("", at: fixtureNow))
        #expect(!session.can(fixtureHomeGrant, at: fixtureNow.addingTimeInterval(60)))
        #expect(session.visibility(of: .workplace, at: fixtureNow) == .hidden)
    }

    @Test func duplicateProductsInvalidateSnapshot() {
        let session = fixtureEntitlementSnapshot(fixtureEntitlementScope(), products: [
            .init(product: .hr, visibility: .enabled),
            .init(product: .hr, visibility: .hidden),
        ])
        #expect(!session.isValid(at: fixtureNow))
        #expect(!session.can(fixtureHomeGrant, at: fixtureNow))
        #expect(session.visibility(of: .hr, at: fixtureNow) == .hidden)
    }

    @Test func staleRefreshCannotReplaceNewerAuthority() throws {
        var store = EntitlementStore()
        let actor = fixtureEntitlementScope()
        store.setScope(actor)
        let firstResult = store.beginRefresh()
        let first = try #require(firstResult)
        let secondResult = store.beginRefresh()
        let second = try #require(secondResult)
        let newerAccepted = store.accept(
            fixtureEntitlementSnapshot(actor, grants: [fixtureHomeGrant]), for: second, at: fixtureNow
        )
        #expect(newerAccepted)
        let staleAccepted = store.accept(fixtureEntitlementSnapshot(actor), for: first, at: fixtureNow)
        #expect(!staleAccepted)
        let staleFailed = store.fail(for: first)
        #expect(!staleFailed)
        #expect(store.session(at: fixtureNow)?.can(fixtureHomeGrant, at: fixtureNow) == true)
        #expect(store.session(at: fixtureNow)?.can(fixtureLeaveGrant, at: fixtureNow) == false)
    }

    @Test func mismatchAndExpiredRefreshFailClosed() throws {
        var store = EntitlementStore()
        let actor = fixtureEntitlementScope()
        store.setScope(actor)
        let ticketResult = store.beginRefresh()
        let ticket = try #require(ticketResult)
        let wrongActor = store.accept(
            fixtureEntitlementSnapshot(fixtureEntitlementScope()),
            for: ticket,
            at: fixtureNow
        )
        #expect(!wrongActor)
        #expect(store.state == .unavailable)
        let secondResult = store.beginRefresh()
        let second = try #require(secondResult)
        let expired = store.accept(fixtureEntitlementSnapshot(actor, expires: fixtureNow), for: second, at: fixtureNow)
        #expect(!expired)
        #expect(store.session(at: fixtureNow) == nil)
    }

    @Test func revalidationImmediatelyRemovesOldGrants() throws {
        var store = EntitlementStore()
        let actor = fixtureEntitlementScope()
        store.setScope(actor)
        let firstResult = store.beginRefresh()
        let first = try #require(firstResult)
        let accepted = store.accept(fixtureEntitlementSnapshot(actor), for: first, at: fixtureNow)
        #expect(accepted)
        #expect(store.session(at: fixtureNow)?.can(fixtureHomeGrant, at: fixtureNow) == true)
        let secondResult = store.beginRefresh()
        let second = try #require(secondResult)
        #expect(store.state == .loading)
        #expect(store.session(at: fixtureNow) == nil)
        let failed = store.fail(for: second)
        #expect(failed)
        #expect(store.state == .unavailable)
    }
}
