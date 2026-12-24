import SwiftUI

public enum DinaMessageRole: Sendable {
    case user
    case assistant
}

public struct DinaMessage: View {
    private let role: DinaMessageRole
    private let text: String

    public init(role: DinaMessageRole, text: String) {
        self.role = role
        self.text = text
    }

    public var body: some View {
        switch role {
        case .user:
            userBubble
        case .assistant:
            assistantMessage
        }
    }

    private var userBubble: some View {
        HStack {
            Spacer(minLength: 48)
            Text(text)
                .font(Font.five.body)
                .foregroundStyle(Color.five.onPrimaryAction)
                .padding(.horizontal, CGFloat.five.space16)
                .padding(.vertical, CGFloat.five.space12)
                .background(Color.five.primaryAction, in: userShape)
        }
        .accessibilityLabel(text)
    }

    private var assistantMessage: some View {
        HStack(alignment: .top, spacing: CGFloat.five.space8) {
            DinaOrb(size: .tab)
            Text(text)
                .font(Font.five.body)
                .foregroundStyle(Color.five.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(text)
    }

    private var userShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: 24,
            bottomLeadingRadius: 24,
            bottomTrailingRadius: 8,
            topTrailingRadius: 24,
            style: .continuous
        )
    }
}
