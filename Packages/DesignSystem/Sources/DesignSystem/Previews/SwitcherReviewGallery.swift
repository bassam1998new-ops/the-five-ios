#if DEBUG
import SwiftUI

/// Native design-review fixture: the two choices are synthetic entitlements, not a routing or access claim.
public struct SwitcherReviewGallery: View {
    public enum Style: String {
        case menu
        case tray
    }

    @State private var current = "hr"
    @State private var showsTray = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var trayHeight: CGFloat = 252
    private let style: Style
    private let arabic: Bool
    private let appearance: ColorScheme

    public init(style: Style, arabic: Bool, appearance: ColorScheme) {
        self.style = style
        self.arabic = arabic
        self.appearance = appearance
    }

    private var copy: GalleryCopy {
        arabic ? .arabic : .english
    }

    private var direction: LayoutDirection {
        arabic ? .rightToLeft : .leftToRight
    }

    private var locale: Locale {
        Locale(identifier: arabic ? "ar_SA" : "en_US")
    }

    private var chooserTitle: String {
        arabic ? "تبديل المنتج" : "Switch product"
    }

    private var currentTitle: String {
        arabic ? "المنتج الحالي" : "Current product"
    }

    private var currentBadge: String {
        arabic ? "حاليًا" : "Current"
    }

    private var openBadge: String {
        arabic ? "فتح" : "Open"
    }

    private struct Choice: Identifiable {
        let id: String
        let title: String
        let detail: String
        let symbol: String
        let tint: Color
    }

    private var choices: [Choice] {
        [
            Choice(
                id: "hr",
                title: copy.hr,
                detail: copy.hrHint,
                symbol: "person.2.fill",
                tint: Color.five.productTintHr
            ),
            Choice(
                id: "workplace", title: copy.workplace, detail: copy.workplaceHint,
                symbol: "building.2.fill", tint: Color.five.productTintWorkplace
            ),
        ]
    }

    private var selected: Choice {
        choices.first(where: { $0.id == current }) ?? choices[0]
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space24) {
            HStack {
                switcher
                Spacer(minLength: 0)
            }
            Divider()
            VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                Text(currentTitle)
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                Text(selected.title)
                    .font(Font.five.largeTitle)
                    .foregroundStyle(Color.five.ink)
                Text(selected.detail)
                    .font(Font.five.body)
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityIdentifier("review-current-detail")
            }
            .accessibilityElement(children: .contain)
            Spacer()
        }
        .padding(.horizontal, CGFloat.five.screenMargin)
        .padding(.vertical, CGFloat.five.space16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            Color.five.canvas.ignoresSafeArea()
        }
        .sheet(isPresented: $showsTray) {
            tray
                // SwiftUI presentation creates a new environment root. Pass direction & locale explicitly.
                .environment(\.layoutDirection, direction)
                .environment(\.locale, locale)
                .preferredColorScheme(appearance)
        }
        .environment(\.layoutDirection, direction)
        .environment(\.locale, locale)
        .preferredColorScheme(appearance)
    }

    @ViewBuilder
    private var switcher: some View {
        if style == .menu {
            Menu {
                Picker(chooserTitle, selection: $current) {
                    ForEach(choices) { item in
                        Label(item.title, systemImage: item.symbol)
                            .tag(item.id)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                header
            }
            .accessibilityLabel("\(copy.brand), \(selected.title)")
            .accessibilityIdentifier("review-switcher")
        } else {
            Button { showsTray = true } label: {
                header
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(copy.brand), \(selected.title)")
            .accessibilityIdentifier("review-switcher")
        }
    }

    private var header: some View {
        HStack(spacing: CGFloat.five.space12) {
            productIcon(selected, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(copy.brand)
                    .font(Font.five.caption)
                    .foregroundStyle(Color.five.inkSecondary)
                Text(selected.title)
                    .font(Font.five.rowTitle)
                    .foregroundStyle(Color.five.ink)
            }
            Image(systemName: "chevron.down")
                .font(Font.five.caption.weight(.semibold))
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, CGFloat.five.space12)
        .padding(.vertical, CGFloat.five.space8)
        .frame(minHeight: CGFloat.five.minTapTarget)
        .fiveGlass(in: FiveRadius.continuous(FiveRadius.menu), interactive: true)
        .contentShape(Rectangle())
    }

    private var tray: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CGFloat.five.space16) {
                Text(chooserTitle)
                    .font(Font.five.sheetTitle)
                    .foregroundStyle(Color.five.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("review-tray-title")
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: CGFloat.five.space12) {
                        ForEach(choices) { item in
                            trayTile(item)
                        }
                    }
                } else {
                    HStack(alignment: .top, spacing: CGFloat.five.space12) {
                        ForEach(choices) { item in
                            trayTile(item)
                        }
                    }
                }
            }
            .padding(.horizontal, CGFloat.five.screenMargin)
            .padding(.top, CGFloat.five.space16)
            .padding(.bottom, CGFloat.five.space12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color.five.sheet)
        .presentationDragIndicator(.visible)
        .presentationDetents([.height(trayHeight), .large])
    }

    private func trayTile(_ item: Choice) -> some View {
        let isCurrent = item.id == current
        return Button {
            current = item.id
            showsTray = false
        } label: {
            VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                HStack {
                    productIcon(item, size: 44)
                    Spacer(minLength: 4)
                    if isCurrent {
                        Image(systemName: "checkmark.circle.fill")
                            .font(Font.five.title3)
                            .foregroundStyle(item.tint)
                            .accessibilityHidden(true)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                        .font(Font.five.rowTitle)
                        .foregroundStyle(Color.five.ink)
                    Text(item.detail)
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    Text(isCurrent ? currentBadge : openBadge)
                        .font(Font.five.caption.weight(.semibold))
                    if !isCurrent {
                        FiveSymbolImage(name: "arrow.forward")
                            .font(Font.five.caption.weight(.semibold))
                    }
                }
                .foregroundStyle(isCurrent ? item.tint : Color.five.inkSecondary)
            }
            .padding(CGFloat.five.space12)
            .frame(maxWidth: .infinity, minHeight: 172, alignment: .topLeading)
            .background(
                isCurrent ? item.tint.opacity(0.09) : Color.five.surface,
                in: FiveRadius.continuous(FiveRadius.card)
            )
            .overlay {
                FiveRadius.continuous(FiveRadius.card)
                    .strokeBorder(isCurrent ? item.tint.opacity(0.45) : Color.five.hairline, lineWidth: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(FivePressStyle())
        .accessibilityLabel(item.title)
        .accessibilityValue(item.detail)
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("review-product-" + item.id)
    }

    private func productIcon(_ item: Choice, size: CGFloat) -> some View {
        Image(systemName: item.symbol)
            .font(Font.five.headline)
            .foregroundStyle(item.tint)
            .frame(width: size, height: size)
            .background(item.tint.opacity(0.14), in: FiveRadius.continuous(size * 0.28))
            .accessibilityHidden(true)
    }
}
#endif
