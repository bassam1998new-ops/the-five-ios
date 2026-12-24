import CoreContracts
@testable import CoreEntitlements
import Foundation
import Testing

struct AppRouterTests {
    @Test func unverifiedLivePolicyNeverApprovesAnyRoute() throws {
        var router = AppRouter()
        let actor = fixtureEntitlementScope()
        router.setScope(actor)
        let ticketResult = router.beginRefresh()
        let ticket = try #require(ticketResult)
        let accepted = router.accept(fixtureEntitlementSnapshot(actor), for: ticket, at: fixtureNow)
        #expect(accepted)
        #expect(router.shellState(at: fixtureNow) == .noProduct)
        #expect(router.availableProducts(at: fixtureNow).isEmpty)
        let attempted = router.open(fixtureHome, at: fixtureNow)
        #expect(!attempted)
        #expect(router.visibleRoute(at: fixtureNow) == nil)
    }

    @Test func oneProductOpensFirstPermittedTabAndRefusesUnmapped() throws {
        var router = AppRouter(policy: fixtureRoutingPolicy())
        let actor = fixtureEntitlementScope()
        router.setScope(actor)
        let ticketResult = router.beginRefresh()
        let ticket = try #require(ticketResult)
        let accepted = router.accept(
            fixtureEntitlementSnapshot(actor, grants: [fixtureLeaveGrant]), for: ticket, at: fixtureNow
        )
        #expect(accepted)
        #expect(router.availableProducts(at: fixtureNow) == [.hr])
        #expect(router.availableRoutes(at: fixtureNow) == [fixtureLeave, .account])
        #expect(router.visibleRoute(at: fixtureNow) == fixtureLeave)
        let attempted = router.open(fixtureHome, at: fixtureNow)
        #expect(!attempted)
        #expect(router.visibleRoute(at: fixtureNow) == fixtureLeave)
        #expect(router.refusedRoute)
    }

    @Test func visibleProductsRequireReleaseGrantAndAvailableDestination() throws {
        var router = AppRouter(policy: fixtureRoutingPolicy([.hr, .workplace, .finance]))
        let actor = fixtureEntitlementScope()
        router.setScope(actor)
        let ticketResult = router.beginRefresh()
        let ticket = try #require(ticketResult)
        let accepted = router.accept(fixtureEntitlementSnapshot(
            actor,
            products: [
                .init(product: .hr, visibility: .enabled),
                .init(product: .workplace, visibility: .nonActionable),
                .init(product: .finance, visibility: .enabled),
            ],
            grants: [fixtureHomeGrant, fixtureWorkplaceGrant]
        ), for: ticket, at: fixtureNow)
        #expect(accepted)
        #expect(router.availableProducts(at: fixtureNow) == [.hr])
        let locked = router.open(.product(.workplace), at: fixtureNow)
        let finance = router.open(.product(.finance), at: fixtureNow)
        #expect(!locked)
        #expect(!finance)
    }

    @Test func explicitProductSwitchDoesNotImplyCrossProductLink() throws {
        var router = AppRouter(policy: fixtureRoutingPolicy([.hr, .workplace]))
        let actor = fixtureEntitlementScope()
        router.setScope(actor)
        let ticketResult = router.beginRefresh()
        let ticket = try #require(ticketResult)
        let accepted = router.accept(fixtureEntitlementSnapshot(
            actor,
            products: [
                .init(product: .hr, visibility: .enabled),
                .init(product: .workplace, visibility: .enabled),
            ],
            grants: [fixtureHomeGrant, fixtureWorkplaceGrant]
        ), for: ticket, at: fixtureNow)
        #expect(accepted)
        #expect(router.availableProducts(at: fixtureNow) == [.hr, .workplace])
        let unlinked = router.open(fixtureWorkplaceHome, at: fixtureNow)
        #expect(!unlinked)
        #expect(router.visibleRoute(at: fixtureNow) == fixtureHome)
        let selected = router.open(.product(.workplace), at: fixtureNow)
        #expect(selected)
        #expect(router.visibleRoute(at: fixtureNow) == fixtureWorkplaceHome)
        #expect(!router.refusedRoute)
    }

    @Test func explicitlyLinkedProductsPermitOnlyMappedDestination() throws {
        var router = AppRouter(policy: fixtureRoutingPolicy([.hr, .workplace]))
        let actor = fixtureEntitlementScope()
        router.setScope(actor)
        let ticketResult = router.beginRefresh()
        let ticket = try #require(ticketResult)
        let accepted = router.accept(fixtureEntitlementSnapshot(
            actor,
            products: [
                .init(product: .hr, visibility: .enabled, linkedTo: [.workplace]),
                .init(product: .workplace, visibility: .enabled, linkedTo: [.hr]),
            ],
            grants: [fixtureHomeGrant, fixtureWorkplaceGrant]
        ), for: ticket, at: fixtureNow)
        #expect(accepted)
        let linked = router.open(fixtureWorkplaceHome, at: fixtureNow)
        #expect(linked)
        #expect(router.currentProduct == .workplace)
        let denied = router.open(fixtureLeave, at: fixtureNow)
        #expect(!denied)
        #expect(router.visibleRoute(at: fixtureNow) == fixtureWorkplaceHome)
    }

    @Test func workspaceAccountAndGenerationChangesEraseOldTabAndResponses() throws {
        var router = AppRouter(policy: fixtureRoutingPolicy())
        let original = fixtureEntitlementScope()
        router.setScope(original)
        let firstResult = router.beginRefresh()
        let first = try #require(firstResult)
        let accepted = router.accept(fixtureEntitlementSnapshot(original), for: first, at: fixtureNow)
        #expect(accepted)
        let selected = router.open(fixtureLeave, at: fixtureNow)
        #expect(selected)
        let epoch = router.navigationEpoch
        let oldResult = router.beginRefresh()
        let old = try #require(oldResult)
        let next = fixtureEntitlementScope(organization: "other-fixture-workspace")
        router.setScope(next)
        let currentResult = router.beginRefresh()
        let current = try #require(currentResult)
        let stale = router.accept(fixtureEntitlementSnapshot(original), for: old, at: fixtureNow)
        #expect(!stale)
        #expect(router.visibleRoute(at: fixtureNow) == nil)
        let newAccepted = router.accept(
            fixtureEntitlementSnapshot(next, grants: [fixtureHomeGrant]), for: current, at: fixtureNow
        )
        #expect(newAccepted)
        #expect(router.visibleRoute(at: fixtureNow) == fixtureHome)
        #expect(router.navigationEpoch != epoch)
        router.setScope(fixtureEntitlementScope(user: "other-fixture-user", organization: next.organizationID))
        #expect(router.visibleRoute(at: fixtureNow) == nil)
        router.setScope(nil)
        #expect(router.shellState(at: fixtureNow) == .signedOut)
        #expect(router.availableProducts(at: fixtureNow).isEmpty)
    }

    @Test func revocationExpiresContentAndCannotReopenOldTab() throws {
        var router = AppRouter(policy: fixtureRoutingPolicy())
        let actor = fixtureEntitlementScope()
        router.setScope(actor)
        let firstResult = router.beginRefresh()
        let first = try #require(firstResult)
        let accepted = router.accept(fixtureEntitlementSnapshot(actor), for: first, at: fixtureNow)
        #expect(accepted)
        let selected = router.open(fixtureLeave, at: fixtureNow)
        #expect(selected)
        let refreshResult = router.beginRefresh()
        let refresh = try #require(refreshResult)
        #expect(router.visibleRoute(at: fixtureNow) == nil)
        let revoked = router.accept(
            fixtureEntitlementSnapshot(actor, grants: [fixtureHomeGrant]), for: refresh, at: fixtureNow
        )
        #expect(revoked)
        #expect(router.visibleRoute(at: fixtureNow) == fixtureHome)
        let denied = router.open(fixtureLeave, at: fixtureNow)
        #expect(!denied)
        let later = fixtureNow.addingTimeInterval(61)
        #expect(router.visibleRoute(at: later) == nil)
        #expect(router.shellState(at: later) == .unavailable)
        let expired = router.expire(at: later)
        #expect(expired)
        #expect(router.visibleRoute(at: later) == nil)
    }

    @Test func duplicateMappingsAndUnverifiedLinksCannotNavigate() throws {
        let ambiguous = AppRoutingPolicy(releasedProducts: [.hr], routes: [
            .init(route: fixtureHome, capability: fixtureHomeGrant),
            .init(route: fixtureHome, capability: fixtureLeaveGrant),
        ])
        var router = AppRouter(policy: ambiguous)
        let actor = fixtureEntitlementScope()
        router.setScope(actor)
        let refreshResult = router.beginRefresh()
        let refresh = try #require(refreshResult)
        let accepted = router.accept(fixtureEntitlementSnapshot(actor), for: refresh, at: fixtureNow)
        #expect(accepted)
        #expect(router.shellState(at: fixtureNow) == .noProduct)
        router.refuseUnverifiedLink()
        #expect(router.refusedRoute)
        router.dismissRefusal()
        #expect(!router.refusedRoute)
        #expect(router.visibleRoute(at: fixtureNow) == nil)
    }

    @Test func backgroundAndSameIdentityNewGenerationDropOldAuthority() throws {
        var router = AppRouter(policy: fixtureRoutingPolicy())
        let original = fixtureEntitlementScope()
        router.setScope(original)
        let firstResult = router.beginRefresh()
        let first = try #require(firstResult)
        router.invalidate()
        let stale = router.accept(fixtureEntitlementSnapshot(original), for: first, at: fixtureNow)
        #expect(!stale)
        #expect(router.shellState(at: fixtureNow) == .unavailable)
        let secondResult = router.beginRefresh()
        let second = try #require(secondResult)
        let accepted = router.accept(fixtureEntitlementSnapshot(original), for: second, at: fixtureNow)
        #expect(accepted)
        let replacement = fixtureEntitlementScope()
        router.setScope(replacement)
        #expect(router.visibleRoute(at: fixtureNow) == nil)
        let late = router.accept(fixtureEntitlementSnapshot(original), for: second, at: fixtureNow)
        #expect(!late)
    }
}
