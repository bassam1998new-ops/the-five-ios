#if DEBUG
import CoreAuth
import CoreContracts
import CoreEntitlements
import CoreNetwork
import FeatureHR

/// Explicit source-side decisions for disposable review accounts, not role defaults.
/// A route is projected from these independent data/space grants and implemented bindings.
struct HRSpaceReviewPlan {
    let account: HRSpaceReviewAccount
    let management: ManagementReadGrants?
    let selfService: EmployeeSelfServiceGrants?
    let workTools: Set<HiringWorkToolsSurface>
    let payroll: PayrollBusinessGrants
    let dina: DinaReadGrants?

    init(account: HRSpaceReviewAccount, management: ManagementReadGrants?) {
        self.account = account
        self.management = management
        switch account {
        case .employeeOnly, .linked:
            selfService = EmployeeSelfServiceGrants(
                attendance: .granted, payslips: .granted, documents: .granted, profile: .employeeDetails
            )
        case .limited, .limitedOnly:
            selfService = EmployeeSelfServiceGrants(
                attendance: .unknown, payslips: .unknown, documents: .unknown, profile: .accountOnly
            )
        case .managementOnly, .noSpaces:
            selfService = nil
        }
        switch account {
        case .managementOnly:
            workTools = Self.reviewWorkTools
            payroll = Self.reviewPayroll(aggregateAmounts: true, includeBilling: true)
            dina = DinaReadGrants(history: .granted, artifacts: .granted, approvalRecords: .granted)
        case .linked:
            workTools = Self.reviewWorkTools
            payroll = Self.reviewPayroll(aggregateAmounts: false, includeBilling: false)
            dina = DinaReadGrants(history: .granted, artifacts: .granted, approvalRecords: .denied)
        case .employeeOnly, .limited, .limitedOnly, .noSpaces:
            workTools = []
            payroll = .unknown
            dina = nil
        }
    }

    /// Only real bound read views enter the fixture policy. Held mutation, pipeline,
    /// full Check-In, top-level billing, and other unfinished operations do not create destinations.
    static let implementedRoutes: Set<HRSpaceDestination> = {
        let primary: Set<ManagementSpaceDestination> = [.home, .requests, .people, .dina]
        let management = ManagementSpaceDestination.allCases.filter { destination in
            primary.contains(destination)
                || destination.reviewWorkToolsSurface != nil || destination.reviewPayrollArea != nil
        }.map(HRSpaceDestination.management)
        let employee: [HRSpaceDestination] = [
            .employee(.home), .employee(.attendance), .employee(.payslips),
            .employee(.leave), .employee(.documents), .employee(.me),
        ]
        return Set(management + employee)
    }()

    var spaceGrants: [HRSpaceGrant] {
        var grants: [HRSpaceGrant] = []
        if let management, management.home == .granted {
            var routes: Set<HRSpaceDestination> = [.management(.home)]
            if case .granted = management.approvals {
                routes.insert(.management(.requests))
            }
            if case .granted = management.people {
                routes.insert(.management(.people))
            }
            for destination in ManagementSpaceDestination.allCases {
                if let surface = destination.reviewWorkToolsSurface, workTools.contains(surface) {
                    routes.insert(.management(destination))
                }
                if let area = destination.reviewPayrollArea, case .organizationRead = payroll[area] {
                    routes.insert(.management(destination))
                }
            }
            if let dina, dina.history == .granted || dina.artifacts == .granted || dina.approvalRecords == .granted {
                routes.insert(.management(.dina))
            }
            grants.append(HRSpaceGrant(space: .management, access: .granted, destinations: routes))
        }
        if let selfService, let employeeID = account.employeeID {
            var routes: Set<HRSpaceDestination> = []
            if account.employeeReadGrants.home == .granted {
                routes.insert(.employee(.home))
            }
            if case .granted = account.employeeReadGrants.leave {
                routes.insert(.employee(.leave))
            }
            if selfService.attendance == .granted {
                routes.insert(.employee(.attendance))
            }
            if selfService.payslips == .granted {
                routes.insert(.employee(.payslips))
            }
            if selfService.documents == .granted {
                routes.insert(.employee(.documents))
            }
            if selfService.profile == .employeeDetails || selfService.profile == .accountOnly {
                routes.insert(.employee(.me))
            }
            grants.append(HRSpaceGrant(
                space: .employee, access: .granted, destinations: routes,
                employeeIdentity: .linked(employeeID: employeeID)
            ))
        } else if let selfService, selfService.profile == .accountOnly,
                  account == .limited || account == .limitedOnly
        {
            // Explicit shared Work Space fixture, never a substitute personal employee scope.
            grants.append(HRSpaceGrant(
                space: .employee, access: .granted, destinations: [.employee(.home), .employee(.me)],
                employeeIdentity: .unlinked, organizationPulseAccess: .denied
            ))
        }
        return grants
    }

    func permits(_ destination: HRSpaceDestination) -> Bool {
        Self.implementedRoutes.contains(destination) && spaceGrants.contains {
            $0.access == .granted && $0.destinations.contains(destination)
        }
    }

    /// Narrow the model to the selected own domain, with no grant from the route itself.
    func employeeGrants(for destination: EmployeeSpaceDestination) -> EmployeeSelfServiceGrants? {
        guard let selfService else { return nil }
        switch destination {
        case .home, .leave, .checkIn: return nil
        case .attendance where selfService.attendance == .granted:
            return EmployeeSelfServiceGrants(
                attendance: selfService.attendance, payslips: .unknown, documents: .unknown, profile: .unknown
            )
        case .payslips where selfService.payslips == .granted:
            return EmployeeSelfServiceGrants(
                attendance: .unknown, payslips: selfService.payslips, documents: .unknown, profile: .unknown
            )
        case .documents where selfService.documents == .granted:
            return EmployeeSelfServiceGrants(
                attendance: .unknown, payslips: .unknown, documents: selfService.documents, profile: .unknown
            )
        case .me where selfService.profile == .employeeDetails || selfService.profile == .accountOnly:
            return EmployeeSelfServiceGrants(
                attendance: .unknown, payslips: .unknown, documents: .unknown, profile: selfService.profile
            )
        default: return nil
        }
    }

    private static let reviewWorkTools: Set<HiringWorkToolsSurface> = [
        .projects, .tasks, .calendar, .assets, .roles, .candidates,
    ]

    private static func reviewPayroll(aggregateAmounts: Bool, includeBilling: Bool) -> PayrollBusinessGrants {
        // These are explicit, per-area synthetic organization read decisions. They confer
        // no actual permissions or write actions, and never grant individual pay or bank data.
        var decisions: [PayrollBusinessArea: PayrollBusinessGrant] = [
            .payrollOverview: .organizationRead(aggregateAmounts: aggregateAmounts),
            .payrollEmployees: .organizationRead(aggregateAmounts: false),
            .payrollRuns: .organizationRead(aggregateAmounts: aggregateAmounts),
            .payrollHistory: .organizationRead(aggregateAmounts: aggregateAmounts),
            .payrollSettings: .organizationRead(aggregateAmounts: false),
            .finance: .organizationRead(aggregateAmounts: aggregateAmounts),
            .reports: .organizationRead(aggregateAmounts: false),
            .audit: .organizationRead(aggregateAmounts: false),
            .companySettings: .organizationRead(aggregateAmounts: false),
        ]
        // Billing is a distinct positively granted feature-local read, never implied by Settings.
        if includeBilling {
            decisions[.billing] = .organizationRead(aggregateAmounts: aggregateAmounts)
        }
        return PayrollBusinessGrants(decisions)
    }
}

extension ManagementSpaceDestination {
    var reviewWorkToolsSurface: HiringWorkToolsSurface? {
        switch self {
        case .projects: .projects
        case .tasks: .tasks
        case .calendar: .calendar
        case .assets: .assets
        case .roles: .roles
        case .candidates: .candidates
        default: nil
        }
    }

    var reviewPayrollArea: PayrollBusinessArea? {
        switch self {
        case .payrollOverview: .payrollOverview
        case .payrollEmployees: .payrollEmployees
        case .payrollRuns: .payrollRuns
        case .payrollHistory: .payrollHistory
        case .payrollSettings: .payrollSettings
        case .finance: .finance
        case .reports: .reports
        case .audit: .audit
        case .settings: .companySettings
        default: nil
        }
    }
}
#endif
