import SwiftUI

public struct FiveSearchCapsule: View {
    @Binding private var text: String
    private let placeholder: String
    private let micLabel: String
    private let filterLabel: String
    private let clearLabel: String
    private let onMic: () -> Void
    private let onFilter: () -> Void

    public init(
        text: Binding<String>,
        placeholder: String,
        micLabel: String,
        filterLabel: String,
        clearLabel: String,
        onMic: @escaping () -> Void = {},
        onFilter: @escaping () -> Void = {}
    ) {
        _text = text
        self.placeholder = placeholder
        self.micLabel = micLabel
        self.filterLabel = filterLabel
        self.clearLabel = clearLabel
        self.onMic = onMic
        self.onFilter = onFilter
    }

    public var body: some View {
        HStack(spacing: CGFloat.five.space8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityHidden(true)
            TextField(placeholder, text: $text)
                .font(Font.five.body)
                .foregroundStyle(Color.five.ink)
            if text.isEmpty {
                iconButton("mic", label: micLabel, action: onMic)
                iconButton("line.3.horizontal.decrease", label: filterLabel, action: onFilter)
            } else {
                iconButton("xmark.circle.fill", label: clearLabel) {
                    text = ""
                }
            }
        }
        .padding(.horizontal, CGFloat.five.space12)
        .frame(minHeight: 50)
        .fiveGlass(in: Capsule(), interactive: true)
        .accessibilityElement(children: .contain)
    }

    private func iconButton(_ name: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            FiveSymbolImage(name: name)
                .foregroundStyle(Color.five.ink)
                .frame(width: CGFloat.five.minTapTarget, height: CGFloat.five.minTapTarget)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
