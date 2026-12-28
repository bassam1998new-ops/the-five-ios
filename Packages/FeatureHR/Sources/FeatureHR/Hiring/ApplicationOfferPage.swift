import CoreNetwork
import DesignSystem
import SwiftUI

/// A private, read-only offer status for the selected application, with distinct unavailable states.
struct ApplicationOfferPage: View {
    @State private var model: ApplicationOfferModel
    @Environment(\.scenePhase) private var scenePhase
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
        .navigationTitle(copy("offer.title"))
        .task(id: scenePhase) {
            if scenePhase == .active { await model.load() } else { model.retire() }
        }
        .refreshable { await model.load() }
        .onDisappear { model.retire() }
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
        Section {
            HiringNote(copy("offer.readOnly"))
        }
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
            LiveProblemView(problem: problem, language: language, retry: model.load)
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
            Task { await model.load() }
        }
        .frame(minHeight: CGFloat.five.minTapTarget)
        .accessibilityIdentifier("offer-status-retry")
    }
}
