import SwiftUI

/// Compact page header. Use only when the native navigation title is not already presenting the same name.
public struct FivePageHeader<Actions: View>: View {
    private let title: String
    private let subtitle: String?
    private let actions: Actions

    public init(
        _ title: String, subtitle: String? = nil, @ViewBuilder actions: () -> Actions
    ) {
        self.title = title
        self.subtitle = subtitle
        self.actions = actions()
    }

    public var body: some View {
        FiveAdaptiveStack {
            FiveSectionHeading(title, subtitle: subtitle, font: Font.five.screenTitle)
                .frame(maxWidth: .infinity, alignment: .leading)
            actions
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

public extension FivePageHeader where Actions == EmptyView {
    init(_ title: String, subtitle: String? = nil) {
        self.init(title, subtitle: subtitle) { EmptyView() }
    }
}

/// Common V85 heading, without a hidden tap or duplicate navigation title.
public struct FiveSectionHeading: View {
    private let title: String
    private let subtitle: String?
    private let font: Font

    public init(_ title: String, subtitle: String? = nil) {
        self.init(title, subtitle: subtitle, font: Font.five.sectionTitle)
    }

    fileprivate init(_ title: String, subtitle: String?, font: Font) {
        self.title = title
        self.subtitle = subtitle
        self.font = font
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(title)
                .font(font)
                .foregroundStyle(Color.five.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One lightweight card surface, for independently meaningful content. Never a navigation grant.
public struct FiveSurface<Content: View>: View {
    private let padding: CGFloat
    private let content: Content

    public init(padding: CGFloat = CGFloat.five.space16, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    public var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.card))
            .fiveElevation(.card)
    }
}

/// Display the already-authorized value. Callers must distinguish missing/partial/denied from zero.
public struct FiveMetricTile: View {
    private let title: String
    private let value: String
    private let symbol: String?
    private let detail: String?

    public init(_ title: String, value: String, symbol: String? = nil, detail: String? = nil) {
        self.title = title
        self.value = value
        self.symbol = symbol
        self.detail = detail
    }

    public var body: some View {
        FiveSurface(padding: CGFloat.five.space12) {
            VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                Text(title)
                    .font(Font.five.secondary.weight(.semibold))
                    .foregroundStyle(Color.five.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                FiveAdaptiveStack {
                    Text(value)
                        .font(Font.five.numbers(Font.five.title))
                        .foregroundStyle(Color.five.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let symbol {
                        FiveSymbolImage(name: symbol)
                            .font(Font.five.title3)
                            .foregroundStyle(Color.five.badgeAccentFg)
                    }
                }
                if let detail {
                    Text(detail)
                        .font(Font.five.hint)
                        .foregroundStyle(Color.five.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

public enum FiveRecordLeading: Sendable {
    case initials(String)
    case symbol(String)
}

/// Display-only register row. The caller owns Button/NavigationLink, access checks, and the existing
/// accessibility identifier. The accessory must be non-interactive (for example a status badge).
public struct FiveRecordRow<Accessory: View>: View {
    private let title: String
    private let subtitle: String?
    private let detail: String?
    private let leading: FiveRecordLeading?
    private let showsChevron: Bool
    private let accessory: Accessory

    public init(
        _ title: String, subtitle: String? = nil, detail: String? = nil,
        leading: FiveRecordLeading? = nil, showsChevron: Bool = false,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.title = title
        self.subtitle = subtitle
        self.detail = detail
        self.leading = leading
        self.showsChevron = showsChevron
        self.accessory = accessory()
    }

    public var body: some View {
        FiveAdaptiveStack {
            HStack(alignment: .top, spacing: CGFloat.five.space12) {
                leadingView
                VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                    Text(title)
                        .font(Font.five.rowTitle)
                        .foregroundStyle(Color.five.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if let subtitle {
                        secondary(subtitle)
                    }
                    if let detail {
                        secondary(detail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: CGFloat.five.space8) {
                accessory
                if showsChevron {
                    FiveSymbolImage(name: "chevron.forward")
                        .font(Font.five.hint.weight(.semibold))
                        .foregroundStyle(Color.five.chevron)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
        .padding(.vertical, CGFloat.five.space4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var leadingView: some View {
        if let leading {
            switch leading {
            case let .initials(initials):
                FiveAvatar(initials: initials)
                    .accessibilityHidden(true)
            case let .symbol(symbol):
                FiveSymbolImage(name: symbol)
                    .font(Font.five.headline)
                    .foregroundStyle(Color.five.badgeAccentFg)
                    .frame(width: 40, height: 40)
                    .background(Color.five.badgeAccentBg, in: FiveRadius.continuous(FiveRadius.chip))
            }
        }
    }

    private func secondary(_ value: String) -> some View {
        Text(value)
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

public extension FiveRecordRow where Accessory == EmptyView {
    init(
        _ title: String, subtitle: String? = nil, detail: String? = nil,
        leading: FiveRecordLeading? = nil, showsChevron: Bool = false
    ) {
        self.init(title, subtitle: subtitle, detail: detail, leading: leading, showsChevron: showsChevron) {
            EmptyView()
        }
    }
}

public extension View {
    /// Applied to a real native List: keep Sections, rows, search, refresh and scroll semantics.
    func fiveBoardList() -> some View {
        listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.five.canvas)
    }

    /// Keeps the native grouped list style on iOS and the inset list style on macOS.
    func fiveInsetGroupedListStyle() -> some View {
        #if os(iOS)
        listStyle(.insetGrouped)
        #else
        listStyle(.inset)
        #endif
    }
}
