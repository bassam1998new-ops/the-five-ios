import CoreNetwork
import DesignSystem
import SwiftUI
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif

/// What HR asked for, what has arrived, and the buttons that send the rest.
struct CorrectionProofView: View {
    let item: AttendanceCorrection
    let evidence: EvidenceRequest
    let model: CorrectionProofModel
    let copy: AttendanceCopy
    @State private var picking: ProofKind?
    @State private var isPicking = false
    @State private var showsCamera = false
    @State private var showsPhotos = false

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            asked
            Text(copy("proof.asked"))
                .font(Font.five.secondary.weight(.semibold))
                .foregroundStyle(Color.five.inkSecondary)
            ForEach(evidence.proof, id: \.self) { proof in
                proofRow(proof)
            }
            if item.status == .pending { progress }
        }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: allowedTypes) { result in
            if case let .success(url) = result {
                Task { await choose(url) }
            }
        }
        .proofSources(camera: $showsCamera, photos: $showsPhotos, video: picking == .video) { await choose($0) }
        .onChange(of: model.isCurrentRequest) { _, current in
            if !current { picking = nil; isPicking = false; showsCamera = false; showsPhotos = false }
        }
    }

    private var asked: some View {
        HStack(alignment: .top, spacing: CGFloat.five.space8) {
            Image(systemName: "text.bubble")
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(copy("question.title")).font(Font.five.headline)
                Text(evidence.note).font(Font.five.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(Color.five.badgePendingFg)
        .padding(CGFloat.five.space12)
        .background(Color.five.badgePendingBg, in: FiveRadius.continuous(FiveRadius.chip))
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("attendance-question")
    }

    private func proofRow(_ proof: ProofKind) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: CGFloat.five.space8) {
                proofFacts(proof)
                Spacer(minLength: CGFloat.five.space4)
                if item.status == .pending, evidence.missing.contains(proof) { send(proof) }
            }
            VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                proofFacts(proof)
                if item.status == .pending, evidence.missing.contains(proof) { send(proof) }
            }
        }
    }

    private func proofFacts(_ proof: ProofKind) -> some View {
        let arrived = evidence.received.contains(proof)
        let title = copy("proof.kind.\(proof.rawValue)")
        let state = copy(arrived ? "proof.received" : "proof.waiting")
        return HStack(alignment: .top, spacing: CGFloat.five.space8) {
            Image(systemName: arrived ? "checkmark.circle" : proofSymbol(proof))
                .foregroundStyle(arrived ? Color.five.success : Color.five.inkSecondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(title)
                    .font(Font.five.rowTitle)
                    .foregroundStyle(Color.five.ink)
                Text(state)
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
            }
        }
        .frame(minHeight: CGFloat.five.minTapTarget)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title) · \(state)")
    }

    private func proofSymbol(_ proof: ProofKind) -> String {
        switch proof {
        case .location: "location"
        case .photo, .workplacePhoto: "photo"
        case .video: "video"
        }
    }

    @ViewBuilder
    private func send(_ proof: ProofKind) -> some View {
        if !model.canSend(proof) {
            if let website = URL(string: "https://thefive.space") {
                Link(copy("question.web"), destination: website)
                    .frame(minHeight: CGFloat.five.minTapTarget)
            }
        } else if proof == .location {
            Button {
                Task { await model.sendLocation() }
            } label: {
                label(proof, systemImage: "location")
            }
            // Without this a list row fires every button it holds.
            .buttonStyle(.borderless)
            .disabled(model.isBlocked)
            .accessibilityIdentifier("attendance-proof-\(proof.rawValue)")
        } else {
            sources(proof)
        }
    }

    private func sources(_ proof: ProofKind) -> some View {
        Menu {
            if ProofSources.hasCamera {
                Button {
                    Task { await openCamera(proof) }
                } label: {
                    Label(copy(proof == .video ? "proof.from.record" : "proof.from.camera"), systemImage: "camera")
                }
                .accessibilityIdentifier("attendance-proof-camera")
            }
            if ProofSources.hasPhotos {
                Button {
                    guard model.canSend(proof) else { return }
                    picking = proof
                    showsPhotos = true
                } label: {
                    Label(copy("proof.from.photos"), systemImage: "photo")
                }
                .accessibilityIdentifier("attendance-proof-library")
            }
            Button {
                guard model.canSend(proof) else { return }
                picking = proof
                isPicking = true
            } label: {
                Label(copy("proof.from.files"), systemImage: "folder")
            }
            .accessibilityIdentifier("attendance-proof-files")
        } label: {
            label(proof, systemImage: "paperclip")
        }
        .buttonStyle(.borderless)
        .disabled(model.isBlocked)
        .accessibilityIdentifier("attendance-proof-\(proof.rawValue)")
    }

    private func label(_ proof: ProofKind, systemImage: String) -> some View {
        Label(copy("proof.send.\(proof.rawValue)"), systemImage: systemImage)
            .font(Font.five.secondary.weight(.semibold))
            .foregroundStyle(Color.five.primaryAction)
            .padding(.horizontal, CGFloat.five.space12)
            .frame(minHeight: CGFloat.five.minTapTarget)
            .overlay {
                FiveRadius.continuous(FiveRadius.chip).strokeBorder(Color.five.hairline, lineWidth: 1)
            }
    }

    private func openCamera(_ proof: ProofKind) async {
        guard model.canSend(proof) else { return }
        picking = proof
        let allowed = await ProofSources.cameraAllowed(video: proof == .video)
        guard model.canSend(proof), picking == proof, !Task.isCancelled else { return }
        if allowed {
            showsCamera = true
        } else {
            model.cameraRefused()
        }
    }

    private func choose(_ url: URL) async {
        if let proof = picking {
            await model.choose(url, for: proof)
        }
    }

    @ViewBuilder
    private var progress: some View {
        if case .preparing = model.phase {
            ProgressView(copy("proof.preparing"))
        } else if model.isBusy {
            ProgressView(copy("proof.busy"))
        }
        switch model.phase {
        case .idle, .preparing, .sending:
            EmptyView()
        case let .rejected(key):
            problemText(copy(key))
        case let .failed(problem):
            problemText(problem.message ?? LiveCopy.title(problem, language: copy.language))
        case .unconfirmed:
            problemText(copy("proof.unconfirmed"))
            Button(copy("proof.check")) {
                Task { await model.check() }
            }
            .buttonStyle(.borderless)
            .frame(minHeight: CGFloat.five.minTapTarget)
            .accessibilityIdentifier("attendance-proof-check")
        }
        LiveWriteNotice(model.location, language: copy.language) { _ in
            Task { await model.locationConfirmed() }
        }
        .buttonStyle(.borderless)
    }

    private func problemText(_ text: String) -> some View {
        Text(text)
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.destructive)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("attendance-proof-problem")
    }

    private var allowedTypes: [UTType] {
        #if canImport(UniformTypeIdentifiers)
        picking == .video ? [.movie] : [.image]
        #else
        []
        #endif
    }
}
