import SwiftUI

public struct ScreenContainer<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        content
            .foregroundStyle(Color.five.ink)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.five.canvas)
    }
}
