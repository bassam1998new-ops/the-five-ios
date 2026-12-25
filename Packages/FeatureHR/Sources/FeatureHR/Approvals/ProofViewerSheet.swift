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

    private func photo(_ data: Data) -> some View {
        #if os(iOS)
        ProofPhoto(data: data, label: copy("proof.photoLabel")) { unreadable(copy("proof.unreadable")) }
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
/// Draws the photo once it is decoded, and says so when it cannot be.
private struct ProofPhoto<Unreadable: View>: View {
    let data: Data
    let label: String
    @ViewBuilder let unreadable: () -> Unreadable
    @State private var image: UIImage?
    @State private var isDecoded = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .accessibilityLabel(label)
                    .accessibilityIdentifier("approval-proof-photo-shown")
            } else if isDecoded {
                unreadable()
            } else {
                ProgressView()
            }
        }
        .task(id: data) {
            image = await Task.detached { [data] in ProofPicture.decode(data).map { UIImage(cgImage: $0) } }.value
            isDecoded = true
        }
    }
}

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
