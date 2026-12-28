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

    @Test func sameScopeCheckinFeatureOffAndOnRetainsOnlyTheOriginalStatusRecovery() async throws {
        let server = PreviewServer(enabling: ["checkin", "home"])
        let model = try app(server, person: .employee)
        await model.activate()
        #expect(await wait { model.workspace != nil })
        let original = try #require(model.workspace)
        let flow = model.checkinFlow(in: original)
        let context = HRFeatureContext(
            scope: original.scope, api: model.api, space: .employee, organizationName: original.organizationName,
            employeeID: original.employeeID, destinations: Set(model.destinations(in: original, space: .employee)),
            features: original.features, language: .english, open: { _ in }, report: { _ in },
            account: HRAccountActions(setLanguage: { _ in }, signOut: {})
        )
        let checkin = CheckinModel(context: context, device: .preview, flow: flow)
        await checkin.begin(.checkIn)
        let attempt = try #require(flow.attempt)
        let id = try #require(attempt.id)
        let camera = try #require(checkin.cameraPresentation)
        let epoch = flow.epoch

        // Config has already answered false, while an awaited session refresh has not yet rebuilt the workspace.
        model.checkinState.notePublishedFlag(false)
        #expect(model.workspace == original && !flow.isAvailable)
        #expect(model.checkinFlow(in: original) === flow && !flow.isAvailable)
        await server.setCheckinFeatureEnabled(false)
        await model.activate()
        let disabled = try #require(model.workspace)
        #expect(disabled.scope == original.scope && !flow.isAvailable && !flow.isRetired)
        #expect(!model.destinations(in: disabled, space: .employee).contains(.employee(.checkIn)))
        #expect(flow.attempt?.key == attempt.key && flow.attempt?.recoveryOnly == true)
        let before = await server.requests
        await checkin.faceEnded(.finished, presentation: camera, epoch: epoch)
        await checkin.checkAgain()
        #expect(await server.requests == before)

        await server.setCheckinFeatureEnabled(true)
        await model.activate()
        let enabled = try #require(model.workspace)
        #expect(enabled.scope == original.scope && flow.isAvailable)
        #expect(model.checkinFlow(in: enabled) === flow)
        let reopened = CheckinModel(context: context, device: .preview, flow: flow)
        let count = await server.requests.count
        await reopened.checkAgain()
        #expect(await Array(server.requests.dropFirst(count)) == ["GET /v1/checkin/attempts/\(id)"])
        #expect(flow.hasUnresolvedAttempt && !reopened.canBegin)
        model.signOut()
        #expect(flow.isRetired && !flow.hasUnresolvedAttempt && !flow.isAvailable)
    }

    @Test func expiringAStillPresentWorkspaceRetiresTheSelectedDossierAndItsFile() async throws {
        let clock = Clock()
        let server = PreviewServer(enabling: ["people", "documents", "uploads", "leave"])
        let app = try app(server, person: .owner, clock: clock)
        await app.activate()
        try #require(await wait { app.workspace != nil })
        app.personDossiers.becameActive()
        let original = try #require(app.workspace)
        let admission = try #require(app.personDossierAdmission(in: original, space: .management))
        let context = HRFeatureContext(
            scope: original.scope, api: app.api, space: .management, organizationName: original.organizationName,
            employeeID: original.employeeID, destinations: Set(app.destinations(in: original, space: .management)),
            features: original.features, capabilities: app.capabilities(in: original), language: app.language,
            open: { _ in }, report: { _ in }, account: HRAccountActions(setLanguage: { _ in }, signOut: {})
        )
        let employee = try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000201"))
        let person = PersonModel(context: context, id: employee, dossier: admission)
        await person.load()
        let selected = try #require(person.recordAdmission)
        let documents = DocumentsModel(context: context, audience: .person(employee), admission: selected)
        await documents.load()
        let document = try #require(documents.rows.first)
        await documents.open(document)
        let file = try #require(documents.preview.url)
        #expect(FileManager.default.fileExists(atPath: file.path))
        clock.advance(AppModel.accessLifetime + 1)
        #expect(app.workspace == original && app.session == .authorized(original.scope))
        let calls = await server.requests
        #expect(app.personDossierAdmission(in: original, space: .management) == nil)
        #expect(admission.isRetired && selected.isRetired && person.record.value == nil)
        #expect(documents.rows.isEmpty && documents.preview.url == nil && !FileManager.default
            .fileExists(atPath: file.path))
        await documents.open(document)
        await documents.load()
        await person.load()
        #expect(await server.requests == calls)
        #expect(app.workspace == original && app.session == .authorized(original.scope))
        await app.confirmAccess()
        let restored = try #require(app.workspace)
        let fresh = try #require(app.personDossierAdmission(in: restored, space: .management))
        #expect(restored.scope == original.scope && fresh !== admission && fresh.isCurrent && admission.isRetired)
        #expect(app.personDossierAdmission(in: restored, space: .employee) == nil && fresh.isCurrent)
    }

    @Test func changingThePublishedBillingFlagRetiresItsLeaseWithoutChangingTheSession() async throws {
        let server = PreviewServer(enabling: ["company", "billing"])
        let app = try app(server, person: .owner)
        await app.activate()
        try #require(await wait { app.workspace != nil })
        let before = try #require(app.workspace)
        let lease = try #require(app.billingAdmission(in: before, space: .management))
        let context = HRFeatureContext(
            scope: before.scope, api: app.api, space: .management, organizationName: before.organizationName,
            employeeID: before.employeeID, destinations: Set(app.destinations(in: before, space: .management)),
            features: before.features, language: app.language, open: { _ in }, report: { _ in },
            account: HRAccountActions(setLanguage: { _ in }, signOut: {})
        )
        let billing = BillingModel(context: context, admission: lease)
        await billing.load()
        let invoice = try #require(billing.invoices.value?.invoices.first { $0.hasPDF })
        await billing.open(invoice)
        let file = try #require(billing.previewURL)
        await server.setBillingEnabled(false)
        await app.activate()
        let disabled = try #require(app.workspace)
        #expect(disabled.scope == before.scope && disabled.authorityRevision == before.authorityRevision)
        #expect(app.session == .authorized(before.scope) && !disabled.features.contains(.billing))
        #expect(lease.isRetired && app.billingAdmission(in: disabled, space: .management) == nil)
        #expect(billing.summary.value == nil && billing.invoices.value == nil && billing.previewURL == nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        let calls = await server.requests
        await billing.open(invoice)
        await billing.load()
        #expect(await server.requests == calls)
        await server.setBillingEnabled(true)
        await app.activate()
        let restored = try #require(app.workspace)
        let replacement = try #require(app.billingAdmission(in: restored, space: .management))
        #expect(restored.scope == before.scope && replacement !== lease && replacement.isCurrent && lease.isRetired)
        #expect(!billing.canOpen(invoice) && billing.summary.value == nil)
        #expect(app.billingAdmission(in: disabled, space: .management) == nil && replacement.isCurrent)
        let freshBilling = BillingModel(context: context, admission: replacement)
        await freshBilling.load()
        #expect(freshBilling.summary.value != nil && freshBilling.invoices.value != nil)
        app.choose(.employee, in: restored)
        #expect(replacement.isRetired && app.billingAdmission(in: restored, space: .management) == nil)
        #expect(freshBilling.summary.value == nil && freshBilling.invoices.value == nil)
    }

    @Test func expiringAStillPresentWorkspaceRetiresBillingAndItsOpenFileBeforeReconfirmation() async throws {
        let clock = Clock()
        let server = PreviewServer(enabling: ["company", "billing"])
        let app = try app(server, person: .owner, clock: clock)
        await app.activate()
        try #require(await wait { app.workspace != nil })
        let original = try #require(app.workspace)
        let lease = try #require(app.billingAdmission(in: original, space: .management))
        let context = HRFeatureContext(
            scope: original.scope, api: app.api, space: .management, organizationName: original.organizationName,
            employeeID: original.employeeID, destinations: Set(app.destinations(in: original, space: .management)),
            features: original.features, language: app.language, open: { _ in }, report: { _ in },
            account: HRAccountActions(setLanguage: { _ in }, signOut: {})
        )
        let billing = BillingModel(context: context, admission: lease)
        await billing.load()
        let invoice = try #require(billing.invoices.value?.invoices.first { $0.hasPDF })
        await billing.open(invoice)
        let file = try #require(billing.previewURL)
        #expect(FileManager.default.fileExists(atPath: file.path))
        clock.advance(AppModel.accessLifetime + 1)
        // The configuration/session read has not started, and the expired workspace is still present.
        #expect(app.workspace == original && app.session == .authorized(original.scope))
        let calls = await server.requests
        #expect(app.billingAdmission(in: original, space: .management) == nil)
        #expect(lease.isRetired && billing.previewURL == nil && !FileManager.default.fileExists(atPath: file.path))
        #expect(billing.summary.value == nil && billing.invoices.value == nil && !billing.canOpen(invoice))
        await billing.open(invoice)
        await billing.load()
        #expect(await server.requests == calls)
        #expect(app.workspace == original && app.session == .authorized(original.scope))
        await app.confirmAccess()
        let restored = try #require(app.workspace)
        let fresh = try #require(app.billingAdmission(in: restored, space: .management))
        #expect(restored.scope == original.scope && fresh !== lease && lease.isRetired && fresh.isCurrent)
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
