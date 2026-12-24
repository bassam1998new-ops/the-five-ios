import SwiftUI

public struct FiveSheet<Content: View>: View {
    @Binding private var isPresented: Bool
    private let grabber: Bool
    private let content: Content

    public init(
        isPresented: Binding<Bool>,
        grabber: Bool = true,
        @ViewBuilder content: () -> Content
    ) {
        _isPresented = isPresented
        self.grabber = grabber
        self.content = content()
    }

    public var body: some View {
        VStack(spacing: 0) {
            if grabber {
                Capsule()
                    .fill(Color.five.hairline)
                    .frame(width: 36, height: 5)
                    .padding(.top, CGFloat.five.space8)
                    .accessibilityHidden(true)
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .background(Color.five.sheet)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(grabber ? .visible : .hidden)
        #if os(iOS)
            .presentationCornerRadius(FiveRadius.sheetTop)
        #endif
    }
}

public extension View {
    func fiveSheet(
        isPresented: Binding<Bool>,
        grabber: Bool = true,
        @ViewBuilder content: @escaping () -> some View
    ) -> some View {
        sheet(isPresented: isPresented) {
            FiveSheet(isPresented: isPresented, grabber: grabber, content: content)
        }
    }
}
