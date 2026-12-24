import SwiftUI

public struct FiveToast: View {
    private let message: String
    private let statusSymbol: String
    private let undoTitle: String?
    private let onUndo: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = false

    public init(
        message: String,
        statusSymbol: String = "checkmark.circle.fill",
        undoTitle: String? = nil,
        onUndo: (() -> Void)? = nil
    ) {
        self.message = message
        self.statusSymbol = statusSymbol
        self.undoTitle = undoTitle
        self.onUndo = onUndo
    }

    public var body: some View {
        HStack(spacing: CGFloat.five.space12) {
            Image(systemName: statusSymbol)
                .symbolRenderingMode(.palette)
                .foregroundStyle(Color.five.onPrimaryAction, Color.five.success)
                .frame(width: 28, height: 28)
                .background(Color.five.success, in: Circle())
                .accessibilityHidden(true)
            Text(message)
                .font(Font.five.body)
                .foregroundStyle(Color.five.ink)
            Spacer(minLength: CGFloat.five.space8)
            if let undoTitle, let onUndo {
                Button(undoTitle, action: onUndo)
                    .font(Font.five.headline)
                    .foregroundStyle(Color.five.ink)
                    .frame(minHeight: CGFloat.five.minTapTarget)
            }
        }
        .padding(.horizontal, CGFloat.five.space16)
        .frame(minHeight: 56)
        .fiveGlass(in: Capsule(), interactive: true)
        .opacity(visible ? 1 : 0)
        .offset(y: visible || reduceMotion ? 0 : 12)
        .onAppear {
            withAnimation(FiveMotion.resolved(
                .easeInOut(duration: FiveMotion.toastDuration),
                reduceMotion: reduceMotion
            )) {
                visible = true
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(message)
    }
}

@MainActor
enum FiveToastExpiry {
    static func dismiss(after delay: Duration, action: () -> Void) async {
        do {
            try await Task.sleep(for: delay)
        } catch {
            return
        }
        guard !Task.isCancelled else {
            return
        }
        action()
    }
}

public struct FiveToastHost: View {
    @Binding private var isPresented: Bool
    private let presentationID: UUID?
    private let message: String
    private let undoTitle: String?
    private let onUndo: (() -> Void)?

    public init(
        isPresented: Binding<Bool>,
        presentationID: UUID? = nil,
        message: String,
        undoTitle: String? = nil,
        onUndo: (() -> Void)? = nil
    ) {
        _isPresented = isPresented
        self.presentationID = presentationID
        self.message = message
        self.undoTitle = undoTitle
        self.onUndo = onUndo
    }

    public var body: some View {
        if isPresented {
            FiveToast(message: message, undoTitle: undoTitle, onUndo: onUndo)
                .padding(.horizontal, CGFloat.five.screenMargin)
                .task(id: presentationID?.uuidString ?? message) {
                    await FiveToastExpiry.dismiss(after: .seconds(FiveMotion.toastAutoDismiss)) {
                        isPresented = false
                    }
                }
        }
    }
}
