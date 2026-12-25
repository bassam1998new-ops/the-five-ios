import CoreContracts
import CoreNetwork
import DesignSystem
import SwiftUI

public struct HRSpaceDestinationLink: Sendable, Hashable {
    public let destination: HRSpaceDestination
    public let titleKey: String
    public let symbol: String
}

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
                EmployeeHomeLinks(links: model.links, context: context)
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
        Text(home("home.greeting").replacingOccurrences(of: "%@", with: context.organizationName))
            .font(Font.five.cardTitle)
            .foregroundStyle(Color.five.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("home-greeting")
    }

    private var unlinked: some View {
        EmployeeCard(title: FiveLocalization.text("space.sharedHome", language: context.language)) {
            EmployeeNote(text: FiveLocalization.text("space.unlinkedNotice", language: context.language))
        }
        .accessibilityIdentifier("home-unlinked")
    }

    @ViewBuilder
    private var cards: some View {
        if let today = model.todayAttendance {
            HomeTodayCard(today: today, copy: AttendanceCopy(language: context.language))
        }
        if model.showsLeave {
            HomeLeaveCard(model: model, copy: copy)
            HomeBalanceCard(model: model, copy: copy)
            // A failed read of the types is explained inside the form, so the button stays.
            if model.leave.types.value?.isEmpty != true {
                FiveButton(copy.text("request.action")) { isAsking = true }
                    .accessibilityIdentifier("home-request-leave")
            }
        }
        if model.showsPayslips {
            HomePayslipCard(model: model, copy: payCopy)
        }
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
