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

/// The whole app model with its real session, network and permission code, against the preview server.
@MainActor
@Suite("App from launch to workspace")
struct AppModelTests {
    final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var value = Date()

        func now() -> Date {
            lock.withLock { value }
        }

        func advance(_ seconds: TimeInterval) {
            lock.withLock { value += seconds }
        }
    }

    func app(
        _ server: PreviewServer = PreviewServer(), person: PreviewPerson? = nil,
        store: PreviewCredentialStore? = nil, clock: Clock = Clock()
    ) throws -> AppModel {
        let defaults = try #require(UserDefaults(suiteName: "app-model-tests-\(UUID().uuidString)"))
        return try AppModel(
            connection: #require(ServerConnection.preview(server)),
            store: store ?? PreviewCredentialStore(person?.refreshCredential),
            preferences: AppPreferences(defaults: defaults), now: { clock.now() }
        )
    }

    /// The session tells the model about a change through a stream, so give it a moment.
    func wait(_ reached: @MainActor () -> Bool) async -> Bool {
        for _ in 0 ..< 400 {
            if reached() {
                return true
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return false
    }

    @Test func signingOutRemovesAPayTableLeftForSharing() async throws {
        let model = try app(person: .owner)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let file = try PayrollExportFile.write(Data("sample".utf8), period: "2030-01")
        model.signOut()
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func aPersonWhoRunsWorkLandsOnManagementAndCanSwitch() async throws {
        let model = try app(person: .owner)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let workspace = try #require(model.workspace)
        #expect(workspace.organizationName == "Sample Company")
        #expect(workspace.employeeID != nil)
        #expect(model.space(in: workspace) == .management)
        model.choose(.employee, in: workspace)
        #expect(model.space(in: workspace) == .employee)
        let granted = workspace.entitlements.hrSpaceGrant(for: .management)
        #expect(granted?.destinations.contains(.management(.requests)) == true)
        #expect(granted?.destinations.contains(.management(.finance)) == false, "finance is off on this server")
    }

    @Test func updatesAreListedOnlyWhenTheServerHasSomethingForThePerson() async throws {
        for (person, listed) in [(PreviewPerson.owner, true), (.employee, false)] {
            let model = try app(PreviewServer(enabling: ["release_notes"]), person: person)
            await model.activate()
            let lists = { model.workspace?.features.contains(.releaseNotes) == true }
            #expect(await wait { model.workspace != nil && lists() == listed })
        }
    }

    @Test func anEmployeeHasOnlyTheirOwnSpace() async throws {
        let model = try app(person: .employee)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let workspace = try #require(model.workspace)
        #expect(workspace.entitlements.hrSpaceGrant(for: .management) == nil)
        #expect(workspace.entitlements.hrSpaceGrant(for: .employee)?.destinations.contains(.employee(.leave)) == true)
    }

    @Test func oldManagementScopeCannotReadOrNavigateAfterAnotherAccountSignsIn() async throws {
        let server = PreviewServer(enabling: ["payroll"])
        let model = try app(server, person: .owner)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let before = try #require(model.workspace)
        let oldQuestions = model.payslipQuestionStore(in: before, space: .management)
        model.signOut()
        #expect(oldQuestions.isRetired && model.workspace == nil)
        #expect(await wait { model.session == .signedOut && model.auth.step == .signIn && !model.auth.isBusy })
        _ = await model.auth.synchronizeSession()
        model.auth.email = PreviewPerson.employee.email
        model.auth.password = PreviewPerson.password
        guard case .authorized = await model.auth.signIn() else {
            Issue.record("Expected the sample employee to sign in")
            return
        }
        #expect(await wait { model.workspace != nil })
        let after = try #require(model.workspace)
        #expect(after.scope.userID != before.scope.userID && after.scope.generation != before.scope.generation)
        #expect(after.scope.organizationID == before.scope.organizationID, "The preview has one company")
        #expect(model.spaces(in: after) == [.employee])
        #expect(model.destinations(in: before, space: .management).isEmpty)
        model.open(.management(.requests), in: before)
        #expect(model.takeArrival() == nil)
        let callsBefore = await server.requests.filter { $0 == "GET /v1/approvals" }.count
        guard case let .failure(problem) = await model.api.approvalInbox(before.scope) else {
            Issue.record("A retired management scope returned data")
            return
        }
        #expect(problem.kind == .signedOut)
        let callsAfter = await server.requests.filter { $0 == "GET /v1/approvals" }.count
        #expect(callsAfter == callsBefore, "No old-scoped request reaches the preview server")
    }

    @Test func limitedStaffGetsOnlyHomeAndMeButAnUnlinkedEmployeeGetsNoSpace() async throws {
        let office = try app(person: .office)
        await office.activate()
        #expect(await wait { office.workspace != nil })
        let workspace = try #require(office.workspace)
        #expect(office.space(in: workspace) == .management)
        office.choose(.employee, in: workspace)
        #expect(office.space(in: workspace) == .employee)
        #expect(Set(office.destinations(in: workspace, space: .employee)) == [.employee(.home), .employee(.me)])
        #expect(workspace.employeeID == nil)

        let unlinked = try app(person: .unlinked)
        await unlinked.activate()
        #expect(await wait { unlinked.workspace != nil })
        let denied = try #require(unlinked.workspace)
        #expect(unlinked.spaces(in: denied).isEmpty && unlinked.space(in: denied) == nil)
    }

    @Test func anOlderOrUnverifiedProjectionDoesNotOpenEitherSpaceAndCanRecover() async throws {
        let server = PreviewServer()
        await server.omitHRSpaces(true, for: .owner)
        let model = try app(server, person: .owner)
        await model.activate()
        #expect(await wait { model.accessUnverified && model.workspace == nil })
        await server.omitHRSpaces(false, for: .owner)
        await model.confirmAccess()
        #expect(await wait { model.workspace != nil })
        let before = try #require(model.workspace)
        #expect(model.space(in: before) == .management)
        await server.omitHRSpaces(true, for: .owner)
        await model.confirmAccess()
        #expect(await wait { model.accessUnverified && model.workspace == nil })
        #expect(model.spaces(in: before).isEmpty && model.capabilities(in: before).isEmpty)
    }

    @Test func retiringTheEmployeeLinkClearsTheOldSpaceWithoutInventingLimitedAccess() async throws {
        let server = PreviewServer()
        let model = try app(server, person: .owner)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let before = try #require(model.workspace)
        model.choose(.employee, in: before)
        #expect(model.space(in: before) == .employee)
        await server.retireEmployeeLink(for: .owner)
        await model.confirmAccess()
        #expect(await wait { model.workspace != nil && model.workspace?.id != before.id })
        let after = try #require(model.workspace)
        #expect(after.employeeID == nil && model.spaces(in: after) == [.management])
        #expect(model.space(in: after) == .management)
        #expect(model.destinations(in: before, space: .employee).isEmpty)
        model.choose(.employee, in: before)
        #expect(model.space(in: after) == .management)
    }

    @Test func maintenanceClosesTheAppWithTheServersOwnWords() async throws {
        let model = try app(PreviewServer(maintenance: true), person: .owner)
        await model.activate()
        guard case let .blocked(.maintenance(title, _)) = model.phase else {
            Issue.record("expected maintenance, got \(model.phase)")
            return
        }
        #expect(title.arabic == "سنعود قريبًا")
        #expect(model.workspace == nil)
    }

    @Test func aFailedLaunchCheckCanBeTriedAgain() async throws {
        let server = PreviewServer()
        await server.failNext("/v1/config", .offline)
        let model = try app(server, person: .owner)
        await model.activate()
        #expect(model.phase == .blocked(.unavailable))
        await model.activate()
        #expect(await wait { model.workspace != nil })
    }

    @Test func aShortNetworkDropKeepsTheWorkspaceUntilItsAccessRunsOut() async throws {
        let server = PreviewServer()
        let clock = Clock()
        let model = try app(server, person: .lead, clock: clock)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let before = model.workspace?.id
        await server.failNext("/v1/config", .offline)
        await server.failNext("/v1/session", .offline)
        await model.activate()
        #expect(model.workspace?.id == before)

        clock.advance(AppModel.accessLifetime + 1)
        await server.failNext("/v1/session", .offline)
        await model.confirmAccess()
        #expect(model.workspace == nil)
        #expect(model.accessUnverified)
    }

    @Test func lostPermissionsReplaceTheWorkspace() async throws {
        let server = PreviewServer()
        let model = try app(server, person: .lead)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let before = model.workspace?.id
        for section in ["people", "leaves", "fingerprint"] {
            await server.setReach(section, "none", for: .lead)
        }
        await model.confirmAccess()
        #expect(await wait { model.workspace != nil && model.workspace?.id != before })
        let homeOnly = try #require(model.workspace)
        #expect(model.space(in: homeOnly) == .management, "Management Home is independently admitted")
        #expect(Set(model.destinations(in: homeOnly, space: .management)) == [
            .management(.home), .management(.profile),
        ])
        await server.setReach("home", "none", for: .lead)
        await model.confirmAccess()
        #expect(await wait { model.workspace != nil && model.workspace?.id != homeOnly.id })
        let after = try #require(model.workspace)
        #expect(model.spaces(in: after) == [.employee], "Employee admission remains independent")
    }
}
