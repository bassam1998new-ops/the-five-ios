import SwiftUI

enum FiveSymbol {
    static let directional: Set<String> = [
        "chevron.forward",
        "chevron.backward",
        "chevron.left",
        "chevron.right",
        "arrow.forward",
        "arrow.backward",
        "arrowshape.turn.up.left",
        "arrowshape.turn.up.right",
        "paperplane",
        "sidebar.leading",
        "list.bullet.indent",
    ]

    static func flips(_ name: String) -> Bool {
        directional.contains(name)
    }
}

struct FiveSymbolImage: View {
    let name: String
    var rendering: SymbolRenderingMode = .monochrome

    var body: some View {
        Image(systemName: name)
            .symbolRenderingMode(rendering)
            .flipsForRightToLeftLayoutDirection(FiveSymbol.flips(name))
            .accessibilityHidden(true)
    }
}

struct FivePressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? FiveMotion.glassPressScale : 1)
            .animation(
                FiveMotion.resolved(FiveMotion.glassPress, reduceMotion: reduceMotion),
                value: configuration.isPressed
            )
    }
}

struct FiveAdaptiveStack<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var horizontalSpacing: CGFloat = .five.space12
    var verticalSpacing: CGFloat = .five.space8
    @ViewBuilder var content: () -> Content

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: verticalSpacing, content: content)
        } else {
            HStack(alignment: .center, spacing: horizontalSpacing, content: content)
        }
    }
}

extension View {
    func fiveMinTapTarget() -> some View {
        frame(minWidth: CGFloat.five.minTapTarget, minHeight: CGFloat.five.minTapTarget)
    }
}
