import Foundation
import SwiftUI

/// App auth screens supply their own localized labels and validation errors.
/// Keep the native text controls for secure entry, Password AutoFill and paste.
public enum FiveAuthFieldKind: Equatable {
    case email
    case password(showLabel: String, hideLabel: String)
}

/// A form can coordinate focus across its native controls, including a password reveal.
public enum FiveAuthFocus: Hashable, Sendable {
    case email
    case password
    case revealedPassword
    case verificationCode
}

public struct FiveAuthField: View {
    @Binding private var text: String
    private let kind: FiveAuthFieldKind
    private let label: String
    private let placeholder: String
    private let helper: String?
    private let error: String?
    private let isDisabled: Bool
    private let isLoading: Bool
    private let loadingLabel: String
    private let fieldIdentifier: String
    private let externalFocus: FocusState<FiveAuthFocus?>.Binding?
    private let onSubmit: (() -> Void)?
    @Environment(\.layoutDirection) private var direction
    @Environment(\.scenePhase) private var scenePhase
    @State private var passwordVisible = false
    @FocusState private var localFocus: FiveAuthFocus?

    public init(
        _ label: String,
        text: Binding<String>,
        kind: FiveAuthFieldKind,
        placeholder: String = "",
        helper: String? = nil,
        error: String? = nil,
        isDisabled: Bool = false,
        isLoading: Bool = false,
        loadingLabel: String = "Loading",
        fieldIdentifier: String = "five-auth-field",
        focus: FocusState<FiveAuthFocus?>.Binding? = nil,
        onSubmit: (() -> Void)? = nil
    ) {
        _text = text
        self.kind = kind
        self.label = label
        self.placeholder = placeholder
        self.helper = helper
        self.error = error
        self.isDisabled = isDisabled
        self.isLoading = isLoading
        self.loadingLabel = loadingLabel
        self.fieldIdentifier = fieldIdentifier
        externalFocus = focus
        self.onSubmit = onSubmit
    }

    public var body: some View {
        FiveAuthFieldFrame(
            label: label,
            helper: helper,
            error: error,
            isFocused: hasFocus,
            isDisabled: unavailable
        ) {
            field
                .textFieldStyle(.plain)
                .font(Font.five.body)
                .foregroundStyle(unavailable ? Color.five.inkSecondary : Color.five.ink)
                // Use a physical RTL-aligned hint, but keep typed credentials in their native order.
                .environment(\.layoutDirection, .leftToRight)
                .multilineTextAlignment(text.isEmpty && direction == .rightToLeft ? .trailing : .leading)
                .disabled(unavailable)
                .accessibilityLabel(label)
                .accessibilityHint(error ?? helper ?? "")
                .accessibilityIdentifier(fieldIdentifier)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .onSubmit { onSubmit?() }
            if isLoading {
                ProgressView()
                    .tint(Color.five.inkSecondary)
                    .accessibilityLabel(loadingLabel)
            } else if case let .password(showLabel, hideLabel) = kind {
                revealButton(showLabel: showLabel, hideLabel: hideLabel)
            }
        }
        .onChange(of: unavailable) { _, unavailable in
            if unavailable {
                concealAndBlur()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                concealAndBlur()
            }
        }
    }

    private var unavailable: Bool {
        isDisabled || isLoading
    }

    private var focus: FocusState<FiveAuthFocus?>.Binding {
        externalFocus ?? $localFocus
    }

    private var hasFocus: Bool {
        switch kind {
        case .email:
            focus.wrappedValue == .email
        case .password:
            focus.wrappedValue == .password || focus.wrappedValue == .revealedPassword
        }
    }

    private var prompt: Text {
        Text(placeholder).foregroundStyle(Color.five.inkSecondary)
    }

    @ViewBuilder
    private var field: some View {
        switch kind {
        case .email:
            TextField(label, text: $text, prompt: prompt)
                #if os(iOS)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .submitLabel(.next)
                #endif
                .autocorrectionDisabled()
                .focused(focus, equals: .email)
        case .password:
            if passwordVisible {
                TextField(label, text: $text, prompt: prompt)
                    #if os(iOS)
                    .textContentType(.password)
                    // An Arabic keyboard would put its own digits in a password.
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.never)
                    .submitLabel(.go)
                    #endif
                    .autocorrectionDisabled()
                    .privacySensitive()
                    .focused(focus, equals: .revealedPassword)
            } else {
                SecureField(label, text: $text, prompt: prompt)
                    #if os(iOS)
                    .textContentType(.password)
                    // An Arabic keyboard would put its own digits in a password.
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.never)
                    .submitLabel(.go)
                    #endif
                    .autocorrectionDisabled()
                    .privacySensitive()
                    .focused(focus, equals: .password)
            }
        }
    }

    private func revealButton(showLabel: String, hideLabel: String) -> some View {
        Button {
            let hadFocus = hasFocus
            passwordVisible.toggle()
            if hadFocus {
                focus.wrappedValue = passwordVisible ? .revealedPassword : .password
            }
        } label: {
            Image(systemName: passwordVisible ? "eye.slash" : "eye")
                .font(Font.five.body)
                .foregroundStyle(Color.five.inkSecondary)
                .frame(minWidth: CGFloat.five.minTapTarget, minHeight: CGFloat.five.minTapTarget)
        }
        .buttonStyle(.plain)
        .disabled(unavailable)
        .accessibilityLabel(passwordVisible ? hideLabel : showLabel)
        .accessibilityIdentifier("\(fieldIdentifier)-visibility")
    }

    private func concealAndBlur() {
        if hasFocus {
            focus.wrappedValue = nil
        }
        passwordVisible = false
    }
}

/// One centered native input retains system code AutoFill, selection and full-code paste.
public struct FiveVerificationCodeField: View {
    @Binding private var code: String
    private let label: String
    private let placeholder: String
    private let helper: String?
    private let error: String?
    private let length: Int
    private let isDisabled: Bool
    private let isLoading: Bool
    private let loadingLabel: String
    private let pasteLabel: String?
    private let fieldIdentifier: String
    private let externalFocus: FocusState<FiveAuthFocus?>.Binding?
    @FocusState private var localFocus: FiveAuthFocus?

    public init(
        _ label: String,
        code: Binding<String>,
        placeholder: String = "",
        helper: String? = nil,
        error: String? = nil,
        length: Int = 6,
        isDisabled: Bool = false,
        isLoading: Bool = false,
        loadingLabel: String = "Loading",
        pasteLabel: String? = nil,
        fieldIdentifier: String = "five-verification-code",
        focus: FocusState<FiveAuthFocus?>.Binding? = nil
    ) {
        _code = code
        self.label = label
        self.placeholder = placeholder
        self.helper = helper
        self.error = error
        self.length = max(1, length)
        self.isDisabled = isDisabled
        self.isLoading = isLoading
        self.loadingLabel = loadingLabel
        self.pasteLabel = pasteLabel
        self.fieldIdentifier = fieldIdentifier
        externalFocus = focus
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            FiveAuthFieldFrame(
                label: label,
                helper: helper,
                error: error,
                isFocused: focus.wrappedValue == .verificationCode,
                isDisabled: unavailable
            ) {
                codeInput
                if isLoading {
                    ProgressView()
                        .tint(Color.five.inkSecondary)
                        .accessibilityLabel(loadingLabel)
                }
            }
            if let pasteLabel {
                pasteControl(pasteLabel)
            }
        }
        .onChange(of: unavailable) { _, unavailable in
            if unavailable, focus.wrappedValue == .verificationCode {
                focus.wrappedValue = nil
            }
        }
    }

    private var codeInput: some View {
        TextField(label, text: normalizedBinding, prompt: Text(placeholder).foregroundStyle(Color.five.inkSecondary))
            .textFieldStyle(.plain)
            #if os(iOS)
            .textContentType(.oneTimeCode)
            .keyboardType(.numberPad)
            #endif
            .autocorrectionDisabled()
            .font(Font.five.numbers(Font.five.title3))
            .foregroundStyle(unavailable ? Color.five.inkSecondary : Color.five.ink)
            .environment(\.layoutDirection, .leftToRight)
            .multilineTextAlignment(.center)
            .privacySensitive()
            .disabled(unavailable)
            .focused(focus, equals: .verificationCode)
            .accessibilityLabel(label)
            .accessibilityHint(error ?? helper ?? "")
            .accessibilityIdentifier(fieldIdentifier)
            .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget)
    }

    private func pasteControl(_ title: String) -> some View {
        HStack {
            Spacer(minLength: 0)
            Text(title)
                .font(Font.five.hint)
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityHidden(true)
            PasteButton(payloadType: String.self) { items in
                guard let item = items.first else {
                    return
                }
                code = Self.normalized(item, length: length)
            }
            .labelStyle(.iconOnly)
            .tint(Color.five.ink)
            .frame(minWidth: CGFloat.five.minTapTarget, minHeight: CGFloat.five.minTapTarget)
            .disabled(unavailable)
            .accessibilityLabel(title)
            .accessibilityIdentifier("\(fieldIdentifier)-paste")
        }
    }

    private var unavailable: Bool {
        isDisabled || isLoading
    }

    private var focus: FocusState<FiveAuthFocus?>.Binding {
        externalFocus ?? $localFocus
    }

    private var normalizedBinding: Binding<String> {
        Binding(
            get: { Self.normalized(code, length: length) },
            set: { code = Self.normalized($0, length: length) }
        )
    }

    static func normalized(_ input: String, length: Int) -> String {
        let digits = input.unicodeScalars.compactMap { scalar -> String? in
            guard CharacterSet.decimalDigits.contains(scalar),
                  let value = Character(String(scalar)).wholeNumberValue,
                  (0 ... 9).contains(value)
            else {
                return nil
            }
            return String(value)
        }
        return digits.prefix(max(0, length)).joined()
    }
}

private struct FiveAuthFieldFrame<Content: View>: View {
    let label: String
    let helper: String?
    let error: String?
    let isFocused: Bool
    let isDisabled: Bool
    @ViewBuilder let content: () -> Content
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            Text(label)
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)
                .accessibilityHidden(true)
            HStack(spacing: CGFloat.five.space8, content: content)
                .padding(.horizontal, CGFloat.five.space16)
                .padding(.vertical, CGFloat.five.space4)
                .frame(minHeight: 56)
                .background(
                    isDisabled ? Color.five.grouped : Color.five.surface,
                    in: FiveRadius.continuous(FiveRadius.chip)
                )
                .overlay {
                    FiveRadius.continuous(FiveRadius.chip).strokeBorder(
                        border,
                        lineWidth: isFocused || error != nil ? 2 : 1
                    )
                }

            if let detail = error ?? helper {
                Text(detail)
                    .font(Font.five.hint)
                    .foregroundStyle(error == nil ? Color.five.inkSecondary : Color.five.destructive)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var border: Color {
        if error != nil {
            Color.five.destructive
        } else if isFocused {
            Color.five.ink
        } else {
            Color.five.inkSecondary.opacity(contrast == .increased ? 1 : 0.80)
        }
    }
}
