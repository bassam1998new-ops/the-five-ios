import CoreNetwork
import Foundation
import Observation

/// The text of the pin form, and what is wrong with it.
struct PinDraft: Equatable {
    enum Field: String {
        case latitude, longitude, radius, accuracy
    }

    var latitude = ""
    var longitude = ""
    var radius = "150"
    var accuracy = "150"

    init(pin: PlacePin? = nil) {
        guard let pin else { return }
        latitude = String(pin.latitude)
        longitude = String(pin.longitude)
        radius = String(Int(pin.radiusMeters.rounded()))
    }

    var coordinate: (latitude: Double, longitude: Double)? {
        guard let lat = PlaceDraft.number(latitude, in: -90 ... 90),
              let lng = PlaceDraft.number(longitude, in: -180 ... 180)
        else { return nil }
        return (lat, lng)
    }

    var invalidFields: Set<Field> {
        var fields: Set<Field> = []
        if PlaceDraft.number(latitude, in: -90 ... 90) == nil {
            fields.insert(.latitude)
        }
        if PlaceDraft.number(longitude, in: -180 ... 180) == nil {
            fields.insert(.longitude)
        }
        if PlaceDraft.number(radius, in: 20 ... 1000) == nil {
            fields.insert(.radius)
        }
        if PlaceDraft.number(accuracy, in: 5 ... 1000) == nil {
            fields.insert(.accuracy)
        }
        return fields
    }

    var change: PlaceChange? {
        guard invalidFields.isEmpty, let coordinate,
              let meters = PlaceDraft.number(radius, in: 20 ... 1000),
              let limit = PlaceDraft.number(accuracy, in: 5 ... 1000)
        else { return nil }
        return .pin(
            latitude: coordinate.latitude, longitude: coordinate.longitude,
            radiusMeters: Int(meters.rounded()), maxAccuracyMeters: Int(limit.rounded())
        )
    }

    /// A point chosen on the map, kept to about ten centimetres.
    mutating func set(latitude: Double, longitude: Double) {
        self.latitude = String((latitude * 1_000_000).rounded() / 1_000_000)
        self.longitude = String((longitude * 1_000_000).rounded() / 1_000_000)
    }
}

/// One place: rename it, pin it, or delete it.
@MainActor
@Observable
final class PlaceChangeModel {
    enum Phase: Equatable {
        case idle
        case sending
        case saved
        /// The reread shows the intended state, not an original confirmed receipt.
        case observed
        /// Refused, with the server's reason.
        case refused(APIProblem)
        /// The answer was lost and the places could not be read. Nothing is sent again until they are.
        case unconfirmed(PlaceChange)
        /// The places were read after a lost answer, and the change is not there.
        case notSaved
    }

    let list: PlacesModel
    let placeID: UUID
    private var reviewedPlace: PlaceSetup
    private(set) var phase = Phase.idle {
        didSet {
            switch phase {
            case let .unconfirmed(change): list.unanswered[placeID] = change
            case .sending: break
            default: list.unanswered[placeID] = nil
            }
        }
    }

    private(set) var deleted = false
    private(set) var showsInvalid = false
    var name: String
    var pin: PinDraft

    init(list: PlacesModel, place: PlaceSetup) {
        self.list = list
        placeID = place.id
        reviewedPlace = place
        name = place.name
        pin = PinDraft(pin: place.pins.first)
        if let change = list.unanswered[place.id] {
            phase = .unconfirmed(change)
        }
        context.onRetirement { [weak self] in
            self?.name = ""
            self?.pin = PinDraft()
            self?.phase = .idle
        }
    }

    private var context: HRFeatureContext {
        list.context
    }

    var place: PlaceSetup? {
        context.isCurrent() ? list.places.value?.first { $0.id == placeID } : nil
    }

    /// While this is false nothing new may be sent.
    var canSend: Bool {
        guard context.isCurrent(), list.places.problem == nil, !list.places.isLoading,
              place != nil, place == reviewedPlace else { return false }
        return switch phase {
        case .sending, .unconfirmed: false
        default: true
        }
    }

    var needsReview: Bool {
        guard context.isCurrent(), phase != .sending else { return false }
        if case .unconfirmed = phase { return false }
        return list.places.problem != nil || (place != nil && place != reviewedPlace)
    }

    func reviewCurrent() async {
        guard needsReview else { return }
        await list.load()
        guard context.isCurrent(), list.places.problem == nil, let place else { return }
        reviewedPlace = place
        name = place.name
        pin = PinDraft(pin: place.pins.first)
        phase = .idle
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func rename() async {
        guard (1 ... 80).contains(trimmedName.count) else {
            showsInvalid = true
            return
        }
        await send(.rename(trimmedName))
    }

    func savePin() async {
        guard let change = pin.change else {
            showsInvalid = true
            return
        }
        await send(change)
    }

    func delete() async {
        await send(.delete)
    }

    /// Reads the places to learn what happened to a change whose answer was lost.
    func check() async {
        guard context.isCurrent(), case let .unconfirmed(change) = phase else { return }
        phase = .sending
        await resolve(change)
    }

    private func send(_ change: PlaceChange) async {
        guard canSend else { return }
        showsInvalid = false
        phase = .sending
        let result = await context.managementAPI.changeWorkPlace(context.scope, place: placeID, change)
        guard context.isCurrent() else { return }
        switch result {
        case .success:
            finish(change, confirmed: true)
            await list.load()
            if let place { reviewedPlace = place }
        case let .failure(problem) where problem.leavesWriteUnconfirmed:
            await resolve(change)
        case let .failure(problem):
            phase = .refused(problem)
            if [.signedOut, .denied, .updateRequired].contains(problem.kind) {
                context.reportManagementProblem(problem)
            }
            // The place may have gone or changed since it was opened.
            await list.load()
        }
    }

    private func resolve(_ change: PlaceChange) async {
        await list.load()
        guard context.isCurrent() else { return }
        guard list.places.problem == nil, let places = list.places.value else {
            phase = .unconfirmed(change)
            return
        }
        if change.isShown(in: places, for: placeID) {
            finish(change, confirmed: false)
        } else {
            phase = .notSaved
        }
        if let place { reviewedPlace = place }
    }

    private func finish(_ change: PlaceChange, confirmed: Bool) {
        phase = confirmed ? .saved : .observed
        deleted = confirmed && change == .delete
    }
}
