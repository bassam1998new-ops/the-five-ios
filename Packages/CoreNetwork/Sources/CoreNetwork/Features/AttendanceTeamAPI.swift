import CoreAuth
import Foundation

public struct TeamMemberDay: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let name: String
    public let state: AttendanceState
    public let checkInAt: Date?
    public let checkOutAt: Date?
    public let placeName: String?
}

public struct TeamDay: Sendable, Equatable {
    public let day: String
    public let members: [TeamMemberDay]
    public let total: Int
    public let present: Int
    public let late: Int
    public let absent: Int
    public let leave: Int
    public let notStarted: Int
}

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
    func teamAttendance(_ scope: SessionScope, day: String) async -> Result<TeamDay, APIProblem> {
        await read(scope) { client in
            let data = try await client.getTeamAttendance(query: .init(date: day)).ok.body.json.data
            guard data.date == day else { throw APIProblem(.unreachable) }
            let members = try data.items.map { item in
                try TeamMemberDay(
                    id: AttendanceWire.id(item.employeeId), name: item.name, state: AttendanceState(item.status),
                    checkInAt: AttendanceWire.instant(ifPresent: item.checkInAt),
                    checkOutAt: AttendanceWire.instant(ifPresent: item.checkOutAt), placeName: item.placeName
                )
            }
            let summary = data.summary
            return TeamDay(
                day: data.date, members: members, total: summary.total, present: summary.present,
                late: summary.late, absent: summary.absent, leave: summary.leave, notStarted: summary.notStarted
            )
        }
    }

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
