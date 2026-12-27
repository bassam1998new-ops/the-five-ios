import CoreAuth
import CoreNetwork
import FeatureHR
import Foundation

// MARK: Launch and foreground

extension AppModel {
    /// Launch configuration and authority are independent time-bounded facts. A failed answer
    /// keeps only already-verified, still-current facts, and cannot renew either deadline.
    func activate() async {
        expireBeforeChecking()
        guard foreground else { return }
        personDossiers.becameActive()
        personDossiers.retireIfInvalid()
        billing.retireIfInvalid()
        if let activation {
            await activation.value
            return
        }
        let id = UUID()
        activationID = id
        setChecking(true)
        let task = Task { [weak self] in
            guard let self else { return }
            await loadConfiguration(id: id)
        }
        activation = task
        await task.value
        if activationID == id {
            activation = nil
            activationID = nil
            setChecking(false)
        }
    }

    private func loadConfiguration(id: UUID) async {
        let answer = await configuration.load()
        guard foreground, activationID == id, !Task.isCancelled else { return }
        expireBeforeChecking()
        if answer.gate == .unavailable { clearNavigationIntent() }
        if answer.gate == .unavailable, hasCurrentConfiguration() {
            await confirmAccess()
            return
        }
        guard answer.gate.admits else {
            closeConfiguration(answer.gate)
            return
        }
        let enabled = HRServerFeature.enabled(answer.enabledFeatures)
        checkinState.notePublishedFlag(enabled.contains(.checkin))
        if let workspace, !enabled.contains(.payslipPDF), space(in: workspace) == .employee {
            payslipAvailability.publish(
                scope: workspace.scope, employeeID: workspace.employeeID,
                authorityRevision: workspace.authorityRevision, flag: false
            )
        }
        billing.notePublishedFlag(enabled.contains(.billing))
        if enabled != features {
            invalidateConfirmation()
            clearAvailableUpdates()
            withdrawWorkspace(preservingCheckinIntent: true, preservingPayslipAvailability: true)
        }
        configurationUntil = now().addingTimeInterval(Self.accessLifetime)
        features = enabled
        publishConfigurationGate(answer.gate)
        observe()
        if !restored {
            let initial = await restoreInitialSession()
            guard activationID == id, foreground, !Task.isCancelled else { return }
            restored = true
            if initial == .signedOut {
                screenLock.reset()
            }
        } else {
            await confirmAccess()
        }
    }

    func hasCurrentConfiguration() -> Bool {
        foreground && phase == .running && configurationUntil.map { $0 > now() } == true
    }

    func closeConfiguration(_ gate: MobileLaunchGate) {
        clearNavigationIntent()
        invalidateConfirmation()
        configurationUntil = nil
        authorityUntil = nil
        features = []
        clearAvailableUpdates()
        withdrawWorkspace()
        publishConfigurationGate(gate)
    }

    /// Backgrounded content loses its active lease before any later foreground recheck can return.
    func setForeground(_ active: Bool) {
        guard foreground != active else { return }
        if !active { rememberBackgroundNavigation() }
        foreground = active
        invalidateConfirmation()
        if !active {
            personDossiers.enteredBackground()
            invalidateActivation()
            withdrawWorkspace(preservingPayslipAvailability: true)
            authorityUntil = nil
        }
    }

    func invalidateConfirmation() {
        foregroundEpoch = UUID()
        cancelNotesLookup()
        confirmation?.cancel()
        confirmation = nil
        confirmationID = nil
    }

    func invalidateActivation() {
        activation?.cancel()
        activation = nil
        activationID = nil
        setChecking(false)
    }

    private func expireBeforeChecking() {
        if let configurationUntil, configurationUntil <= now() {
            closeConfiguration(.unavailable)
        }
        if let authorityUntil, authorityUntil <= now() {
            cancelNotesLookup()
            self.authorityUntil = nil
            withdrawWorkspace()
        }
        if let workspace, !workspace.entitlements.isValid(at: now()) {
            withdrawWorkspace()
        }
    }

    /// Coalesces current access checks. Configuration expiry is checked before the first await.
    func confirmAccess() async {
        expireBeforeChecking()
        guard foreground, !signingOut else { return }
        personDossiers.retireIfInvalid()
        billing.retireIfInvalid()
        guard hasCurrentConfiguration() else {
            if activationID == nil {
                await activate()
            }
            return
        }
        if let confirmation {
            await confirmation.value
            return
        }
        let id = UUID()
        confirmationID = id
        let epoch = foregroundEpoch
        let task = Task { [weak self] in
            guard let self else { return }
            await reconfirm(id: id, epoch: epoch)
        }
        confirmation = task
        await task.value
        if confirmationID == id {
            confirmation = nil
            confirmationID = nil
        }
    }

    private func reconfirm(id: UUID, epoch: UUID) async {
        let state = await sessionForConfirmation()
        expireBeforeChecking()
        guard confirmationID == id, foregroundEpoch == epoch, hasCurrentConfiguration(), !signingOut else { return }
        switch state {
        case let .authorized(scope):
            let confirmed = await reconfirmSession()
            if !hasCurrentConfiguration() {
                expireBeforeChecking()
                return
            }
            guard confirmationID == id, foregroundEpoch == epoch, !signingOut, hasCurrentConfiguration() else { return }
            if confirmed, session == .authorized(scope) {
                authorityUntil = now().addingTimeInterval(Self.accessLifetime)
                await rebuild(scope: scope, epoch: epoch)
            } else {
                expireBeforeChecking()
            }
        case .unavailable:
            await retrySession()
        default: return
        }
    }

    /// One existing foreground cadence checks both the configuration and account authority.
    func keepAccessFresh() async {
        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .seconds(Self.reconfirmEvery))
            } catch {
                return
            }
            await activate()
        }
    }
}
