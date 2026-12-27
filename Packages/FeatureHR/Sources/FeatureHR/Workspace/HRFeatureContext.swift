import CoreAuth
import CoreContracts
import CoreNetwork
import DesignSystem
import Foundation

/// Everything a feature page may use. It lives exactly as long as one signed-in scope with one set
/// of permissions: when either changes, the shell drops every page and builds new ones.
@MainActor
public struct HRFeatureContext {
    public let scope: SessionScope
    public let api: LiveAPI
    public let space: HRSpace
    public let organizationName: String
    /// The verified employee record of the signed-in person. Nil means no personal records.
    public let employeeID: UUID?
    public let authorityRevision: Int
    /// Pages of the current space this person may open.
    public let destinations: Set<HRSpaceDestination>
    /// Pages of every space this person may open. A notification can belong to the other space.
    public let everywhere: Set<HRSpaceDestination>
    public let features: Set<HRServerFeature>
    /// Actions this person may take beyond opening a page.
    public let capabilities: Set<HRCapability>
    public let language: FiveAppLanguage
    /// Opens a page, changing space when it belongs to the other one. Does nothing for a page the
    /// person may not open.
    public let open: @MainActor (HRSpaceDestination) -> Void
    /// Tell the shell when an answer means the account, its access or the app version changed.
    public let report: @MainActor (APIProblem) -> Void
    public let account: HRAccountActions
    /// The phone's location, camera and face check. Nil in a build without them.
    public let checkin: CheckinDevice?
    /// One current-space store, shared by Requests and the notification toolbar.
    public let payslipQuestionStore: PayslipQuestionStore?
    /// In-memory original shift edit/retry scoped to the current verified space.
    public let shiftTemplateStore: ShiftTemplateStore?
    /// One original interview PATCH intent, shared only within the verified Hiring space.
    public let interviewIntentStore: InterviewIntentStore?
    public let payslipPDFAvailability: PayslipPDFAvailability?
    public let approvalIntentStore: ApprovalIntentStore?
    public let managementRequestArrival: ManagementRequestRoute?
    public let openManagementRequest: @MainActor (ManagementRequestRoute) -> Void
    public let consumeManagementRequest: @MainActor (ManagementRequestRoute) -> Bool
    public let requestedPayslipID: UUID?
    public let consumeRequestedPayslip: @MainActor (UUID) -> Bool
    public let notePayslipSelection: @MainActor (UUID?) -> Void
    private let admission: @MainActor () -> Bool
    private let retirement: HRFeatureRetirement?
    private let configurationRefresh: @MainActor () async -> Void

    public init(
        scope: SessionScope, api: LiveAPI, space: HRSpace, organizationName: String, employeeID: UUID?,
        destinations: Set<HRSpaceDestination>, everywhere: Set<HRSpaceDestination>? = nil,
        features: Set<HRServerFeature>, capabilities: Set<HRCapability> = [], language: FiveAppLanguage,
        open: @escaping @MainActor (HRSpaceDestination) -> Void,
        report: @escaping @MainActor (APIProblem) -> Void, account: HRAccountActions,
        checkin: CheckinDevice? = nil, payslipQuestionStore: PayslipQuestionStore? = nil,
        shiftTemplateStore: ShiftTemplateStore? = nil, interviewIntentStore: InterviewIntentStore? = nil,
        authorityRevision: Int = 0,
        admission: @escaping @MainActor () -> Bool = { true }, retirement: HRFeatureRetirement? = nil,
        refreshConfiguration: @escaping @MainActor () async -> Void = {},
        payslipPDFAvailability: PayslipPDFAvailability? = nil, approvalIntentStore: ApprovalIntentStore? = nil,
        managementRequestArrival: ManagementRequestRoute? = nil,
        openManagementRequest: @escaping @MainActor (ManagementRequestRoute) -> Void = { _ in },
        consumeManagementRequest: @escaping @MainActor (ManagementRequestRoute) -> Bool = { _ in true },
        requestedPayslipID: UUID? = nil, consumeRequestedPayslip: @escaping @MainActor (UUID) -> Bool = { _ in true },
        notePayslipSelection: @escaping @MainActor (UUID?) -> Void = { _ in }
    ) {
        self.scope = scope
        self.api = api
        self.space = space
        self.organizationName = organizationName
        self.employeeID = employeeID
        self.authorityRevision = authorityRevision
        self.destinations = destinations
        self.everywhere = everywhere ?? destinations
        self.features = features
        self.capabilities = capabilities
        self.language = language
        self.open = open
        self.report = report
        self.account = account
        self.checkin = checkin
        self.payslipQuestionStore = payslipQuestionStore
        self.shiftTemplateStore = shiftTemplateStore
        self.interviewIntentStore = interviewIntentStore
        self.payslipPDFAvailability = payslipPDFAvailability
        self.approvalIntentStore = approvalIntentStore
        self.managementRequestArrival = managementRequestArrival
        self.openManagementRequest = openManagementRequest
        self.consumeManagementRequest = consumeManagementRequest
        self.requestedPayslipID = requestedPayslipID
        self.consumeRequestedPayslip = consumeRequestedPayslip
        self.notePayslipSelection = notePayslipSelection
        self.admission = admission
        self.retirement = retirement
        configurationRefresh = refreshConfiguration
    }

    public var isArabic: Bool {
        language == .arabic
    }

    /// A captured page is current only while its original root and route lease are admitted.
    /// This is an observation, not a server permission or a mutation of the shell.
    public func isCurrent() -> Bool {
        retirement?.isRetired != true && admission()
    }

    /// Register a weak model callback once outside view evaluation. A known retired lease calls it immediately.
    @discardableResult
    public func onRetirement(_ action: @escaping @MainActor () -> Void) -> UUID? {
        guard isCurrent() else {
            action()
            return nil
        }
        return retirement?.register(action)
    }

    public func removeRetirement(_ id: UUID) {
        retirement?.remove(id)
    }

    /// A current feature can request the same root configuration check, not publish its own flags.
    public func refreshConfiguration() async {
        guard isCurrent() else { return }
        await configurationRefresh()
    }

    /// For a part inside a page. A whole page is already gated by the catalogue.
    public func has(_ feature: HRServerFeature) -> Bool {
        isCurrent() && features.contains(feature)
    }

    public func can(_ destination: HRSpaceDestination) -> Bool {
        isCurrent() && destinations.contains(destination)
    }

    public func may(_ capability: HRCapability) -> Bool {
        isCurrent() && capabilities.contains(capability)
    }
}

/// One root-owned, one-shot lifetime. Retirement never affects a replacement lease.
@MainActor
public final class HRFeatureRetirement {
    public let id = UUID()
    public private(set) var isRetired = false
    private var callbacks: [UUID: @MainActor () -> Void] = [:]

    public init() {}

    fileprivate func register(_ action: @escaping @MainActor () -> Void) -> UUID? {
        guard !isRetired else {
            action()
            return nil
        }
        let id = UUID()
        callbacks[id] = action
        return id
    }

    fileprivate func remove(_ id: UUID) {
        callbacks.removeValue(forKey: id)
    }

    public func retire() {
        guard !isRetired else { return }
        isRetired = true
        let actions = callbacks.values
        callbacks.removeAll()
        for action in actions {
            action()
        }
    }
}

/// What the account page may ask of the app itself.
@MainActor
public struct HRAccountActions {
    public let setLanguage: @MainActor (FiveAppLanguage) -> Void
    /// Clears this device first, so it also works after the account was deleted.
    public let signOut: @MainActor () -> Void
    public let appearance: AppAppearance
    public let setAppearance: @MainActor (AppAppearance) -> Void
    /// Nil when this build cannot lock the screen.
    public let screenLock: ScreenLockModel?
    /// Emails a password link. Throws `AuthWorkflowFailure`.
    public let sendPasswordLink: (@MainActor (String) async throws -> Void)?
    /// The app presents deletion at its root so retiring the workspace cannot hide a receipt.
    public let openDeletion: (@MainActor () -> Void)?

    public init(
        setLanguage: @escaping @MainActor (FiveAppLanguage) -> Void,
        signOut: @escaping @MainActor () -> Void,
        appearance: AppAppearance = .system,
        setAppearance: @escaping @MainActor (AppAppearance) -> Void = { _ in },
        screenLock: ScreenLockModel? = nil,
        sendPasswordLink: (@MainActor (String) async throws -> Void)? = nil,
        openDeletion: (@MainActor () -> Void)? = nil
    ) {
        self.setLanguage = setLanguage
        self.signOut = signOut
        self.appearance = appearance
        self.setAppearance = setAppearance
        self.screenLock = screenLock
        self.sendPasswordLink = sendPasswordLink
        self.openDeletion = openDeletion
    }
}
