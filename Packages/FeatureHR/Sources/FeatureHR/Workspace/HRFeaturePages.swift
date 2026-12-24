import CoreContracts
import SwiftUI

/// The one list of pages that exist. A page missing from `implemented` never becomes a tab, a row or
/// a link, whatever the person's permissions are.
@MainActor
public enum HRFeaturePages {
    public static let implemented: Set<HRSpaceDestination> = [
        .employee(.home), .employee(.leave), .employee(.payslips),
        .management(.home), .management(.requests), .management(.leaves),
    ]

    @ViewBuilder
    public static func page(_ destination: HRSpaceDestination, context: HRFeatureContext) -> some View {
        switch destination {
        case .employee(.home): EmployeeHomeView(context: context)
        case .employee(.leave): LeaveView(context: context)
        case .employee(.payslips): PayslipsView(context: context)
        case .management(.home): ManagementHomePage(context: context)
        case .management(.requests): ApprovalsPage(source: .inbox, context: context)
        case .management(.leaves): ApprovalsPage(source: .teamLeave, context: context)
        default:
            EmptyView()
        }
    }
}
