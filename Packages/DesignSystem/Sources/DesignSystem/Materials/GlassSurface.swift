import SwiftUI

public extension View {
    /// Liquid Glass surface with iOS 26, Reduce Transparency, and iOS 18 fallbacks.
    func fiveGlass(in shape: some InsettableShape, interactive: Bool = false) -> some View {
        modifier(FiveGlassModifier(shape: shape, interactive: interactive))
    }
}

public extension View {
    /// Groups nearby glass views on OS versions that support `GlassEffectContainer`.
    func fiveGlassContainer() -> some View {
        modifier(FiveGlassContainerModifier())
    }
}

public struct FiveGlassContainer<Content: View>: View {
    private let spacing: CGFloat?
    private let content: Content

    public init(spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content
            }
        } else {
            content
        }
    }
}

private struct FiveGlassModifier<S: InsettableShape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale

    let shape: S
    let interactive: Bool

    func body(content: Content) -> some View {
        if reduceTransparency || contrast == .increased {
            content
                .background(solidFill, in: shape)
                .overlay(shape.strokeBorder(Color.five.hairline, lineWidth: 1))
        } else if #available(iOS 26.0, macOS 26.0, *) {
            content.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            fallback(content)
        }
    }

    private var solidFill: Color {
        contrast == .increased ? Color.five.increaseContrastGlassFill : Color.five.elevated
    }

    private func fallback(_ content: Content) -> some View {
        let hairline = 1 / max(displayScale, 1)
        let tint = colorScheme == .dark ? Color.five.glassFill : Color.white.opacity(0.55)
        let shadowOpacity = colorScheme == .dark ? 0.40 : 0.07
        return content
            .background(.ultraThinMaterial, in: shape)
            .background(tint, in: shape)
            .overlay(shape.strokeBorder(Color.five.glassBorder, lineWidth: hairline))
            .overlay(shape.strokeBorder(Color.five.glassBorderInner, lineWidth: hairline))
            .overlay(alignment: .top) {
                shape
                    .strokeBorder(Color.white.opacity(0.95), lineWidth: hairline)
                    .mask(alignment: .top) {
                        Rectangle().frame(height: max(hairline * 2, 1))
                    }
            }
            .shadow(color: Color.black.opacity(shadowOpacity), radius: 12, y: 8)
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.20 : 0.04), radius: 1, y: 1)
    }
}

private struct FiveGlassContainerModifier: ViewModifier {
    func body(content: Content) -> some View {
        FiveGlassContainer {
            content
        }
    }
}
