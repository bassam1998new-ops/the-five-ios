import CoreNetwork
import Foundation
import Observation

/// Asking for transport or accommodation, with the proof the server requires.
@MainActor
@Observable
final class ServiceRequestModel {
    enum Kind: CaseIterable {
        case transportation, accommodation
    }

    /// The server takes no larger proof.
    static let proofLimit = 5 * 1024 * 1024

    /// Where a proof already is, so trying a send again names the same file.
    private final class Uploaded {
        var key: UUID?
        var path = ""
    }

    let context: HRFeatureContext
    let write: SafeWrite<ServiceDraft, UUID>
    var kind = Kind.transportation
    var trip = TripKind.oneWay
    var origin = ""
    var destination = ""
    var stay = StayKind.hotel
    var city = ""
    var guests = 1
    /// The day of a trip, or the first day of a stay.
    var start = Date()
    var end = Date()
    var amount = ""
    var note = ""
    private(set) var proof: DocumentFile?
    private(set) var rejection: PickedFile.Rejection?

    init(context: HRFeatureContext) {
        self.context = context
        let uploaded = Uploaded()
        let api = context.ownAPI(.requests, requiring: [.uploads])
        write = SafeWrite { draft, key in
            if uploaded.key != key {
                switch await api.uploadRequestProof(context.scope, requestKey: key, draft.proof) {
                case let .success(path):
                    guard context.admitsOwn(.requests, requiring: [.uploads]), !Task.isCancelled else {
                        return .failure(APIProblem(.signedOut))
                    }
                    uploaded.path = path
                    uploaded.key = key
                case let .failure(problem):
                    return .failure(problem)
                }
            }
            guard context.admitsOwn(.requests, requiring: [.uploads]), !Task.isCancelled else {
                return .failure(APIProblem(.signedOut))
            }
            return await api.sendServiceRequest(context.scope, key: key, draft, proofPath: uploaded.path)
        }
        _ = context.onRetirement { [weak self] in
            uploaded.key = nil
            uploaded.path = ""
            self?.write.retire()
            self?.proof = nil
            self?.origin = ""
            self?.destination = ""
            self?.city = ""
            self?.amount = ""
            self?.note = ""
        }
    }

    /// An amount is optional, but what is typed must be a number to be sent at all.
    var isAmountInvalid: Bool {
        !HiringInput.clean(amount).isEmpty && HiringInput.amount(amount) == nil
    }

    /// Nil until there is a proof and an amount that can be sent. The server says what else is wrong.
    var draft: ServiceDraft? {
        guard context.admitsOwn(.requests, requiring: [.uploads]), let proof, !isAmountInvalid else { return nil }
        let detail: ServiceDetail = switch kind {
        case .transportation:
            .transportation(trip: trip, origin: HiringInput.clean(origin), destination: HiringInput.clean(destination))
        case .accommodation:
            .accommodation(stay: stay, city: HiringInput.clean(city), guests: guests)
        }
        let first = WorkplaceTime.day(of: start)
        return ServiceDraft(
            detail: detail, startDay: first, endDay: kind == .transportation ? first : WorkplaceTime.day(of: end),
            amountEGP: HiringInput.amount(amount).map { NSDecimalNumber(decimal: $0).doubleValue },
            note: HiringInput.clean(note), proof: proof
        )
    }

    /// A clean form, unless a send is still waiting to be checked.
    func compose() {
        guard context.admitsOwn(.requests, requiring: [.uploads]), write.unconfirmedDraft == nil,
              !write.isSending else { return }
        write.clear()
        kind = .transportation
        trip = .oneWay
        origin = ""
        destination = ""
        stay = .hotel
        city = ""
        guests = 1
        start = Date()
        end = Date()
        amount = ""
        note = ""
        proof = nil
        rejection = nil
    }

    func choose(_ url: URL) {
        guard context.admitsOwn(.requests, requiring: [.uploads]), !write.isSending,
              write.unconfirmedDraft == nil else { return }
        switch PickedFile.read(url, limit: Self.proofLimit) {
        case let .success(file):
            proof = file
            rejection = nil
        case let .failure(problem):
            proof = nil
            rejection = problem
        }
    }

    func send() async {
        guard let draft else { return }
        await write.send(draft)
        if let problem = write.problem {
            context.noteEmployeeProblem(problem)
        }
    }
}
