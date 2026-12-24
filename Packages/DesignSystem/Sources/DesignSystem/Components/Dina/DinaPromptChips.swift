import SwiftUI

public struct DinaPromptChips: View {
    private let prompts: [String]
    private let onSelect: (String) -> Void

    public init(prompts: [String], onSelect: @escaping (String) -> Void) {
        self.prompts = prompts
        self.onSelect = onSelect
    }

    public var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: CGFloat.five.space8) {
                ForEach(prompts, id: \.self) { prompt in
                    Button(prompt) {
                        onSelect(prompt)
                    }
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.ink)
                    .padding(.horizontal, CGFloat.five.space12)
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .background(Color.five.surface, in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(Color.five.hairline, lineWidth: 1)
                    }
                    .accessibilityLabel(prompt)
                }
            }
        }
    }
}
