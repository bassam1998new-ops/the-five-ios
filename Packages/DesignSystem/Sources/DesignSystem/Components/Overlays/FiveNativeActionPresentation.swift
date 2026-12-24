import SwiftUI

public struct FiveConfirmationCopy {
    let title: String
    let explanation: String
    let confirmTitle: String
    let cancelTitle: String

    public init(title: String, explanation: String, confirmTitle: String, cancelTitle: String) {
        self.title = title
        self.explanation = explanation
        self.confirmTitle = confirmTitle
        self.cancelTitle = cancelTitle
    }
}

public extension View {
    /// Native confirmation, with no destructive side effect until the user confirms.
    func fiveDestructiveConfirmation(
        isPresented: Binding<Bool>,
        copy: FiveConfirmationCopy,
        onConfirm: @escaping () -> Void
    ) -> some View {
        confirmationDialog(copy.title, isPresented: isPresented, titleVisibility: .visible) {
            Button(copy.confirmTitle, role: .destructive, action: onConfirm)
            Button(copy.cancelTitle, role: .cancel) {}
        } message: {
            Text(copy.explanation)
        }
    }
}

/// Read-only content with native detents and a Close control that remains reachable.
/// Editable sheets need a separate cancellation and confirmation flow.
public struct FiveNativeActionSheet<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    private let title: String
    private let closeTitle: String
    private let content: Content

    public init(title: String, closeTitle: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.closeTitle = closeTitle
        self.content = content()
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(CGFloat.five.screenMargin)
            }
            .navigationTitle(title)
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(closeTitle) { dismiss() }
                            .frame(minWidth: CGFloat.five.minTapTarget, minHeight: CGFloat.five.minTapTarget)
                            .accessibilityIdentifier("native-sheet-close")
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
