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
    @Environment(\.displayScale) private var displayScale

    let shape: S
    let interactive: Bool

    func body(content: Content) -> some View {
        if reduceTransparency || contrast == .increased {
            content
                .background(Color.five.elevated, in: shape)
                .overlay(shape.strokeBorder(Color.five.hairline, lineWidth: 1))
        } else if #available(iOS 26.0, macOS 26.0, *) {
            content.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            fallback(content)
        }
    }

    private func fallback(_ content: Content) -> some View {
        let hairline = 1 / max(displayScale, 1)
        return content
            .background(.ultraThinMaterial, in: shape)
            .background(Color.five.glassFill, in: shape)
            .overlay(shape.strokeBorder(Color.five.glassBorder, lineWidth: hairline))
            .overlay(shape.strokeBorder(Color.five.glassBorderInner, lineWidth: hairline))
            .shadow(color: Color.black.opacity(0.07), radius: 12, y: 8)
    }
}

private struct FiveGlassContainerModifier: ViewModifier {
    func body(content: Content) -> some View {
        FiveGlassContainer {
            content
        }
    }
}
