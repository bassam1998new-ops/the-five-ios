#if DEBUG
import CoreAuth
import CoreContracts
import CoreNetwork
import DesignSystem
import FeatureHR
import Foundation
import SwiftUI

/// One retained feature composition for the exact synthetic shell session.
/// Each selected presentation lease gets its own checked provider and model admission.
@MainActor
final class HRSpaceReviewFeatures {
    private let authorization: any SessionAuthorizationProviding
    private let managementSource: ManagementReviewFixture
    private var language: FiveAppLanguage
    private var activeContext: HRSpaceFeatureContext?
    private var managementModel: ManagementReadModel?
    private var employeeModel: EmployeeSelfServiceModel?
    private var hiringModel: HiringWorkToolsReadModel?
    private var payrollModel: PayrollBusinessModel?
    private var billingModel: PayrollBusinessModel?
    private var billingGrant: PayrollBusinessGrant?
    private var dinaModel: DinaWorkspaceModel?
    var onAuthorityConflict: @MainActor () -> Void = {}

    init(authorization: any SessionAuthorizationProviding, language: FiveAppLanguage) {
        self.authorization = authorization
        self.language = language
        managementSource = ManagementReviewFixture(accounts: [
            ManagementReviewAccount(
                context: HRSpaceReviewAccount.managementOnly.context,
                sample: .workforce,
                recordNamespace: 31
            ),
            ManagementReviewAccount(
                context: HRSpaceReviewAccount.linked.context,
                sample: .workforce,
                recordNamespace: 32
            ),
            ManagementReviewAccount(
                context: HRSpaceReviewAccount.limited.context,
                sample: .limited,
                recordNamespace: 33
            ),
        ])
    }

    /// Exact account and explicit synthetic plan, independent of the selected route.
    func plan(for scope: SessionScope) -> HRSpaceReviewPlan? {
        guard let account = HRSpaceReviewAccount.allCases.first(where: { $0.matches(scope) }) else { return nil }
        return HRSpaceReviewPlan(account: account, management: managementSource.grants(for: scope))
    }

    func accessChanged(_ context: HRSpaceFeatureContext?) {
        if let context, activeContext == context {
            return
        }
        retire()
        guard let context, let plan = plan(for: context.scope), plan.permits(context.destination) else { return }
        let admitted: Bool = switch context.destination {
        case let .employee(destination):
            admitEmployee(destination, context: context, plan: plan)
        case let .management(destination):
            admitManagement(destination, context: context, plan: plan)
        }
        if admitted {
            activeContext = context
        }
    }

    func changeLanguage(_ next: FiveAppLanguage) {
        guard next != language else { return }
        language = next
        // These review sources contain explicitly localized synthetic data. Other sources
        // return domain values and use the selected language in their views.
        guard let context = activeContext, case let .management(destination) = context.destination else { return }
        if destination.reviewWorkToolsSurface != nil || destination == .dina {
            retire()
            accessChanged(context)
        }
    }

    private func retire() {
        managementModel?.setAccess(scope: nil)
        employeeModel?.retire()
        hiringModel?.setAccess(nil)
        payrollModel?.setAccess(scope: nil)
        billingModel?.setAccess(scope: nil)
        dinaModel?.setAccess(nil)
        activeContext = nil
        managementModel = nil
        employeeModel = nil
        hiringModel = nil
        payrollModel = nil
        billingModel = nil
        billingGrant = nil
        dinaModel = nil
    }

    private func admitEmployee(
        _ destination: EmployeeSpaceDestination,
        context: HRSpaceFeatureContext,
        plan: HRSpaceReviewPlan
    ) -> Bool {
        let employeeID: UUID?
        switch context.employeeIdentity {
        case let .linked(subject):
            guard plan.account.employeeID == subject else { return false }
            if context.destination.requiresVerifiedEmployee, context.ownEmployeeID != subject {
                return false
            }
            employeeID = subject
        case .unlinked:
            guard plan.account.employeeID == nil, !context.destination.requiresVerifiedEmployee else { return false }
            employeeID = nil
        case .unknown: return false
        }
        // Existing scoped Home/Leave views are owned by the platform's EmployeeReadModel.
        if destination == .home || destination == .leave {
            return true
        }
        guard let grants = plan.employeeGrants(for: destination),
              let api = EmployeeSelfServiceReviewFixture.makeAPI(
                  scope: context.scope, ownEmployeeID: employeeID, authorization: authorization
              )
        else { return false }
        let model = EmployeeSelfServiceModel(
            api: api,
            authorization: authorization,
            onAuthorityConflict: { [weak self] in
                self?.onAuthorityConflict()
            }
        )
        model.setAccess(scope: context.scope, ownEmployeeID: employeeID, grants: grants)
        employeeModel = model
        return true
    }

    private func admitManagement(
        _ destination: ManagementSpaceDestination,
        context: HRSpaceFeatureContext,
        plan: HRSpaceReviewPlan
    ) -> Bool {
        let workforceRoutes: Set<ManagementSpaceDestination> = [.home, .requests, .people]
        if workforceRoutes.contains(destination), let grants = plan.management {
            let model = ManagementReadModel(api: managementSource, authorization: authorization)
            model.setAccess(scope: context.scope, grants: grants)
            managementModel = model
            return true
        }
        if let surface = destination.reviewWorkToolsSurface, plan.workTools.contains(surface) {
            let fixture = HiringWorkToolsFixture(
                scope: context.scope, authorityRevision: context.authorityRevision,
                navigationEpoch: context.navigationEpoch, surface: surface, arabic: language == .arabic
            )
            let model = HiringWorkToolsReadModel(api: fixture.api, authorization: authorization)
            model.setAccess(fixture.access)
            hiringModel = model
            return true
        }
        if let area = destination.reviewPayrollArea, case .organizationRead = plan.payroll[area] {
            admitPayroll(area, context: context, plan: plan)
            return true
        }
        if destination == .dina {
            return admitDina(context: context, plan: plan)
        }
        return false
    }

    private func admitPayroll(
        _ area: PayrollBusinessArea, context: HRSpaceFeatureContext, plan: HRSpaceReviewPlan
    ) {
        let model = PayrollBusinessModel(
            api: PayrollBusinessReviewSource(scope: context.scope, authorityRevision: context.authorityRevision),
            authorization: authorization
        )
        model.setAccess(
            scope: context.scope, grants: PayrollBusinessGrants([area: plan.payroll[area]]),
            authorityRevision: context.authorityRevision
        )
        payrollModel = model
        if area == .companySettings, case .organizationRead = plan.payroll[.billing] {
            let billing = PayrollBusinessModel(
                api: PayrollBusinessReviewSource(
                    scope: context.scope,
                    authorityRevision: context.authorityRevision
                ),
                authorization: authorization
            )
            billingModel = billing
            billingGrant = plan.payroll[.billing]
        }
    }

    private func admitDina(context: HRSpaceFeatureContext, plan: HRSpaceReviewPlan) -> Bool {
        guard let grants = plan.dina,
              let model = DinaWorkspaceModel.reviewFixture(
                  authorization: authorization, scope: context.scope, language: language
              )
        else { return false }
        model.setAccess(DinaReadAdmission(
            scope: context.scope, authorityRevision: context.authorityRevision,
            navigationEpoch: context.navigationEpoch, grants: grants
        ))
        dinaModel = model
        return true
    }
}

extension HRSpaceReviewFeatures {
    /// Reject an out-of-date builder even when the same account is still signed in.
    func view(for context: HRSpaceFeatureContext, shell: AppShellModel) -> AnyView? {
        guard activeContext == context, shell.spaceFeatureContext(for: context.destination) == context else {
            return nil
        }
        switch context.destination {
        case let .employee(destination):
            return employeeView(destination, context: context, shell: shell)
        case let .management(destination):
            return managementView(destination, context: context, shell: shell)
        }
    }

    private func employeeView(
        _ destination: EmployeeSpaceDestination,
        context: HRSpaceFeatureContext,
        shell: AppShellModel
    ) -> AnyView? {
        switch destination {
        case .home, .leave:
            AnyView(HRSpaceReviewContent(model: shell, context: context))
        case .attendance:
            employeeModel.map { AnyView(EmployeeAttendanceReadView(model: $0, language: shell.language)) }
        case .payslips:
            employeeModel.map { AnyView(EmployeePayslipsReadView(model: $0, language: shell.language)) }
        case .documents:
            employeeModel.map { AnyView(EmployeeDocumentsReadView(model: $0, language: shell.language)) }
        case .me:
            employeeModel.map { AnyView(EmployeeMeReadView(model: $0, language: shell.language)) }
        case .checkIn: nil
        }
    }

    private func managementView(
        _ destination: ManagementSpaceDestination,
        context: HRSpaceFeatureContext,
        shell: AppShellModel
    ) -> AnyView? {
        switch destination {
        case .home:
            return managementModel.map { model in
                AnyView(ManagementHomeView(
                    model: model, language: shell.language,
                    onOpenRequests: { shell.openSpaceDestination(.management(.requests)) },
                    onOpenPeople: { shell.openSpaceDestination(.management(.people)) }
                ))
            }
        case .requests:
            return managementModel.map { AnyView(ManagementRequestsView(model: $0, language: shell.language)) }
        case .people:
            return managementModel.map { AnyView(ManagementPeopleView(model: $0, language: shell.language)) }
        case .dina:
            return dinaModel.map { AnyView(DinaWorkspaceView(model: $0, language: shell.language)) }
        default:
            if destination.reviewWorkToolsSurface != nil, let hiringModel {
                return AnyView(HiringWorkToolsReadScreen(model: hiringModel, arabic: shell.language == .arabic))
            }
            if let area = destination.reviewPayrollArea, let payrollModel {
                return payrollView(model: payrollModel, area: area, context: context, shell: shell)
            }
            return nil
        }
    }

    private func payrollView(
        model: PayrollBusinessModel,
        area: PayrollBusinessArea,
        context: HRSpaceFeatureContext,
        shell: AppShellModel
    ) -> AnyView {
        let view = PayrollBusinessReadView(model: model, area: area, arabic: shell.language == .arabic)
        guard area == .companySettings, let billingModel, let billingGrant else { return AnyView(view) }
        return AnyView(view.toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    HRSpaceBillingReviewPage(model: billingModel, context: context, grant: billingGrant, shell: shell)
                } label: {
                    Text(FiveLocalization.text("space.route.billing", language: shell.language))
                        .frame(minHeight: CGFloat.five.minTapTarget)
                }
                .accessibilityIdentifier("business-open-billing")
            }
        })
    }
}

/// Billing is a feature-local read lease checked at entry and retired on Back/disappearance.
@MainActor
private struct HRSpaceBillingReviewPage: View {
    let model: PayrollBusinessModel
    let context: HRSpaceFeatureContext
    let grant: PayrollBusinessGrant
    let shell: AppShellModel
    @State private var admitted = false
    @State private var unavailable = false
    @State private var entryTicket: UUID?

    var body: some View {
        Group {
            if admitted {
                PayrollBusinessReadView(model: model, area: .billing, arabic: shell.language == .arabic)
            } else if unavailable {
                HRSpaceFeatureUnavailableView(language: shell.language)
            } else {
                ProgressView(FiveLocalization.text("common.loading", language: shell.language))
            }
        }
        .navigationTitle(FiveLocalization.text("space.route.billing", language: shell.language))
        .task {
            let ticket = UUID()
            entryTicket = ticket
            let current = await shell.isCurrentSpaceContext(context)
            guard entryTicket == ticket, !Task.isCancelled else { return }
            guard context.destination == .management(.settings), current,
                  case .organizationRead = grant
            else {
                model.setAccess(scope: nil)
                unavailable = true
                return
            }
            model.setAccess(
                scope: context.scope, grants: PayrollBusinessGrants([.billing: grant]),
                authorityRevision: context.authorityRevision
            )
            admitted = true
        }
        .onDisappear {
            entryTicket = nil
            admitted = false
            unavailable = false
            model.setAccess(scope: nil)
        }
    }
}
#endif
