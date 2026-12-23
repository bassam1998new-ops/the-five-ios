import SwiftUI

public enum TokenGalleryLanguage: String, Sendable, Equatable {
    case english
    case arabic

    public var layoutDirection: LayoutDirection {
        switch self {
        case .english:
            .leftToRight
        case .arabic:
            .rightToLeft
        }
    }

    public var locale: Locale {
        switch self {
        case .english:
            DesignLocale.english()
        case .arabic:
            DesignLocale.arabic()
        }
    }
}

public struct TokenGalleryView: View {
    private let language: TokenGalleryLanguage

    public init(language: TokenGalleryLanguage = .english) {
        self.language = language
        DesignFonts.registerAll()
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SpacingTokens.space6) {
                header
                colorSection
                spacingSection
                radiusSection
                typeSection
                localeSection
            }
            .padding(SpacingTokens.pageEdgePhone)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(ColorTokens.page.color)
        .environment(\.layoutDirection, language.layoutDirection)
        .environment(\.locale, language.locale)
        .preferredColorScheme(.light)
        .designTokens()
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.space2) {
            Text(language == .arabic ? "معرض الرموز" : "Token gallery")
                .font(TypographyTokens.font(for: .screenTitle, layoutDirection: language.layoutDirection))
                .foregroundStyle(ColorTokens.ink.color)
                .accessibilityAddTraits(.isHeader)
            Text(language == .arabic ? "الإعدادات V85 · الوضع الفاتح فقط" : "Settings V85 · light mode only")
                .font(TypographyTokens.font(for: .body, layoutDirection: language.layoutDirection))
                .foregroundStyle(ColorTokens.text.color)
        }
    }

    private var colorSection: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.space3) {
            sectionTitle(language == .arabic ? "الألوان" : "Colors")
            swatchGrid
        }
    }

    private var swatchGrid: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.space3) {
            ForEach(TokenGallerySwatch.all) { swatch in
                swatchRow(
                    name: swatch.name,
                    foreground: swatch.foreground,
                    background: swatch.background
                )
            }
        }
    }

    private func swatchRow(name: String, foreground: TokenColor, background: TokenColor) -> some View {
        let ratio = foreground.contrastRatio(against: background)
        return HStack(spacing: SpacingTokens.space3) {
            RoundedRectangle(cornerRadius: RadiusTokens.control, style: .continuous)
                .fill(background.color)
                .overlay {
                    Text("Aa")
                        .font(TypographyTokens.font(for: .itemTitle, layoutDirection: language.layoutDirection))
                        .foregroundStyle(foreground.color)
                }
                .frame(width: SpacingTokens.minTapTarget, height: SpacingTokens.minTapTarget)
                .overlay {
                    RoundedRectangle(cornerRadius: RadiusTokens.control, style: .continuous)
                        .stroke(ColorTokens.line.color, lineWidth: 1)
                }
            VStack(alignment: .leading, spacing: SpacingTokens.space1) {
                Text(name)
                    .font(TypographyTokens.font(for: .itemTitle, layoutDirection: language.layoutDirection))
                    .foregroundStyle(ColorTokens.ink.color)
                Text("\(background.hex) · \(formattedRatio(ratio)):1")
                    .font(TypographyTokens.font(for: .small, layoutDirection: language.layoutDirection))
                    .foregroundStyle(ColorTokens.textQuiet.color)
            }
            Spacer(minLength: 0)
        }
        .padding(SpacingTokens.space3)
        .background(ColorTokens.surface.color)
        .clipShape(RoundedRectangle(cornerRadius: RadiusTokens.card, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(name) \(background.hex)")
    }

    private var spacingSection: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.space3) {
            sectionTitle(language == .arabic ? "المسافات" : "Spacing")
            ForEach(SpacingTokens.scale, id: \.self) { value in
                HStack(spacing: SpacingTokens.space3) {
                    Text("\(Int(value))")
                        .font(TypographyTokens.font(for: .monoData, layoutDirection: language.layoutDirection))
                        .foregroundStyle(ColorTokens.ink.color)
                        .frame(width: SpacingTokens.space8, alignment: .leading)
                    RoundedRectangle(cornerRadius: RadiusTokens.tile, style: .continuous)
                        .fill(ColorTokens.brand.color)
                        .frame(width: value * 4, height: SpacingTokens.space3)
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(SpacingTokens.cardPadding)
        .background(ColorTokens.surface.color)
        .clipShape(RoundedRectangle(cornerRadius: RadiusTokens.card, style: .continuous))
    }

    private var radiusSection: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.space3) {
            sectionTitle(language == .arabic ? "الزوايا" : "Radius")
            HStack(spacing: SpacingTokens.space3) {
                radiusCard(RadiusTokens.control, label: "12")
                radiusCard(RadiusTokens.card, label: "20")
                radiusCard(RadiusTokens.alert, label: "28")
            }
        }
    }

    private func radiusCard(_ radius: CGFloat, label: String) -> some View {
        VStack(spacing: SpacingTokens.space2) {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(ColorTokens.brandTint.color)
                .overlay {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .stroke(ColorTokens.brand.color, lineWidth: 1)
                }
                .frame(height: SpacingTokens.space8 + SpacingTokens.space6)
            Text(label)
                .font(TypographyTokens.font(for: .smallBold, layoutDirection: language.layoutDirection))
                .foregroundStyle(ColorTokens.ink.color)
        }
        .frame(maxWidth: .infinity)
    }

    private var typeSection: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.space3) {
            sectionTitle(language == .arabic ? "الخطوط" : "Typography")
            typeSample("Poppins", family: .poppins, sample: "Screen title Poppins")
            typeSample("Mulish", family: .mulish, sample: "Body copy Mulish 0123456789")
            typeSample("Spline Sans Mono", family: .splineSansMono, sample: "ID-2048 / PAY-19")
            typeSample("Cairo", family: .cairo, sample: "القاهرة تعرض العربية")
            Text(language == .arabic ? "عنوان الشاشة" : "Screen title scales with Dynamic Type")
                .font(TypographyTokens.font(for: .screenTitle, layoutDirection: language.layoutDirection))
                .foregroundStyle(ColorTokens.ink.color)
            Text(language == .arabic ? "نص أساسي قابل للتكبير" : "Body text scales with Dynamic Type")
                .font(TypographyTokens.font(for: .body, layoutDirection: language.layoutDirection))
                .foregroundStyle(ColorTokens.text.color)
        }
        .padding(SpacingTokens.cardPadding)
        .background(ColorTokens.surface.color)
        .clipShape(RoundedRectangle(cornerRadius: RadiusTokens.card, style: .continuous))
    }

    private func typeSample(_ title: String, family: DesignFontFamily, sample: String) -> some View {
        VStack(alignment: .leading, spacing: SpacingTokens.space1) {
            Text(title)
                .font(TypographyTokens.font(for: .smallBold, layoutDirection: language.layoutDirection))
                .foregroundStyle(ColorTokens.textQuiet.color)
            Text(sample)
                .font(DesignFonts.font(family: family, weight: .regular, size: 16, relativeTo: .body))
                .foregroundStyle(ColorTokens.ink.color)
        }
    }

    private var localeSection: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.space3) {
            sectionTitle(language == .arabic ? "العربية والأرقام" : "Arabic and numbers")
            Text("القاهرة تعرض الحروف العربية بوضوح")
                .font(DesignFonts.font(family: .cairo, weight: .bold, size: 22, relativeTo: .title2))
                .foregroundStyle(ColorTokens.ink.color)
            Text(westernDigitsSample)
                .font(DesignFonts.font(family: .mulish, weight: .bold, size: 26, relativeTo: .title))
                .foregroundStyle(ColorTokens.brand.color)
                .monospacedDigit()
            Text(formattedAmount)
                .font(DesignFonts.font(family: .mulish, weight: .semibold, size: 16, relativeTo: .body))
                .foregroundStyle(ColorTokens.text.color)
                .monospacedDigit()
            Text(formattedDate)
                .font(DesignFonts.font(family: .mulish, weight: .regular, size: 14, relativeTo: .subheadline))
                .foregroundStyle(ColorTokens.textQuiet.color)
            Text("EMP-10482")
                .font(TypographyTokens.font(for: .monoData, layoutDirection: language.layoutDirection))
                .foregroundStyle(ColorTokens.ink.color)
        }
        .padding(SpacingTokens.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ColorTokens.group.color)
        .clipShape(RoundedRectangle(cornerRadius: RadiusTokens.card, style: .continuous))
    }

    private var westernDigitsSample: String {
        "1234567890"
    }

    private var formattedAmount: String {
        let formatter = DesignLocale.decimalFormatter(locale: language.locale)
        return formatter.string(from: NSNumber(value: 2450.50)) ?? "2,450.50"
    }

    private var formattedDate: String {
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.year = 2026
        components.month = 12
        components.day = 23
        let date = components.date ?? Date(timeIntervalSince1970: 1_798_027_200)
        return DesignLocale.dateFormatter(locale: language.locale).string(from: date)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(TypographyTokens.font(for: .sectionTitle, layoutDirection: language.layoutDirection))
            .foregroundStyle(ColorTokens.ink.color)
            .accessibilityAddTraits(.isHeader)
    }

    private func formattedRatio(_ ratio: Double) -> String {
        let formatter = NumberFormatter()
        formatter.locale = DesignLocale.english()
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return formatter.string(from: NSNumber(value: ratio)) ?? "0.00"
    }
}

private struct TokenGallerySwatch: Identifiable {
    let name: String
    let foreground: TokenColor
    let background: TokenColor

    var id: String {
        name
    }

    static let all: [TokenGallerySwatch] = [
        TokenGallerySwatch(name: "Brand", foreground: ColorTokens.surface, background: ColorTokens.brand),
        TokenGallerySwatch(name: "Page", foreground: ColorTokens.ink, background: ColorTokens.page),
        TokenGallerySwatch(name: "Group", foreground: ColorTokens.ink, background: ColorTokens.group),
        TokenGallerySwatch(name: "Surface", foreground: ColorTokens.text, background: ColorTokens.surface),
        TokenGallerySwatch(name: "Success", foreground: ColorTokens.doneInk, background: ColorTokens.doneTint),
        TokenGallerySwatch(
            name: "Warning",
            foreground: ColorTokens.attentionInk,
            background: ColorTokens.attentionTint
        ),
        TokenGallerySwatch(name: "Error", foreground: ColorTokens.surface, background: ColorTokens.failed),
        TokenGallerySwatch(name: "Info", foreground: ColorTokens.surface, background: ColorTokens.info),
    ]
}
