import SwiftUI

/// What a text field is for. Keyboards exist only on iOS, and this package is also tested on macOS.
enum FieldKeyboard {
    case phone
    case email
    case wholeNumber
    case amount
    case capitals
    /// Links and codes: no automatic capital letter.
    case asTyped
}

extension View {
    @ViewBuilder
    func fieldKeyboard(_ kind: FieldKeyboard) -> some View {
        #if os(iOS)
        switch kind {
        case .phone: keyboardType(.phonePad).textContentType(.telephoneNumber)
        case .email: keyboardType(.emailAddress).textInputAutocapitalization(.never)
        case .wholeNumber: keyboardType(.numberPad)
        case .amount: keyboardType(.decimalPad)
        case .capitals: textInputAutocapitalization(.characters)
        case .asTyped: textInputAutocapitalization(.never)
        }
        #else
        self
        #endif
    }
}
