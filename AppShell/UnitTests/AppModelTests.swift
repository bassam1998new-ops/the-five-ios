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

    @Test func signingOutClearsTheWorkspaceAndTheSavedCredential() async throws {
        let store = PreviewCredentialStore(PreviewPerson.owner.refreshCredential)
        let model = try app(store: store)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        model.signOut()
        #expect(model.workspace == nil)
        #expect(await wait { model.session == .signedOut })
        #expect(try store.read() == nil)
    }

    @Test func signingInByHandAcceptingTermsOpensTheWorkspace() async throws {
        let model = try app()
        await model.activate()
        #expect(await wait { model.session == .signedOut })
        _ = await model.auth.synchronizeSession()
        model.auth.email = PreviewPerson.terms.email
        model.auth.password = PreviewPerson.password
        #expect(await model.auth.signIn() == .needsTerms)
        #expect(model.auth.step == .termsRequired)
        guard case .authorized = await model.auth.acceptTerms() else {
            Issue.record("terms were not accepted: \(model.auth.step)")
            return
        }
        #expect(await wait { model.workspace != nil })
    }

    @Test func theSecondSignInStepIsRequiredWhenTheAccountHasOne() async throws {
        let model = try app()
        await model.activate()
        #expect(await wait { model.session == .signedOut })
        _ = await model.auth.synchronizeSession()
        model.auth.email = PreviewPerson.mfa.email
        model.auth.password = PreviewPerson.password
        #expect(await model.auth.signIn() == .needsMFA)
        #expect(model.workspace == nil)
        model.auth.code = "000000"
        #expect(await model.auth.verify() == .needsMFA)
        #expect(model.auth.failure == .invalidCode)
        model.auth.code = PreviewPerson.code
        _ = await model.auth.verify()
        #expect(await wait { model.workspace != nil })
    }

    @Test func aPausedCompanyIsNamedAsSuch() async throws {
        let model = try app(person: .suspended)
        await model.activate()
        #expect(await wait { model.session == .refused(.workspaceSuspended) })
        #expect(model.workspace == nil)
    }

    @Test func theDeviceLanguageIsUsedUntilAPersonChooses() throws {
        let defaults = try #require(UserDefaults(suiteName: "app-model-tests-\(UUID().uuidString)"))
        let preferences = AppPreferences(defaults: defaults)
        preferences.language = .arabic
        #expect(AppPreferences(defaults: defaults).language == .arabic)
        #expect(AppLanguageHeader.current.get() == "ar")
        preferences.language = .english
    }

    @Test func onlyASuspendedAccountIsOfferedDeletionAndSigningOutDropsIt() async throws {
        let model = try app(person: .suspended)
        await model.activate()
        #expect(await wait { model.accountDeletion != nil })
        #expect(model.session == .refused(.workspaceSuspended) && model.workspace == nil)
        model.signOut()
        #expect(model.accountDeletion == nil)

        let server = PreviewServer()
        await server.failNext("/v1/session", .refused(status: 403, code: "workspace_denied"))
        let denied = try app(server, person: .employee)
        await denied.activate()
        #expect(await wait { denied.session == .refused(.workspaceDenied) })
        #expect(denied.accountDeletion == nil)
    }

    @Test func theOutcomeStaysUpWhenTheDeletedAccountEndsItsSession() async throws {
        let server = PreviewServer()
        let model = try app(server, person: .suspended)
        await model.activate()
        #expect(await wait { model.accountDeletion != nil })
        let flow = try #require(model.accountDeletion)
        model.showsAccountDeletion = true
        await flow.model.load()
        flow.model.typed = "DELETE"
        await server.failNext("/v1/account/deletion", .answerLost)
        await flow.model.submit()
        await flow.model.check()
        #expect(await wait { model.session == .signedOut })
        #expect(flow.model.isProbablyDeleted)
        #expect(model.accountDeletion === flow && model.showsAccountDeletion)
        model.showsAccountDeletion = false
        model.accountDeletionClosed()
        #expect(model.accountDeletion == nil)
    }

    @Test func appearanceAndTheLockAreKeptOnThisDevice() throws {
        let defaults = try #require(UserDefaults(suiteName: "app-preferences-tests-\(UUID().uuidString)"))
        let preferences = AppPreferences(defaults: defaults)
        #expect(preferences.appearance == .system)
        #expect(preferences.screenLock == ScreenLockSettings())
        preferences.appearance = .dark
        preferences.screenLock = ScreenLockSettings(isOn: true, delay: .atOnce)
        let reopened = AppPreferences(defaults: defaults)
        #expect(reopened.appearance == .dark)
        #expect(reopened.screenLock == ScreenLockSettings(isOn: true, delay: .atOnce))
    }

    @Test func theFirstLaunchKeepsTheLockAndSigningOutDropsIt() async throws {
        let defaults = try #require(UserDefaults(suiteName: "app-lock-tests-\(UUID().uuidString)"))
        AppPreferences(defaults: defaults).screenLock = ScreenLockSettings(isOn: true)
        let model = try AppModel(
            connection: #require(ServerConnection.preview(PreviewServer())),
            store: PreviewCredentialStore(PreviewPerson.employee.refreshCredential),
            preferences: AppPreferences(defaults: defaults)
        )
        await model.activate()
        #expect(await wait { model.workspace != nil })
        #expect(model.screenLock.isLocked)
        model.signOut()
        #expect(!model.screenLock.isLocked)
        #expect(!AppPreferences(defaults: defaults).screenLock.isOn)
    }

    @Test func aLockWithNoSavedSignInIsDropped() async throws {
        let defaults = try #require(UserDefaults(suiteName: "app-lock-tests-\(UUID().uuidString)"))
        AppPreferences(defaults: defaults).screenLock = ScreenLockSettings(isOn: true)
        let model = try AppModel(
            connection: #require(ServerConnection.preview(PreviewServer())),
            store: PreviewCredentialStore(), preferences: AppPreferences(defaults: defaults)
        )
        await model.activate()
        #expect(!model.screenLock.isLocked)
    }
}

extension AppModelTests {
    @Test func questionStoreSurvivesIdenticalRefreshButRetiresWithSpaceAccessAndLogout() async throws {
        let server = PreviewServer(enabling: ["payroll"])
        let model = try app(server, person: .owner)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let initial = try #require(model.workspace)
        let management = model.payslipQuestionStore(in: initial, space: .management)
        #expect(model.payslipQuestionStore(in: initial, space: .management) === management)
        await model.confirmAccess()
        let refreshed = try #require(model.workspace)
        #expect(model.payslipQuestionStore(in: refreshed, space: .management) === management)
        model.choose(.employee, in: refreshed)
        #expect(management.isRetired)
        let employee = model.payslipQuestionStore(in: refreshed, space: .employee)
        #expect(employee !== management && !employee.isRetired)
        model.choose(.management, in: refreshed)
        #expect(employee.isRetired)
        let prior = model.payslipQuestionStore(in: refreshed, space: .management)
        await server.setReach("payroll", "none", for: .owner)
        await model.confirmAccess()
        #expect(await wait { prior.isRetired && model.workspace != nil })
        let latest = try #require(model.workspace)
        let replacement = model.payslipQuestionStore(in: latest, space: .management)
        #expect(replacement !== prior && !replacement.isRetired)
        model.signOut()
        #expect(replacement.isRetired && model.workspace == nil)
    }

    @Test func shiftEditorPageIdentityChangesOnlyWhenItsStoreIsRetired() async throws {
        let server = PreviewServer(enabling: ["attendance_team"])
        let model = try app(server, person: .owner)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let initial = try #require(model.workspace)
        #expect(model.destinations(in: initial, space: .management).contains(.management(.attendance)))
        let original = model.shiftTemplateStore(in: initial, space: .management)
        #expect(!original.isRetired)
        await model.confirmAccess()
        let refreshed = try #require(model.workspace)
        let unchanged = model.shiftTemplateStore(in: refreshed, space: .management)
        #expect(unchanged === original && unchanged.id == original.id)
        // A feature-level refused token retires its page store even when the server confirms
        // the same scope and authority again. The new store must change the SwiftUI page identity.
        model.report(APIProblem(.signedOut))
        #expect(original.isRetired)
        await model.confirmAccess()
        let recovered = try #require(model.workspace)
        #expect(recovered.scope == refreshed.scope && recovered.authorityRevision == refreshed.authorityRevision)
        let replacement = model.shiftTemplateStore(in: recovered, space: .management)
        #expect(!replacement.isRetired && replacement !== original && replacement.id != original.id)
        #expect(model.shiftTemplateStore(in: recovered, space: .management).id == replacement.id)
        model.signOut()
        #expect(replacement.isRetired && model.workspace == nil)
    }

    @Test func changingSpaceTellsTheScreen() async throws {
        let model = try app(person: .owner)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let workspace = try #require(model.workspace)
        #expect(model.space(in: workspace) == .management)
        await confirmation("the screen reads the space again") { redraws in
            withObservationTracking {
                _ = model.space(in: workspace)
            } onChange: {
                redraws()
            }
            model.choose(.employee, in: workspace)
        }
        #expect(model.space(in: workspace) == .employee)
    }
}
