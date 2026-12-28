import CoreNetwork
import DesignSystem
import SwiftUI

/// The frame of a request form. The fields lock while the answer to a send is unknown.
struct RequestFormSheet<Draft: Equatable & Sendable, Fields: View>: View {
    let title: String
    let identifier: String
    let write: SafeWrite<Draft, UUID>
    let canSend: Bool
    let copy: WorkCopy
    let send: () async -> Void
    let sent: () async -> Void
    let close: () -> Void
    @ViewBuilder let fields: () -> Fields

    var body: some View {
        NavigationStack {
            Form {
                if write.isSaved {
                    Label(copy("done"), systemImage: "checkmark.circle")
                        .font(Font.five.headline)
                        .accessibilityIdentifier("\(identifier)-done")
                } else {
                    Section {
                        fields()
                    }
                    .disabled(write.isSending || write.unconfirmedDraft != nil)
                    actions
                }
            }
            .fiveBoardList()
            .navigationTitle(title)
            .accountInlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("close"), action: close)
                        .disabled(write.isSending)
                        .accessibilityIdentifier("\(identifier)-close")
                }
            }
        }
        .interactiveDismissDisabled(write.isSending)
        // Also after a later check confirms a send whose answer was lost.
        .onChange(of: write.isSaved) { _, saved in
            if saved {
                Task { await sent() }
            }
        }
    }

    private var actions: some View {
        Section {
            LiveWriteNotice(write, language: copy.language) { _ in }
            if write.unconfirmedDraft == nil {
                Button(copy(write.isSending ? "sending" : "send")) {
                    Task { await send() }
                }
                .font(Font.five.button)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .disabled(write.isSending || !canSend)
                .accessibilityIdentifier("\(identifier)-send")
            }
        }
    }
}
