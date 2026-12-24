import SwiftUI

/// A content row for a native list or form. NavigationLink supplies its own disclosure indicator.
public struct TakeoverRichRow: View {
    public enum Leading {
        case symbol(name: String, tint: Color)
        case avatar(initials: String)
    }

    public struct Status {
        public let kind: FiveStatusKind
        public let label: String

        public init(kind: FiveStatusKind, label: String) {
            self.kind = kind
            self.label = label
        }
    }

    private let title: String
    private let subtitle: String?
    private let leading: Leading?
    private let value: String?
    private let status: Status?
    private let action: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var dynamicType

    public init(
        title: String,
        subtitle: String? = nil,
        leading: Leading? = nil,
        value: String? = nil,
        status: Status? = nil,
        action: (() -> Void)? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.leading = leading
        self.value = value
        self.status = status
        self.action = action
    }

    public var body: some View {
        if let action {
            Button(action: action) {
                row
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isButton)
        } else {
            row
        }
    }

    private var row: some View {
        HStack(alignment: .top, spacing: CGFloat.five.space12) {
            leadingView
            if dynamicType.isAccessibilitySize || dynamicType == .xxLarge || dynamicType == .xxxLarge {
                stackedContent
            } else {
                HStack(alignment: .center, spacing: CGFloat.five.space12) {
                    labels
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .layoutPriority(1)
                    if value != nil || status != nil {
                        metadata(alignment: .trailing)
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(.vertical, CGFloat.five.space4)
        .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var stackedContent: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            labels
            if value != nil || status != nil {
                metadata(alignment: .leading)
            }
        }
    }

    private var labels: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(title)
                .font(Font.five.rowTitle)
                .foregroundStyle(Color.five.ink)
            if let subtitle {
                Text(subtitle)
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func metadata(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: CGFloat.five.space4) {
            if let value {
                Text(value)
                    .font(Font.five.numbers(Font.five.body))
                    .foregroundStyle(Color.five.ink)
            }
            if let status {
                HStack(alignment: .firstTextBaseline, spacing: CGFloat.five.space4) {
                    Image(systemName: symbol(for: status.kind))
                        .accessibilityHidden(true)
                        .foregroundStyle(status.kind.foreground)
                    Text(status.label)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(Font.five.footnote)
                .foregroundStyle(Color.five.inkSecondary)
            }
        }
    }

    @ViewBuilder
    private var leadingView: some View {
        if let leading {
            switch leading {
            case let .symbol(name, tint):
                Image(systemName: name)
                    .font(Font.five.body.weight(.medium))
                    .foregroundStyle(tint)
                    .frame(width: 40, height: 40)
                    .background(Color.five.grouped, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
            case let .avatar(initials):
                FiveAvatar(initials: initials, size: .medium)
                    .accessibilityHidden(true)
            }
        }
    }

    private func symbol(for kind: FiveStatusKind) -> String {
        switch kind {
        case .pending: "clock"
        case .approved: "checkmark.circle"
        case .rejected: "xmark.circle"
        case .overdue: "exclamationmark.circle"
        case .draft: "doc"
        }
    }
}
