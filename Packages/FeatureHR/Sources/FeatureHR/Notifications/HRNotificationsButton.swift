import DesignSystem
import SwiftUI

/// The bell for the shell's toolbar. It reads the unread count when it appears and when the list is
/// opened; it does not poll.
public struct HRNotificationsButton: View {
    private let context: HRFeatureContext

    public init(context: HRFeatureContext) {
        self.context = context
    }

    public var body: some View {
        NotificationsBell(context: context)
            .id(context.payslipQuestionStore?.id ?? context.scope.generation)
    }
}

private struct NotificationsBell: View {
    let context: HRFeatureContext

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var model: NotificationsModel
    @State private var isOpen = false

    init(context: HRFeatureContext) {
        self.context = context
        _model = State(initialValue: NotificationsModel(
            api: context.api, scope: context.scope, questionStore: context.payslipQuestionStore, report: context.report
        ))
    }

    var body: some View {
        Button {
            isOpen = true
        } label: {
            Image(systemName: "bell")
                .overlay(alignment: .topTrailing) { badge }
                .frame(minWidth: CGFloat.five.minTapTarget, minHeight: CGFloat.five.minTapTarget)
        }
        .accessibilityLabel(NotificationsCopy.text("title", context.language))
        .accessibilityValue(NotificationsCopy.unread(model.unreadCount, context.language))
        .accessibilityIdentifier("notifications-button")
        .task(id: context.language) { await model.load() }
        .sheet(isPresented: $isOpen) {
            NotificationsSheet(model: model, context: context)
        }
    }

    @ViewBuilder
    private var badge: some View {
        if model.unreadCount > 0 {
            Text(NotificationsCopy.badge(model.unreadCount))
                .font(Font.five.caption.weight(.bold))
                .foregroundStyle(Color.five.onPrimaryAction)
                .padding(.horizontal, CGFloat.five.space4)
                .background(Color.five.destructive, in: Capsule())
                .fixedSize()
                // The bar has a fixed height and cuts off what leaves it. The bell grows with the
                // text, so above the usual size the badge stays level with the top of the bell.
                // The bar caps its own text size, so an accessibility size never reaches this view.
                .dynamicTypeSize(...DynamicTypeSize.large)
                .offset(x: CGFloat.five.space8, y: typeSize > .large ? 0 : -CGFloat.five.space4)
                .accessibilityHidden(true)
        }
    }
}
