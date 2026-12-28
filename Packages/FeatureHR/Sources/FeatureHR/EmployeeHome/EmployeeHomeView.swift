import CoreContracts
import CoreNetwork
import DesignSystem
import SwiftUI

public struct EmployeeHomeView<Bell: View>: View {
    @State private var model: EmployeeHomeModel
    @State private var isAsking = false
    private let bell: Bell

    public init(context: HRFeatureContext, @ViewBuilder bell: () -> Bell) {
        _model = State(initialValue: EmployeeHomeModel(context: context))
        self.bell = bell()
    }

    private var context: HRFeatureContext {
        model.context
    }

    private var copy: LeaveCopy {
        LeaveCopy(language: context.language)
    }

    private var payCopy: PayslipsCopy {
        PayslipsCopy(language: context.language)
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: CGFloat.five.space16) {
                greeting
                if model.isLinked {
                    cards
                } else {
                    unlinked
                }
                EmployeeHomeLinks(links: otherLinks, context: context)
            }
            .padding(CGFloat.five.screenMargin)
        }
        .background(Color.five.canvas)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { bell }
            if model.showsPayslips {
                ToolbarItem(placement: .primaryAction) { AmountPrivacyButton(copy: payCopy) }
            }
        }
        .task { await model.load() }
        .refreshable { await model.load() }
        .sheet(isPresented: $isAsking) {
            LeaveRequestForm(model: model.leave, onOpen: { _ in context.open(.employee(.leave)) })
        }
    }

    private var greeting: some View {
        FivePageHeader(home("home.welcome"), subtitle: context.organizationName)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(home("home.greeting").replacingOccurrences(of: "%@", with: context.organizationName))
            .accessibilityIdentifier("home-greeting")
    }

    private var unlinked: some View {
        EmployeeBoardCard(title: FiveLocalization.text("space.sharedHome", language: context.language)) {
            EmployeeNote(text: FiveLocalization.text("space.unlinkedNotice", language: context.language))
        }
        .accessibilityIdentifier("home-unlinked")
    }

    @ViewBuilder
    private var cards: some View {
        if model.showsToday {
            HomeTodayCard(model: model, copy: AttendanceCopy(language: context.language))
        }
        if model.links.contains(.employee(.checkIn)) {
            EmployeeHomeLink(destination: .employee(.checkIn), context: context)
        }
        if model.workday.isAdmitted {
            let attendanceCopy = AttendanceCopy(language: context.language)
            EmployeeBoardCard(title: attendanceCopy("workday.title"), symbol: "calendar") {
                OwnWorkdayView(model: model.workday, copy: attendanceCopy)
            }
        }
        if model.showsLeave {
            HomeLeaveCard(model: model, copy: copy)
            HomeBalanceCard(model: model, copy: copy) { isAsking = true }
        }
        if model.showsPayslips {
            HomePayslipCard(model: model, copy: payCopy)
        }
    }

    private var otherLinks: [HRSpaceDestination] {
        // Check-in stays an admitted route, not a new Home mutation.
        model.links.filter { !model.isLinked || $0 != .employee(.checkIn) }
    }

    private func home(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: context.language, table: "EmployeeHome")
    }
}

public extension EmployeeHomeView where Bell == EmptyView {
    init(context: HRFeatureContext) {
        self.init(context: context) { EmptyView() }
    }
}
