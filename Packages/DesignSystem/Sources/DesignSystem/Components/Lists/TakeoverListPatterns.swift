import SwiftUI

/// Content header; place this inside a native Section to retain its grouping semantics.
public struct TakeoverListSectionHeader: View {
    private let title: String
    private let context: String?

    public init(title: String, context: String? = nil) {
        self.title = title
        self.context = context
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(title)
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)
                .accessibilityAddTraits(.isHeader)
            if let context {
                Text(context)
                    .font(Font.five.footnote)
                    .foregroundStyle(Color.five.inkSecondary)
            }
        }
        .textCase(nil)
    }
}

/// Inline list states keep existing content visible when refresh or paging fails.
public struct TakeoverListStateRow: View {
    public enum Kind: Equatable {
        case busy
        case empty
        case failed
        case more
    }

    private let kind: Kind
    private let title: String
    private let explanation: String?
    private let actionTitle: String?
    private let action: (() -> Void)?

    public init(
        kind: Kind,
        title: String,
        explanation: String? = nil,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) {
        self.kind = kind
        self.title = title
        self.explanation = explanation
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            HStack(alignment: .top, spacing: CGFloat.five.space12) {
                indicator
                    .frame(width: 24, height: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                    Text(title)
                        .font(Font.five.rowTitle)
                        .foregroundStyle(Color.five.ink)
                    if let explanation {
                        Text(explanation)
                            .font(Font.five.secondary)
                            .foregroundStyle(Color.five.inkSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            if let actionTitle, let action, kind != .busy {
                Button(actionTitle, action: action)
                    .font(Font.five.headline)
                    .foregroundStyle(Color.five.ink)
                    .frame(minWidth: CGFloat.five.minTapTarget, minHeight: CGFloat.five.minTapTarget)
                    .buttonStyle(.bordered)
            }
        }
        .padding(.vertical, CGFloat.five.space8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var indicator: some View {
        switch kind {
        case .busy:
            ProgressView()
                .controlSize(.small)
        case .empty:
            Image(systemName: "tray")
                .accessibilityHidden(true)
                .foregroundStyle(Color.five.inkSecondary)
        case .failed:
            Image(systemName: "exclamationmark.circle")
                .accessibilityHidden(true)
                .foregroundStyle(Color.five.destructive)
        case .more:
            Image(systemName: "ellipsis")
                .accessibilityHidden(true)
                .foregroundStyle(Color.five.inkSecondary)
        }
    }
}
