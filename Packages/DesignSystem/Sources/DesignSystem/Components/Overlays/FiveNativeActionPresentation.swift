import SwiftUI

public extension View {
    /// Native confirmation, with no destructive side effect until the user confirms.
    func fiveDestructiveConfirmation(
        isPresented: Binding<Bool>,
        title: String,
        explanation: String,
        confirmTitle: String,
        cancelTitle: String,
        onConfirm: @escaping () -> Void
    ) -> some View {
        confirmationDialog(title, isPresented: isPresented, titleVisibility: .visible) {
            Button(confirmTitle, role: .destructive, action: onConfirm)
            Button(cancelTitle, role: .cancel) {}
        } message: {
            Text(explanation)
        }
    }
}

/// A scrollable sheet with native detents and a close control that remains reachable.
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
