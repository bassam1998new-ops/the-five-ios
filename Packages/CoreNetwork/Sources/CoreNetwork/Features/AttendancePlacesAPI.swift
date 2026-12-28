import CoreAuth
import Foundation

public struct WorkPlace: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let name: String
    public let latitude: Double
    public let longitude: Double
    public let radiusMeters: Double
    public let active: Bool
}

public struct NewWorkPlace: Sendable, Equatable {
    public let name: String
    public let latitude: Double
    public let longitude: Double
    public let radiusMeters: Double
    public let active: Bool

    public init(name: String, latitude: Double, longitude: Double, radiusMeters: Double, active: Bool) {
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.radiusMeters = radiusMeters
        self.active = active
    }
}

public extension LiveAPI {
    func addWorkPlace(_ scope: SessionScope, key: UUID, _ place: NewWorkPlace) async -> Result<WorkPlace, APIProblem> {
        await write(scope, key: key) { client, header in
            let data = try await client.createAttendancePlace(
                headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(
                    name: place.name, lat: place.latitude, lng: place.longitude,
                    radiusMeters: place.radiusMeters, active: place.active
                ))
            ).created.body.json.data
            return try WorkPlace(
                id: AttendanceWire.id(data.id), name: data.name, latitude: data.lat, longitude: data.lng,
                radiusMeters: data.radiusMeters, active: data.active
            )
        }
    }
}

/// Where a place is checked in at. Nil coordinates never appear here: an unpinned place has no pin.
public struct PlacePin: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let name: String
    public let latitude: Double
    public let longitude: Double
    public let radiusMeters: Double
}

public struct PlaceSetup: Sendable, Equatable, Hashable, Identifiable {
    public let id: UUID
    public let name: String
    public let pins: [PlacePin]
    public let spotPhotos: Int
    public let spotReady: Bool

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// One change to a place. None of these takes a retry key, so after a lost answer the places are read
/// to learn whether it happened.
public enum PlaceChange: Sendable, Equatable {
    case rename(String)
    case pin(latitude: Double, longitude: Double, radiusMeters: Int, maxAccuracyMeters: Int)
    case delete

    /// Whether the places as they are now already show this change.
    public func isShown(in places: [PlaceSetup], for id: UUID) -> Bool {
        let place = places.first { $0.id == id }
        switch self {
        case let .rename(name): return place?.name == name
        case let .pin(latitude, longitude, radius, _):
            // The accuracy limit is not read back, so the pin and its distance are what can be compared.
            return place?.pins.contains {
                abs($0.latitude - latitude) < 0.000_001 && abs($0.longitude - longitude) < 0.000_001
                    && Int($0.radiusMeters.rounded()) == radius
            } ?? false
        case .delete: return place == nil
        }
    }
}

public extension LiveAPI {
    func placeSetup(_ scope: SessionScope) async -> Result<[PlaceSetup], APIProblem> {
        await read(scope) { client in
            let data = try await client.getAttendancePlacesSetup().ok.body.json.data
            return try data.places.map { place in
                let pins = try place.checkpoints.map { pin in
                    try PlacePin(
                        id: AttendanceWire.id(pin.id), name: pin.name, latitude: pin.lat, longitude: pin.lng,
                        radiusMeters: pin.radiusM
                    )
                }
                return try PlaceSetup(
                    id: AttendanceWire.id(place.id), name: place.name, pins: pins,
                    spotPhotos: place.spot.photos, spotReady: place.spot.ready
                )
            }
        }
    }

    func changeWorkPlace(_ scope: SessionScope, place: UUID, _ change: PlaceChange) async -> Result<Bool, APIProblem> {
        let id = place.uuidString.lowercased()
        // No header is sent; `write` is used so that a confirmed answer is always returned.
        return await write(scope, key: UUID()) { client, _ in
            switch change {
            case let .rename(name):
                _ = try await client.patchAttendancePlacesId(path: .init(id: id), body: .json(.init(name: name))).ok
            case let .pin(latitude, longitude, radius, accuracy):
                _ = try await client.postAttendancePlacesIdPin(
                    path: .init(id: id),
                    body: .json(.init(lat: latitude, lng: longitude, radiusM: radius, maxAccuracyM: accuracy))
                ).ok
            case .delete:
                _ = try await client.deleteAttendancePlacesId(path: .init(id: id)).ok
            }
            return true
        }
    }
}
