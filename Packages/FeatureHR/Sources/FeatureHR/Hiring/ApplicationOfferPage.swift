import CoreNetwork
import DesignSystem
import Foundation
import SwiftUI

/// A private, read-only offer and chronology for the exact selected application.
struct ApplicationOfferPage: View {
    @State private var model: ApplicationOfferModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var isVisible = false
    @State private var reloadID = UUID()
    let language: FiveAppLanguage

    init(parent: CandidatesModel, candidateID: UUID, roleID: UUID, applicationID: UUID, language: FiveAppLanguage) {
        _model = State(initialValue: ApplicationOfferModel(
            parent: parent, candidateID: candidateID, roleID: roleID, applicationID: applicationID
        ))
        self.language = language
    }

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    private struct DisplayLoad: Equatable {
        let active: Bool
        let reloadID: UUID
    }

    private var displayLoad: DisplayLoad {
        DisplayLoad(active: isVisible && scenePhase == .active, reloadID: reloadID)
    }

    var body: some View {
        List {
            switch model.phase {
            case .idle, .loading:
                ProgressView(copy("offer.checking"))
                    .frame(maxWidth: .infinity, minHeight: 160)
                    .accessibilityIdentifier("offer-status-loading")
            case let .current(record):
                current(record)
            case let .failed(problem):
                failure(problem)
            }
        }
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .navigationTitle(copy("offer.title"))
        .onAppear { isVisible = true }
        .task(id: displayLoad) {
            if displayLoad.active { await model.load() }
        }
        .refreshable {
            if displayLoad.active { await model.load() }
        }
        .onChange(of: scenePhase) {
            if scenePhase != .active { model.retire() }
        }
        .onDisappear {
            isVisible = false
            model.retire()
        }
        .accessibilityIdentifier("application-offer-status")
    }

    @ViewBuilder
    private func current(_ record: ApplicationOfferModel.Record) -> some View {
        Section {
            Text(record.candidateName)
                .font(Font.five.headline)
                .accessibilityAddTraits(.isHeader)
            HiringFact(copy("offer.role"), record.roleTitle ?? copy("candidate.unknownRole"))
        }
        Section(copy("offer.title")) {
            if let offer = record.response.offer {
                HiringFact(copy("offer.status"), copy("offer.status.\(offer.status.rawValue)"))
                    .accessibilityIdentifier("offer-status-value")
                HiringFact(copy("offer.delivery"), copy("offer.delivery.\(offer.delivery.rawValue)"))
                    .accessibilityIdentifier("offer-delivery-value")
                HiringFact(
                    copy("offer.activation"),
                    copy(offer.activated ? "offer.activated" : "offer.notActivated")
                )
                .accessibilityIdentifier("offer-activation-value")
            } else {
                HiringNote(copy("offer.none"), symbol: "doc.text")
                    .accessibilityIdentifier("offer-none-confirmed")
            }
        }
        if let offer = record.response.offer {
            Section(copy("offer.timeline")) {
                timelineFact("offer.timeline.sent", offer.sentAt, identifier: "offer-sent-at")
                timelineFact("offer.timeline.signed", offer.candidateSignedAt, identifier: "offer-candidate-signed-at")
                timelineFact("offer.timeline.expires", offer.expiresAt, identifier: "offer-expires-at")
            }
        }
        Section {
            HiringNote(copy("offer.readOnly"))
        }
    }

    private func timelineFact(_ key: String, _ date: Date?, identifier: String) -> some View {
        HiringFact(
            copy(key), date.map { copy.format("time.cairo", copy.date($0, time: true)) }
                ?? copy("offer.timeline.notRecorded")
        )
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder
    private func failure(_ problem: APIProblem) -> some View {
        if problem.kind == .denied {
            Section {
                HiringNote(copy("offer.denied"), symbol: "lock")
                    .accessibilityIdentifier("offer-status-denied")
                checkAgain
            }
        } else if problem.kind == .notFound {
            Section {
                HiringNote(copy("offer.applicationUnavailable"), symbol: "exclamationmark.circle")
                    .accessibilityIdentifier("offer-application-unavailable")
                checkAgain
            }
        } else if problem.kind == .signedOut || problem.kind == .updateRequired {
            LiveProblemView(problem: problem, language: language) {
                if displayLoad.active { reloadID = UUID() }
            }
        } else {
            Section {
                HiringNote(copy("offer.unknown"), symbol: "exclamationmark.circle")
                    .accessibilityIdentifier("offer-status-unavailable")
                checkAgain
            }
        }
    }

    private var checkAgain: some View {
        Button(copy("offer.checkAgain")) {
            reloadID = UUID()
        }
        .frame(minHeight: CGFloat.five.minTapTarget)
        .accessibilityIdentifier("offer-status-retry")
    }
}
