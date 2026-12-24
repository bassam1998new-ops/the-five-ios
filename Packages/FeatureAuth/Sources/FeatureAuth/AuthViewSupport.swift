import CoreNetwork
import SwiftUI

struct AuthPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.82 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

extension AuthWorkflowFailure {
    var localizationKey: String {
        switch self {
        case .invalidCredentials: "auth.invalidCredentials"
        case .invalidCode: "auth.invalidCode"
        case .accessDenied: "auth.accessDenied"
        case .validation: "auth.validation"
        case .rateLimited: "auth.rateLimited"
        case .unavailable: "auth.unavailable"
        }
    }
}
