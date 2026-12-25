import DesignSystem
import SwiftUI
#if os(iOS)
import AVKit
import UIKit
#endif

/// One photo or video, shown inside the app only: there is nothing to share or save it with.
struct ProofViewerSheet: View {
    let content: ProofReviewModel.Content
    let language: FiveAppLanguage
    let close: () -> Void

    private var copy: ApprovalsCopy {
        ApprovalsCopy(language: language)
    }

    var body: some View {
        NavigationStack {
            media
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.five.canvas)
                .navigationTitle(copy("proof.title"))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(copy("proof.close"), action: close)
                            .accessibilityIdentifier("approval-proof-close")
                    }
                }
        }
        .environment(\.layoutDirection, language.layoutDirection)
    }

    @ViewBuilder
    private var media: some View {
        switch content {
        case let .photo(data):
            photo(data)
        case let .video(url):
            #if os(iOS)
            ProofPlayer(url: url)
                .accessibilityLabel(copy("proof.title"))
                .accessibilityIdentifier("approval-proof-player")
            #else
            unreadable(url.lastPathComponent)
            #endif
        case .unplayable:
            unreadable(copy("proof.unplayable"))
        }
    }

    @ViewBuilder
    private func photo(_ data: Data) -> some View {
        #if os(iOS)
        if let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .accessibilityLabel(copy("proof.photoLabel"))
                .accessibilityIdentifier("approval-proof-photo-shown")
        } else {
            unreadable(copy("proof.unreadable"))
        }
        #else
        unreadable(copy("proof.unreadable"))
        #endif
    }

    private func unreadable(_ text: String) -> some View {
        Text(text)
            .font(Font.five.body)
            .foregroundStyle(Color.five.ink)
            .multilineTextAlignment(.center)
            .padding(CGFloat.five.screenMargin)
    }
}

#if os(iOS)
private struct ProofPlayer: View {
    @State private var player: AVPlayer

    init(url: URL) {
        _player = State(initialValue: AVPlayer(url: url))
    }

    var body: some View {
        VideoPlayer(player: player)
            .onDisappear { player.pause() }
    }
}
#endif
