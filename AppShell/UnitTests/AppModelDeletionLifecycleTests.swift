@testable import AppShell
import CoreAuth
import CoreNetwork
@testable import FeatureHR
import Testing

extension AppModelTests {
    @Test func activeDeletionReceiptOutlivesWorkspaceRetirementAndSignOutClearsIt() async throws {
        let server = PreviewServer()
        let store = PreviewCredentialStore(PreviewPerson.employee.refreshCredential)
        let model = try app(server, store: store)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let workspace = try #require(model.workspace)
        model.openAccountDeletion(in: workspace, space: .employee)
        let flow = try #require(model.accountDeletion)
        #expect(model.showsAccountDeletion)
        await flow.model.load()
        flow.model.typed = "delete"
        await flow.model.submit()
        #expect(await server.writeKeys.isEmpty)
        flow.model.typed = "DELETE"
        await flow.model.submit()
        let receipt = try #require(flow.model.receipt)
        #expect(receipt.keeps.contains("payroll"))
        #expect(await server.writeKeys.count == 1)

        // What the periodic/foreground access check does after the real preview deletion.
        await model.confirmAccess()
        #expect(await wait { model.workspace == nil && flow.model.authorityRetired })
        #expect(model.accountDeletion === flow && model.showsAccountDeletion)
        #expect(flow.model.receipt == receipt && flow.model.state.value == nil && flow.model.typed.isEmpty)
        #expect(!flow.model.canSubmit && !flow.needsCheck)
        let requests = await server.requests
        model.openAccountDeletion(in: workspace, space: .employee)
        await flow.model.load()
        await flow.model.check()
        await flow.model.submit()
        #expect(model.accountDeletion === flow)
        #expect(await server.requests == requests)

        model.signOut()
        #expect(model.accountDeletion == nil && !model.showsAccountDeletion)
        #expect(flow.model.receipt == nil)
        #expect(await wait { model.session == .signedOut })
        #expect(try store.read() == nil)
    }

    @Test func uncertainActiveDeletionHasNoReceiptAndCannotRetryAfterRetirement() async throws {
        let server = PreviewServer()
        let model = try app(server, person: .employee)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let workspace = try #require(model.workspace)
        model.openAccountDeletion(in: workspace, space: .employee)
        let flow = try #require(model.accountDeletion)
        await flow.model.load()
        flow.model.typed = "DELETE"
        await server.failNext("/v1/account/deletion", .answerLost)
        await flow.model.submit()
        #expect(flow.needsCheck && flow.model.receipt == nil)
        await model.confirmAccess()
        #expect(await wait { model.workspace == nil && flow.model.authorityRetired })
        #expect(model.accountDeletion === flow && model.showsAccountDeletion)
        #expect(flow.model.receipt == nil && flow.model.state.value == nil && flow.model.typed.isEmpty)
        #expect(!flow.model.canSubmit && !flow.needsCheck)
        let requests = await server.requests
        await flow.model.check()
        await flow.model.submit()
        await flow.model.load()
        #expect(await server.requests == requests)
        #expect(await server.writeKeys.count == 1)
        model.signOut()
        #expect(model.accountDeletion == nil && !model.showsAccountDeletion)
    }

    @Test func closingAnUnconfirmedSameScopePreservesReadOnlyResolution() async throws {
        let server = PreviewServer()
        let model = try app(server, person: .employee)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let workspace = try #require(model.workspace)
        model.openAccountDeletion(in: workspace, space: .employee)
        let flow = try #require(model.accountDeletion)
        await flow.model.load()
        flow.model.typed = "DELETE"
        await server.failNext("/v1/account/deletion", .refused(status: 503, code: "service_unavailable"))
        await flow.model.submit()
        #expect(flow.needsCheck && flow.model.receipt == nil)
        model.accountDeletionClosed()
        #expect(!model.showsAccountDeletion && model.accountDeletion === flow)
        model.openAccountDeletion(in: workspace, space: .employee)
        #expect(model.accountDeletion === flow && model.showsAccountDeletion)
        await flow.model.check()
        #expect(flow.model.isStillHere && flow.model.typed.isEmpty)
        #expect(await server.writeKeys.count == 1)
        model.accountDeletionClosed()
        #expect(model.accountDeletion == nil && !model.showsAccountDeletion)
        #expect(flow.model.authorityRetired && flow.model.state.value == nil)
    }

    @Test func newPermissionScopeDiscardedBeforeAnyNewDeletionCanOpen() async throws {
        let server = PreviewServer()
        let model = try app(server, person: .employee)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let original = try #require(model.workspace)
        model.openAccountDeletion(in: original, space: .employee)
        let retired = try #require(model.accountDeletion)
        await retired.model.load()
        retired.model.typed = "DELETE"
        await server.setReach("documents", "none", for: .employee)
        await model.confirmAccess()
        #expect(await wait { model.workspace != nil && model.workspace?.scope != original.scope })
        #expect(model.accountDeletion == nil && !model.showsAccountDeletion)
        #expect(retired.model.authorityRetired && retired.model.state.value == nil && retired.model.typed.isEmpty)
        let requests = await server.requests
        model.openAccountDeletion(in: original, space: .employee)
        await retired.model.submit()
        await retired.model.load()
        #expect(model.accountDeletion == nil)
        #expect(await server.requests == requests)
        let current = try #require(model.workspace)
        model.openAccountDeletion(in: current, space: .employee)
        #expect(model.accountDeletion != nil && model.accountDeletion !== retired)
        model.signOut()
        #expect(model.accountDeletion == nil && !model.showsAccountDeletion)
    }

    @Test func expiredWorkspaceClearsTheUnsentDraftAndItsAuthority() async throws {
        let server = PreviewServer()
        let clock = Clock()
        let model = try app(server, person: .employee, clock: clock)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let original = try #require(model.workspace)
        model.openAccountDeletion(in: original, space: .employee)
        let flow = try #require(model.accountDeletion)
        await flow.model.load()
        flow.model.typed = "DELETE"
        #expect(flow.model.canSubmit)

        clock.advance(AppModel.accessLifetime + 1)
        await server.failNext("/v1/session", .offline)
        await model.confirmAccess()
        #expect(model.workspace == nil && model.accessUnverified)
        #expect(model.accountDeletion == nil && !model.showsAccountDeletion)
        #expect(flow.model.authorityRetired && flow.model.state.value == nil && flow.model.typed.isEmpty)
        let requests = await server.requests
        model.openAccountDeletion(in: original, space: .employee)
        await flow.model.load()
        await flow.model.submit()
        #expect(model.accountDeletion == nil)
        #expect(await server.requests == requests)
        #expect(await server.writeKeys.isEmpty)
    }

    @Test func expiryBeforeReconfirmationRefusesAnUnsentDeletion() async throws {
        let server = PreviewServer()
        let clock = Clock()
        let model = try app(server, person: .employee, clock: clock)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let original = try #require(model.workspace)
        model.openAccountDeletion(in: original, space: .employee)
        let flow = try #require(model.accountDeletion)
        await flow.model.load()
        flow.model.typed = "DELETE"
        #expect(flow.model.canSubmit)

        // No access confirmation has had a chance to run yet; the still-present workspace has expired.
        clock.advance(AppModel.accessLifetime + 1)
        #expect(model.workspace == original && model.session == .authorized(original.scope))
        let requests = await server.requests
        await flow.model.submit()
        #expect(model.accountDeletion == nil && !model.showsAccountDeletion)
        #expect(flow.model.authorityRetired && flow.model.state.value == nil && flow.model.typed.isEmpty)
        #expect(await server.requests == requests)
        #expect(await server.writeKeys.isEmpty)
    }

    @Test func onlyHeldOutcomeSurvivesValidatingUnavailableAndSignedOut() async throws {
        let server = PreviewServer()
        let model = try app(server, person: .employee)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let scope = try #require(model.workspace?.scope)
        let presentation = AccountDeletionPresentation()
        presentation.open(scope: scope, api: model.api, remainsAdmitted: { true }, report: { _ in })
        let flow = try #require(presentation.flow)
        await flow.model.load()
        flow.model.typed = "DELETE"
        await flow.model.submit()
        let receipt = try #require(flow.model.receipt)
        for session in [SessionState.validating, .unavailable, .signedOut] {
            presentation.follow(session)
            #expect(presentation.flow === flow && presentation.shows)
            #expect(flow.model.receipt == receipt && flow.model.state.value == nil && flow.model.typed.isEmpty)
            #expect(flow.model.authorityRetired && !flow.model.canSubmit)
        }
        presentation.closed(session: .signedOut)
        #expect(presentation.flow == nil && !presentation.shows)
        #expect(flow.model.receipt == nil)
    }
}
