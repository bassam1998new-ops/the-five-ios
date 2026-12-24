import Foundation
import SwiftUI

/// App auth screens supply their own localized labels and validation errors.
/// Keep the native text controls so secure entry, password AutoFill and paste remain available.
public enum FiveAuthFieldKind: Equatable {
    case email
    case password(showLabel: String, hideLabel: String)
}

public struct FiveAuthField: View {
    private enum Field: Hashable {
        case email
        case concealed
        case revealed
    }

    @Binding private var text: String
    private let kind: FiveAuthFieldKind
    private let label: String
    private let placeholder: String
    private let helper: String?
    private let error: String?
    private let isDisabled: Bool
    private let isLoading: Bool
    private let loadingLabel: String
    @Environment(\.scenePhase) private var scenePhase
    @State private var passwordVisible = false
    @FocusState private var focusedField: Field?

    public init(
        _ label: String,
        text: Binding<String>,
        kind: FiveAuthFieldKind,
        placeholder: String = "",
        helper: String? = nil,
        error: String? = nil,
        isDisabled: Bool = false,
        isLoading: Bool = false,
        loadingLabel: String = "Loading"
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
    }

    public var body: some View {
        FiveAuthFieldFrame(
            label: label,
            helper: helper,
            error: error,
            isFocused: focusedField != nil,
            isDisabled: unavailable
        ) {
            field
                .textFieldStyle(.plain)
                .font(Font.five.body)
                .foregroundStyle(unavailable ? Color.five.inkSecondary : Color.five.ink)
                .disabled(unavailable)
                .accessibilityLabel(label)
                .accessibilityHint(error ?? helper ?? "")
                .frame(maxWidth: .infinity)
            if isLoading {
                ProgressView()
                    .tint(Color.five.inkSecondary)
                    .accessibilityLabel(loadingLabel)
            } else if case let .password(showLabel, hideLabel) = kind {
                Button {
                    let hadFocus = focusedField != nil
                    passwordVisible.toggle()
                    if hadFocus {
                        focusedField = passwordVisible ? .revealed : .concealed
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
            }
        }
        .onChange(of: unavailable) { _, unavailable in
            if unavailable {
                passwordVisible = false
                focusedField = nil
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                passwordVisible = false
                focusedField = nil
            }
        }
    }

    private var unavailable: Bool {
        isDisabled || isLoading
    }

    @ViewBuilder
    private var field: some View {
        switch kind {
        case .email:
            TextField(label, text: $text, prompt: Text(placeholder))
            #if os(iOS)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
            #endif
                .autocorrectionDisabled()
                .environment(\.layoutDirection, .leftToRight)
                .focused($focusedField, equals: .email)
        case .password:
            if passwordVisible {
                TextField(label, text: $text, prompt: Text(placeholder))
                #if os(iOS)
                    .textContentType(.password)
                    .textInputAutocapitalization(.never)
                #endif
                    .autocorrectionDisabled()
                    .privacySensitive()
                    .focused($focusedField, equals: .revealed)
            } else {
                SecureField(label, text: $text, prompt: Text(placeholder))
                #if os(iOS)
                    .textContentType(.password)
                    .textInputAutocapitalization(.never)
                #endif
                    .autocorrectionDisabled()
                    .privacySensitive()
                    .focused($focusedField, equals: .concealed)
            }
        }
    }
}

/// One native input, rather than six separately focusable boxes, for system code AutoFill
/// and full-code paste. Only decimal digits are retained and displayed in Western form.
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
    @FocusState private var isFocused: Bool

    public init(
        _ label: String,
        code: Binding<String>,
        placeholder: String = "",
        helper: String? = nil,
        error: String? = nil,
        length: Int = 6,
        isDisabled: Bool = false,
        isLoading: Bool = false,
        loadingLabel: String = "Loading"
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
    }

    public var body: some View {
        FiveAuthFieldFrame(
            label: label,
            helper: helper,
            error: error,
            isFocused: isFocused,
            isDisabled: unavailable
        ) {
            TextField(label, text: normalizedBinding, prompt: Text(placeholder))
                .textFieldStyle(.plain)
            #if os(iOS)
                .textContentType(.oneTimeCode)
                .keyboardType(.numberPad)
            #endif
                .autocorrectionDisabled()
                .font(Font.five.numbers(Font.five.title3))
                .foregroundStyle(unavailable ? Color.five.inkSecondary : Color.five.ink)
                .environment(\.layoutDirection, .leftToRight)
                .privacySensitive()
                .disabled(unavailable)
                .focused($isFocused)
                .accessibilityLabel(label)
                .accessibilityHint(error ?? helper ?? "")
                .frame(maxWidth: .infinity)
            if isLoading {
                ProgressView()
                    .tint(Color.five.inkSecondary)
                    .accessibilityLabel(loadingLabel)
            }
        }
        .onChange(of: unavailable) { _, unavailable in
            if unavailable {
                isFocused = false
            }
        }
    }

    private var unavailable: Bool {
        isDisabled || isLoading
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

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            Text(label)
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)
                .accessibilityHidden(true)

            HStack(spacing: CGFloat.five.space8, content: content)
                .padding(.horizontal, CGFloat.five.space16)
                .padding(.vertical, CGFloat.five.space8)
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
            Color.five.hairline
        }
    }
}
