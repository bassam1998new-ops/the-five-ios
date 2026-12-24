import SwiftUI

public struct DinaComposer: View {
    @Binding private var text: String
    private let placeholder: String
    private let addLabel: String
    private let micLabel: String
    private let sendLabel: String
    private let onAdd: (() -> Void)?
    private let onMic: (() -> Void)?
    private let onSend: (() -> Void)?
    @FocusState.Binding private var isFocused: Bool

    public init(
        text: Binding<String>,
        isFocused: FocusState<Bool>.Binding,
        placeholder: String,
        addLabel: String,
        micLabel: String,
        sendLabel: String,
        onAdd: (() -> Void)? = nil,
        onMic: (() -> Void)? = nil,
        onSend: (() -> Void)? = nil
    ) {
        _text = text
        _isFocused = isFocused
        self.placeholder = placeholder
        self.addLabel = addLabel
        self.micLabel = micLabel
        self.sendLabel = sendLabel
        self.onAdd = onAdd
        self.onMic = onMic
        self.onSend = onSend
    }

    public var body: some View {
        HStack(alignment: .bottom, spacing: CGFloat.five.space8) {
            iconButton(systemName: "plus", label: addLabel, action: onAdd)
            TextField(placeholder, text: $text, axis: .vertical)
                .lineLimit(1 ... 3)
                .font(Font.five.body)
                .foregroundStyle(Color.five.ink)
                .focused($isFocused)
                .frame(minHeight: CGFloat.five.minTapTarget)
            iconButton(systemName: "mic", label: micLabel, action: onMic)
            sendButton
        }
        .padding(.horizontal, CGFloat.five.space8)
        .padding(.vertical, 6)
        .frame(minHeight: 56)
        .fiveGlass(in: FiveRadius.continuous(FiveRadius.sheetCard), interactive: true)
    }

    private var canSend: Bool {
        onSend != nil && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var sendButton: some View {
        Button { onSend?() } label: {
            Image(systemName: "arrow.up")
                .font(Font.five.headline)
                .foregroundStyle(Color.five.onPrimaryAction)
                .frame(width: CGFloat.five.minTapTarget, height: CGFloat.five.minTapTarget)
                .background(
                    canSend ? Color.five.primaryAction : Color.five.primaryActionDisabled,
                    in: Circle()
                )
        }
        .buttonStyle(FivePressStyle())
        .disabled(!canSend)
        .accessibilityLabel(sendLabel)
        .accessibilityAddTraits(.isButton)
    }

    private func iconButton(systemName: String, label: String, action: (() -> Void)?) -> some View {
        Button { action?() } label: {
            FiveSymbolImage(name: systemName)
                .font(Font.five.headline)
                .foregroundStyle(action == nil ? Color.five.inkTertiary : Color.five.ink)
                .frame(width: CGFloat.five.minTapTarget, height: CGFloat.five.minTapTarget)
                .contentShape(.interaction, Rectangle())
        }
        .buttonStyle(FivePressStyle())
        .contentShape(.accessibility, Rectangle())
        .disabled(action == nil)
        .accessibilityLabel(label)
    }
}
