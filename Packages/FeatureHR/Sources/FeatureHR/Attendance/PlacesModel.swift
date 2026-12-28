import CoreNetwork
import Foundation
import Observation

/// The text of the add-place form, and what is wrong with it.
struct PlaceDraft: Equatable {
    enum Field: String, CaseIterable {
        case name, latitude, longitude, radius
    }

    var name = ""
    var latitude = ""
    var longitude = ""
    var radius = "150"
    var active = true

    var invalidFields: Set<Field> {
        var fields: Set<Field> = []
        if !(1 ... 160).contains(trimmedName.count) {
            fields.insert(.name)
        }
        if Self.number(latitude, in: -90 ... 90) == nil {
            fields.insert(.latitude)
        }
        if Self.number(longitude, in: -180 ... 180) == nil {
            fields.insert(.longitude)
        }
        if Self.number(radius, in: 10 ... 10000) == nil {
            fields.insert(.radius)
        }
        return fields
    }

    var place: NewWorkPlace? {
        guard invalidFields.isEmpty, let lat = Self.number(latitude, in: -90 ... 90),
              let lng = Self.number(longitude, in: -180 ... 180),
              let meters = Self.number(radius, in: 10 ... 10000)
        else { return nil }
        return NewWorkPlace(name: trimmedName, latitude: lat, longitude: lng, radiusMeters: meters, active: active)
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Reads Western, Arabic and Persian digits, and either decimal mark.
    static func number(_ text: String, in range: ClosedRange<Double>) -> Double? {
        let western = text.trimmingCharacters(in: .whitespacesAndNewlines).map { character -> String in
            if let digit = character.wholeNumberValue, character.isNumber {
                return String(digit)
            }
            return character == "," || character == "٫" ? "." : String(character)
        }.joined()
        guard let value = Double(western), range.contains(value) else { return nil }
        return value
    }
}

@MainActor
@Observable
final class PlacesModel {
    let context: HRFeatureContext
    private(set) var places = LiveLoad<[PlaceSetup]>()
    let write: SafeWrite<NewWorkPlace, WorkPlace>
    var draft = PlaceDraft()
    /// Changes still waiting to be read back, so leaving a place does not allow a second send.
    var unanswered: [UUID: PlaceChange] = [:]
    private(set) var showsInvalid = false

    init(context: HRFeatureContext) {
        self.context = context
        write = SafeWrite { [context] place, key in
            await context.managementAPI.addWorkPlace(context.scope, key: key, place)
        }
        context.onRetirement { [weak self] in self?.retire() }
    }

    private func retire() {
        places = LiveLoad()
        write.retire()
        draft = PlaceDraft()
        unanswered = [:]
        showsInvalid = false
    }

    func load() async {
        guard context.isCurrent() else { return }
        await note(places.load { [context] in await context.managementAPI.placeSetup(context.scope) })
    }

    func save() async {
        guard context.isCurrent(), places.value != nil, places.problem == nil, !places.isLoading else { return }
        guard let place = draft.place else {
            showsInvalid = true
            return
        }
        showsInvalid = false
        await write.send(place)
        if write.isSaved {
            await load()
        } else {
            note(write.problem)
        }
    }

    func closeForm() {
        if write.isSaved {
            draft = PlaceDraft()
        }
        showsInvalid = false
        write.clear()
    }

    private func note(_ problem: APIProblem?) {
        context.reportManagementProblem(problem)
    }
}
