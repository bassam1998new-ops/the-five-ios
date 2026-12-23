#if DEBUG
import SwiftUI

public struct FoundationsGallery: View {
    @State private var appearance: ColorScheme
    @State private var arabic: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    public init(appearance: ColorScheme = .light, arabic: Bool = false) {
        _appearance = State(initialValue: appearance)
        _arabic = State(initialValue: arabic)
    }

    public var body: some View {
        let locale = arabic ? Locale(identifier: "ar_SA") : Locale(identifier: "en_US")
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: CGFloat.five.space24) {
                    controls
                    colorSection
                    actionSection
                    badgeSection
                    moduleSection
                    typeSection(locale: locale)
                    digitsSection(locale: locale)
                    radiusSection(locale: locale)
                    glassSection
                }
                .padding(CGFloat.five.screenMargin)
            }
            .background(Color.five.canvas)
            .navigationTitle(arabic ? "أسس التصميم" : "Foundations")
        }
        .environment(\.locale, locale)
        .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
        .preferredColorScheme(appearance)
    }

    private var secondaryInk: Color {
        contrast == .increased ? Color.five.increaseContrastInkSecondary : Color.five.inkSecondary
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space12) {
            Picker(arabic ? "المظهر" : "Appearance", selection: $appearance) {
                Text(arabic ? "فاتح" : "Light").tag(ColorScheme.light)
                Text(arabic ? "داكن" : "Dark").tag(ColorScheme.dark)
            }
            .pickerStyle(.segmented)
            .frame(minHeight: CGFloat.five.minTapTarget)
            .accessibilityLabel(arabic ? "المظهر" : "Appearance")

            Toggle(arabic ? "العربية" : "Arabic", isOn: $arabic)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityLabel(arabic ? "العربية" : "Arabic")
        }
    }

    private var colorSection: some View {
        galleryCard(title: arabic ? "الألوان" : "Color") {
            swatchGrid([
                ("canvas", Color.five.canvas),
                ("grouped", Color.five.grouped),
                ("surface", Color.five.surface),
                ("elevated", Color.five.elevated),
                ("ink", Color.five.ink),
                ("inkSecondary", Color.five.inkSecondary),
                ("primaryAction", Color.five.primaryAction),
                ("brandMark", Color.five.brandMark),
                ("destructive", Color.five.destructive),
                ("success", Color.five.success),
            ])
        }
    }

    private var actionSection: some View {
        galleryCard(title: arabic ? "الإجراء الأساسي" : "Primary action") {
            HStack(spacing: CGFloat.five.space12) {
                Text(arabic ? "موافقة" : "Approve")
                    .font(Font.five.button)
                    .foregroundStyle(Color.five.onPrimaryAction)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Color.five.primaryAction, in: Capsule())
                    .accessibilityLabel(arabic ? "موافقة" : "Approve")
                Circle()
                    .fill(Color.five.brandMark)
                    .frame(width: 8, height: 8)
                    .accessibilityLabel(arabic ? "علامة تجارية" : "Brand mark")
                Text(arabic ? "الرابط" : "Link")
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.brandMark)
            }
        }
    }

    private var badgeSection: some View {
        galleryCard(title: arabic ? "الحالات" : "Status") {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 108), spacing: CGFloat.five.space8, alignment: .leading)],
                alignment: .leading,
                spacing: CGFloat.five.space8
            ) {
                badge(
                    arabic ? "قيد الانتظار" : "Pending",
                    fg: Color.five.badgePendingFg,
                    bg: Color.five.badgePendingBg
                )
                badge(
                    arabic ? "موافق عليه" : "Approved",
                    fg: Color.five.badgeApprovedFg,
                    bg: Color.five.badgeApprovedBg
                )
                badge(arabic ? "مرفوض" : "Rejected", fg: Color.five.badgeRejectedFg, bg: Color.five.badgeRejectedBg)
                badge(arabic ? "مسودة" : "Draft", fg: Color.five.badgeDraftFg, bg: Color.five.badgeDraftBg)
            }
        }
    }

    private var moduleSection: some View {
        galleryCard(title: arabic ? "الوحدات" : "Modules") {
            swatchGrid([
                (arabic ? "إجازة" : "Leave", Color.five.moduleAccentLeave),
                (arabic ? "حضور" : "Attendance", Color.five.moduleAccentAttendance),
                (arabic ? "الرواتب" : "Payroll", Color.five.moduleAccentPayroll),
                (arabic ? "الفريق" : "Team", Color.five.moduleAccentTeam),
                (arabic ? "بيئة العمل" : "Workplace", Color.five.moduleAccentWorkplace),
                (arabic ? "المالية" : "Finance", Color.five.moduleAccentFinance),
                (arabic ? "الطلبات" : "Requests", Color.five.moduleAccentRequests),
                (arabic ? "السياسات" : "Policies", Color.five.moduleAccentPolicies),
            ])
            HStack(spacing: CGFloat.five.space12) {
                productDot(arabic ? "الموارد البشرية" : "HR", Color.five.productTintHr)
                productDot(arabic ? "بيئة العمل" : "Workplace", Color.five.productTintWorkplace)
                productDot(arabic ? "المالية" : "Finance", Color.five.productTintFinance)
            }
        }
    }

    private func typeSection(locale: Locale) -> some View {
        galleryCard(title: arabic ? "الخط" : "Typography") {
            VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                typeRow(.largeTitle, Font.five.largeTitle, arabic ? "صباح الخير بسام" : "Good morning, Bassam", locale)
                typeRow(.title, Font.five.title, arabic ? "الموافقات" : "Approvals", locale)
                typeRow(.title2, Font.five.title2, arabic ? "بانتظارك" : "Waiting on you", locale)
                typeRow(.headline, Font.five.headline, arabic ? "حضور" : "Attendance", locale)
                typeRow(.body, Font.five.body, arabic ? "طلب إجازة" : "Leave request", locale)
                typeRow(.caption, Font.five.caption, arabic ? "تلميح" : "Footnote hint", locale)
            }
        }
    }

    private func digitsSection(locale: Locale) -> some View {
        let amount = FiveLocale.formatDecimal(14250, locale: locale)
        let days = FiveLocale.formatInteger(12, locale: locale)
        let unit = arabic ? "أيام" : "days"
        return galleryCard(title: arabic ? "الأرقام" : "Digits") {
            Text("SAR \(amount) · 09:41 · \(days) \(unit)")
                .font(Font.five.numbers(Font.five.body))
                .foregroundStyle(Color.five.ink)
                .accessibilityLabel("SAR \(amount), 09:41, \(days) \(unit)")
        }
    }

    private func radiusSection(locale: Locale) -> some View {
        galleryCard(title: arabic ? "الزوايا" : "Radii") {
            let outer = FiveRadius.sheetTop
            let inner = FiveRadius.innerRadius(outer: outer, padding: 16)
            let outerText = FiveLocale.formatInteger(Int(outer), locale: locale)
            let innerText = FiveLocale.formatInteger(Int(inner), locale: locale)
            ZStack(alignment: .topLeading) {
                FiveRadius.continuous(outer)
                    .fill(Color.five.grouped)
                    .frame(height: 120)
                FiveRadius.continuous(inner)
                    .fill(Color.five.surface)
                    .padding(16)
                    .fiveElevation(.card)
            }
            Text(
                arabic
                    ? "خارجي \(outerText) · داخلي \(innerText)"
                    : "outer \(outerText) · inner \(innerText)"
            )
            .font(Font.five.caption)
            .foregroundStyle(secondaryInk)
        }
    }

    private var glassSection: some View {
        galleryCard(title: arabic ? "الزجاج" : "Glass") {
            FiveGlassContainer(spacing: CGFloat.five.space12) {
                HStack(spacing: CGFloat.five.space12) {
                    glassChip(arabic ? "بحث" : "Search")
                    glassChip(arabic ? "المزيد" : "More")
                }
            }
            RoundedRectangle(cornerRadius: FiveRadius.card, style: .continuous)
                .fill(Color.five.surface)
                .frame(height: 72)
                .fiveElevation(.card)
                .overlay(alignment: .leading) {
                    Text(arabic ? "بطاقة" : "Card")
                        .font(Font.five.headline)
                        .padding(.leading, CGFloat.five.space16)
                }
        }
    }
}

private extension FoundationsGallery {
    func galleryCard(title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space12) {
            Text(title)
                .font(Font.five.sectionTitle)
                .foregroundStyle(Color.five.ink)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(CGFloat.five.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.groupedCard))
        .fiveElevation(.card)
    }

    func swatchGrid(_ items: [(String, Color)]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(items, id: \.0) { item in
                VStack(alignment: .leading, spacing: 6) {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(item.1)
                        .frame(height: 44)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.five.hairline, lineWidth: 1)
                        )
                    Text(item.0)
                        .font(Font.five.caption)
                        .foregroundStyle(Color.five.inkSecondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(item.0)
            }
        }
    }

    func badge(_ title: String, fg: Color, bg: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(fg).frame(width: 8, height: 8)
            Text(title)
                .font(Font.five.badge)
                .foregroundStyle(fg)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 26)
        .background(bg, in: Capsule())
        .accessibilityLabel(title)
    }

    func productDot(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title)
                .font(Font.five.caption)
                .foregroundStyle(Color.five.ink)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
    }

    func typeRow(_ role: FiveTextRole, _ font: Font, _ text: String, _ locale: Locale) -> some View {
        Text(text)
            .font(font)
            .fiveTracking(role, locale: locale)
            .foregroundStyle(Color.five.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    func glassChip(_ title: String) -> some View {
        Text(title)
            .font(Font.five.headline)
            .foregroundStyle(Color.five.ink)
            .padding(.horizontal, 16)
            .frame(minHeight: CGFloat.five.minTapTarget)
            .fiveGlass(in: Capsule(), interactive: true)
            .accessibilityLabel(title)
    }
}

#Preview("Foundations Light EN") {
    FoundationsGallery()
}

#Preview("Foundations Dark EN") {
    FoundationsGallery(appearance: .dark)
}

#Preview("Foundations Light AR") {
    FoundationsGallery(arabic: true)
}
#endif
