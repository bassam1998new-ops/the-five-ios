import DesignSystem
import SwiftUI

/// A change to someone's sign-in that asks first, and says what it will do.
struct PersonConfirmButton: View {
    let title: String
    let message: String
    let back: String
    var role: FiveButtonRole = .secondary
    var isDisabled = false
    let action: () async -> Void
    @State private var isAsking = false

    var body: some View {
        FiveButton(title, role: role, isDisabled: isDisabled) { isAsking = true }
            .confirmationDialog(title, isPresented: $isAsking, titleVisibility: .visible) {
                Button(title, role: role == .destructive ? .destructive : nil) {
                    Task { await action() }
                }
                Button(back, role: .cancel) {}
            } message: {
                Text(message)
            }
    }
}
