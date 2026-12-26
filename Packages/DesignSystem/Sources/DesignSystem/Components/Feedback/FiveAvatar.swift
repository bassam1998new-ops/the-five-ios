import SwiftUI

public enum FiveAvatarSize: Sendable {
    case small
    case medium
    case large

    public var points: CGFloat {
        switch self {
        case .small:
            30
        case .medium:
            40
        case .large:
            48
        }
    }
}

public struct FiveAvatar: View {
    private let initials: String
    private let size: FiveAvatarSize

    public init(initials: String, size: FiveAvatarSize = .medium) {
        self.initials = initials
        self.size = size
    }

    public var body: some View {
        Text(initials)
            .font(Font.five.caption.weight(.semibold))
            // The circle does not grow, so its letters must not either. The name is next to it.
            .dynamicTypeSize(...DynamicTypeSize.large)
            .foregroundStyle(Color.five.onPrimaryAction)
            .frame(width: size.points, height: size.points)
            .background(Color.five.avatarInitials, in: Circle())
            .accessibilityLabel(initials)
    }
}

public struct FiveAvatarStack: View {
    private let initials: [String]
    private let extraCount: Int
    private let size: FiveAvatarSize
    private let extraLabel: String

    public init(
        initials: [String],
        extraCount: Int = 0,
        size: FiveAvatarSize = .medium,
        extraLabel: String
    ) {
        self.initials = initials
        self.extraCount = extraCount
        self.size = size
        self.extraLabel = extraLabel
    }

    public var body: some View {
        HStack(spacing: -14) {
            ForEach(Array(initials.enumerated()), id: \.offset) { _, value in
                FiveAvatar(initials: value, size: size)
                    .overlay(Circle().strokeBorder(Color.five.surface, lineWidth: 2))
            }
            if extraCount > 0 {
                Text(extraLabel)
                    .font(Font.five.caption.weight(.semibold))
                    .foregroundStyle(Color.five.ink)
                    .frame(width: size.points, height: size.points)
                    .background(Color.five.grouped, in: Circle())
                    .overlay(Circle().strokeBorder(Color.five.surface, lineWidth: 2))
                    .accessibilityLabel(extraLabel)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
