import CoreContracts
import CoreNetwork
import SwiftUI

/// The screen of every page in the catalogue.
@MainActor
public enum HRFeaturePages {
    @ViewBuilder
    public static func page(
        _ destination: HRSpaceDestination, context: HRFeatureContext, checkinFlow: CheckinFlowStore? = nil,
        personDossierAdmission: PersonDossierAdmission? = nil, billingAdmission: BillingAdmission? = nil
    ) -> some View {
        switch destination {
        case .employee(.home): EmployeeHomeView(context: context)
        case .employee(.leave): LeaveView(context: context)
        case .employee(.payslips): PayslipsView(context: context)
        case .management(.home): ManagementHomePage(context: context)
        case .management(.requests): ApprovalsPage(source: .inbox, context: context)
        case .management(.leaves): ApprovalsPage(source: .teamLeave, context: context)
        case .employee(.attendance): MyAttendancePage(context: context)
        case .employee(.requests): MyRequestsPage(context: context)
        case .employee(.documents): DocumentsPage(context: context, audience: .mine)
        case .management(.documents): DocumentsPage(context: context, audience: .everyone)
        case .management(.attendance): TeamAttendancePage(context: context, templates: context.shiftTemplateStore)
        case .management(.workplaces): PlacesPage(context: context)
        case .management(.finance): FinancePage(context: context)
        case .management(.reports): ReportsPage(context: context)
        case .management(.audit): AuditLogPage(context: context)
        case .employee(.me), .management(.profile): AccountPage(context: context)
        case .management(.people):
            if let personDossierAdmission, personDossierAdmission.isCurrent {
                PeopleView(context: context, dossier: personDossierAdmission)
            } else {
                LiveProblemView(problem: APIProblem(.denied), language: context.language, retry: {})
            }
        case .management(.hiringPipeline): PipelinePage(context: context)
        case .management(.candidates): CandidatesPage(context: context)
        case .management(.roles): RolesPage(context: context)
        case .management(.hiringLinks): HiringLinksPage(context: context)
        case .management(.tasks): TasksPage(context: context)
        case .management(.projects): ProjectsPage(context: context)
        case .management(.calendar): CalendarPage(context: context)
        case .management(.assets): AssetsPage(context: context)
        case .management(.settings): CompanyPage(context: context, billingAdmission: billingAdmission)
        case .management(.support): SupportPage(context: context)
        case .management(.updates): ReleaseNotesPage(context: context)
        case .management(.payrollOverview): PayrollOverviewPage(context: context)
        case .management(.payrollRuns): PayrollRunsListPage(context: context)
        case .management(.payrollHistory): PayrollRunsListPage(context: context, fixed: .paid)
        case .management(.payrollEmployees): PayrollEmployeesListPage(context: context)
        case .management(.payrollSettings): PayrollSettingsPage(context: context)
        case .management(.dina): DinaPage(context: context)
        case .management(.automations): AutomationsPage(context: context)
        case .employee(.checkIn):
            if let device = context.checkin {
                CheckinPage(context: context, device: device, flow: checkinFlow)
                    .id(checkinFlow?.id ?? context.scope.generation)
            }
        }
    }
}
