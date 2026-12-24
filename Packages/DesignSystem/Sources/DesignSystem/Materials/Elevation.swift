import SwiftUI

public enum FiveElevation: Int, CaseIterable, Sendable {
    case flat = 0
    case card = 1
    case floatingGlass = 2
    case overlay = 3
}

public extension View {
    func fiveElevation(_ tier: FiveElevation) -> some View {
        modifier(FiveElevationModifier(tier: tier))
    }
}

private struct FiveElevationModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorSchemeContrast) private var contrast

    let tier: FiveElevation

    func body(content: Content) -> some View {
        let hairline = contrast == .increased ? 1 : (1 / max(displayScale, 1))
        switch tier {
        case .flat:
            content
        case .card:
            content
                .overlay(
                    RoundedRectangle(cornerRadius: FiveRadius.card, style: .continuous)
                        .strokeBorder(cardBorder, lineWidth: hairline)
                )
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.24 : 0.035),
                    radius: 18,
                    y: 6
                )
        case .floatingGlass:
            content
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.40 : 0.07),
                    radius: 12,
                    y: 8
                )
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.20 : 0.04),
                    radius: 1,
                    y: 1
                )
        case .overlay:
            content
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.48 : 0.12),
                    radius: 16,
                    y: 12
                )
        }
    }

    private var cardBorder: Color {
        if contrast == .increased {
            return Color.five.increaseContrastHairline
        }
        return colorScheme == .dark ? Color.five.hairline : Color.black.opacity(0.05)
    }
}

public enum FiveOverlay {
    public static let backdropDim = Color.black.opacity(0.35)
}
