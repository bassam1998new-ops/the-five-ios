import SwiftUI

/// What a list shows when it has nothing: one quiet symbol over one sentence.
public struct FiveEmptyRow: View {
    private let systemName: String
    private let text: String

    public init(systemName: String, text: String) {
        self.systemName = systemName
        self.text = text
    }

    public var body: some View {
        VStack(spacing: CGFloat.five.space12) {
            FiveSymbolImage(name: systemName, rendering: .hierarchical)
                .font(.system(size: 36))
                .foregroundStyle(Color.five.brandMark)
            Text(text)
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, CGFloat.five.space20)
    }
}
