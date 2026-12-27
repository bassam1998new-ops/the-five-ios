@testable import AppShell
import CoreAuth
import CoreContracts
import CoreEntitlements
import CoreNetwork
import DesignSystem
@testable import FeatureHR
import Foundation
import Observation
import Testing

extension AppModelTests {
    @Test func configurationOutageDoesNotBorrowANewAuthorityDeadline() async throws {
        let server = PreviewServer(enabling: ["tasks"])
        let clock = Clock()
        let store = PreviewCredentialStore(PreviewPerson.owner.refreshCredential)
        let model = try app(server, store: store, clock: clock)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let initial = try #require(model.workspace)
        let lease = try #require(model.featureRetirement(in: initial, space: .management))
        clock.advance(AppModel.reconfirmEvery)
        await server.failNext("/v1/config", .offline)
        await model.activate()
        let refreshed = try #require(model.workspace)
        #expect(refreshed.id == initial.id && refreshed.entitlements.validUntil == initial.entitlements.validUntil)
        #expect(!lease.isRetired)
        clock.advance(AppModel.accessLifetime - AppModel.reconfirmEvery + 1)
        await server.failNext("/v1/config", .offline)
        await model.activate()
        #expect(model.phase == .blocked(.unavailable) && model.workspace == nil && lease.isRetired)
        #expect(try store.read() != nil)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let recovered = try #require(model.workspace)
        #expect(recovered.scope == initial.scope && recovered.id != initial.id)
        #expect(!model.isCurrentWorkspace(initial))
    }

    @Test func changedFlagsRetireSameScopeAndAnOldSnapshotCannotReturnWhenRestored() async throws {
        let server = PreviewServer(enabling: ["tasks"])
        let model = try app(server, person: .owner)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let before = try #require(model.workspace)
        let lease = try #require(model.featureRetirement(in: before, space: .management))
        #expect(before.features.contains(.tasks))
        await server.setLaunchFeature("tasks", enabled: false)
        await model.activate()
        let denied = try #require(model.workspace)
        #expect(denied.scope == before.scope && denied.id != before.id && lease.isRetired)
        #expect(!denied.features.contains(.tasks) && !model.isCurrentWorkspace(before))
        await server.setLaunchFeature("tasks", enabled: true)
        await model.activate()
        let allowed = try #require(model.workspace)
        #expect(allowed.scope == before.scope && allowed.id != denied.id && allowed.id != before.id)
        #expect(allowed.features.contains(.tasks) && !model.isCurrentWorkspace(before))
    }

    @Test func routeAndSpaceABANeverReviveTheOldPageOrToolbarLease() async throws {
        let model = try app(person: .owner)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let workspace = try #require(model.workspace)
        let toolbar = try #require(model.featureRetirement(in: workspace, space: .management))
        let home = try #require(model.featureRetirement(
            in: workspace, space: .management, destination: .management(.home)
        ))
        #expect(model.activatePage(.management(.profile), in: workspace, space: .management, lease: toolbar))
        #expect(home.isRetired && !toolbar.isRetired)
        let profile = try #require(model.featureRetirement(
            in: workspace, space: .management, destination: .management(.profile)
        ))
        #expect(model.activatePage(.management(.home), in: workspace, space: .management, lease: toolbar))
        let returned = try #require(model.featureRetirement(
            in: workspace, space: .management, destination: .management(.home)
        ))
        #expect(returned !== home && profile.isRetired)
        model.choose(.employee, in: workspace)
        #expect(returned.isRetired && toolbar.isRetired)
        model.choose(.management, in: workspace)
        let newToolbar = try #require(model.featureRetirement(in: workspace, space: .management))
        #expect(newToolbar !== toolbar && !newToolbar.isRetired)
        #expect(!model.activatePage(.management(.profile), in: workspace, space: .management, lease: toolbar))
        #expect(model.featureRetirement(in: workspace, space: .management, destination: .management(.home)) != nil)
    }

    @Test func backgroundAndMaintenanceRetireTheWorkspaceButKeepTheCredential() async throws {
        let server = PreviewServer()
        let store = PreviewCredentialStore(PreviewPerson.owner.refreshCredential)
        let model = try app(server, store: store)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let before = try #require(model.workspace)
        let toolbar = try #require(model.featureRetirement(in: before, space: .management))
        model.setForeground(false)
        #expect(toolbar.isRetired && model.workspace == nil && !model.isCurrentWorkspace(before))
        let requests = await server.requests
        await model.activate()
        #expect(await server.requests == requests)
        await server.setLaunchMaintenance(true)
        model.setForeground(true)
        await model.activate()
        guard case .blocked(.maintenance(_, _)) = model.phase else {
            Issue.record("Expected the exact maintenance gate")
            return
        }
        #expect(model.workspace == nil)
        #expect(try store.read() != nil)
        await server.setLaunchMaintenance(false)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let after = try #require(model.workspace)
        #expect(after.scope == before.scope && after.id != before.id && toolbar.isRetired)
    }


    @Test func aLateConfigurationCannotReopenAMaintenanceGateFromAnotherForegroundEpoch() async throws {
        let server = PreviewServer()
        let model = try app(server, person: .owner)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let old = try #require(model.workspace)
        let hold = PreviewResponseHold()
        await server.failNext("/v1/config", .held(hold))
        let flight = Task { await model.activate() }
        defer {
            flight.cancel()
            Task { await hold.release() }
        }
        #expect(await hold.waitForArrival())
        model.setForeground(false)
        await server.setLaunchMaintenance(true)
        model.setForeground(true)
        await model.activate()
        await hold.release()
        await flight.value
        guard case .blocked(.maintenance(_, _)) = model.phase else {
            Issue.record("Late configuration replaced the new maintenance decision")
            return
        }
        #expect(model.workspace == nil && !model.isCurrentWorkspace(old))
    }

    @Test func optionalReleaseNotesMustNotDelayRevocation() async throws {
        let server = PreviewServer(enabling: ["release_notes"])
        let hold = PreviewResponseHold()
        await server.failNext("/v1/release-notes", .held(hold))
        defer { Task { await hold.release() } }
        let model = try app(server, person: .owner)
        await model.activate()
        #expect(await hold.waitForArrival())
        let before = try #require(model.workspace)
        #expect(!before.features.contains(.releaseNotes))
        await server.omitHRSpaces(true, for: .owner)
        await model.confirmAccess()
        #expect(await wait { model.accessUnverified && model.workspace == nil })
        #expect(!model.isCurrentWorkspace(before))
        await hold.release()
        #expect(model.workspace == nil)
    }

    @Test func regrantOfAPreviouslyRevokedEmployeeLinkDoesNotSwitchBackAutomatically() async throws {
        let server = PreviewServer()
        let model = try app(server, person: .owner)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let original = try #require(model.workspace)
        model.choose(.employee, in: original)
        let old = try #require(model.featureRetirement(in: original, space: .employee))
        await server.retireEmployeeLink(for: .owner)
        await model.confirmAccess()
        #expect(await wait { model.workspace?.employeeID == nil && model.workspace != nil })
        let managementOnly = try #require(model.workspace)
        #expect(model.space(in: managementOnly) == .management && old.isRetired)
        await server.restoreEmployeeLink(for: .owner)
        await model.confirmAccess()
        #expect(await wait { model.workspace?.employeeID != nil })
        let regranted = try #require(model.workspace)
        #expect(regranted.scope.userID == original.scope.userID)
        #expect(model.spaces(in: regranted) == [.management, .employee])
        #expect(model.space(in: regranted) == .management && old.isRetired)
        #expect(!model.isCurrentWorkspace(original))
    }

    @Test func backgroundRestoresOnlyTheExactFreshOwnPayslipSelection() async throws {
        let server = PreviewServer(enabling: ["payslip_pdf"])
        let model = try app(server, person: .employee)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let original = try #require(model.workspace)
        let toolbar = try #require(model.featureRetirement(in: original, space: .employee))
        #expect(model.activatePage(.employee(.payslips), in: original, space: .employee, lease: toolbar))
        let lease = try #require(model.featureRetirement(
            in: original, space: .employee, destination: .employee(.payslips)
        ))
        guard case let .success(rows) = await model.api.myPayslips(original.scope) else {
            Issue.record("Expected the current own list")
            return
        }
        let id = try #require(rows.first?.id)
        model.noteOwnPayslipSelection(id, in: original, lease: lease)
        model.setForeground(false)
        #expect(model.workspace == nil && lease.isRetired)
        model.setForeground(true)
        await model.activate()
        let fresh = try #require(model.workspace)
        #expect(fresh.id != original.id && fresh.scope == original.scope)
        #expect(model.takeArrival() == .employee(.payslips) && model.pendingPayslip == id)
        let freshToolbar = try #require(model.featureRetirement(in: fresh, space: .employee))
        #expect(model.activatePage(.employee(.payslips), in: fresh, space: .employee, lease: freshToolbar))
        #expect(model.consumeRequestedPayslip(id) && !model.consumeRequestedPayslip(id))
        let freshLease = try #require(model.featureRetirement(
            in: fresh, space: .employee, destination: .employee(.payslips)
        ))
        model.noteOwnPayslipSelection(id, in: fresh, lease: freshLease)
        model.setForeground(false)
        await server.setLaunchFeature("payslip_pdf", enabled: false)
        model.setForeground(true)
        await model.activate()
        #expect(model.pendingPayslip == nil && freshLease.isRetired)
    }
}
