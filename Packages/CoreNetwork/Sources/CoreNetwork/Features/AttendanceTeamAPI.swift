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
    func workPlaces(_ scope: SessionScope) async -> Result<[WorkPlace], APIProblem> {
        await read(scope) { client in
            let data = try await client.listAttendancePlaces().ok.body.json.data
            return try data.places.map { place in
                try WorkPlace(
                    id: AttendanceWire.id(place.id), name: place.name, latitude: place.lat,
                    longitude: place.lng, radiusMeters: place.radiusMeters, active: place.active
                )
            }
        }
    }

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
