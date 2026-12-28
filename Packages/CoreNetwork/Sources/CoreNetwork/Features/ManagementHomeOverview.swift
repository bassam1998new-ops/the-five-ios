import Foundation

/// Only exact caller-visible counts are numbers; a bounded read is never a total.
public enum ManagementHomeReading: Equatable, Sendable {
    case loaded(Int), partial(Int), unavailable, notAdmitted

    public var isAdmitted: Bool { self != .notAdmitted }
}

public struct ManagementHomeOverview: Equatable, Sendable {
    public enum TileID: String, Hashable, Sendable {
        case people, roles, interviews
    }

    public enum Destination: String, Equatable, Sendable {
        case people, roles, calendar
    }

    public struct Tile: Equatable, Sendable, Identifiable {
        public let id: TileID
        public let destination: Destination?
        public let reading: ManagementHomeReading
    }

    public let evaluatedForCairoDate: String
    public let authorityRevision: Int
    public let tiles: [Tile]
    /// These are just the phone leave/correction queues, not the entire web Action Centre.
    public let leave: ManagementHomeReading
    public let attendanceCorrection: ManagementHomeReading
}

enum ManagementHomeProjection {
    static func overview(
        _ data: Components.Schemas.HomeResponse.dataPayload, revision: Int, day: String
    ) throws -> ManagementHomeOverview? {
        // An older server may omit the additive reading. It has not proved an empty overview.
        guard let overview = data.managementOverview else { return nil }
        guard overview.authorityRevision == revision,
              overview.evaluatedForCairoDate == day,
              ServerDate.isDay(day), overview.tiles.count <= 3
        else { throw APIProblem(.unreachable) }

        let tiles = try overview.tiles.map { tile in
            guard let id = ManagementHomeOverview.TileID(rawValue: tile.id.rawValue)
            else { throw APIProblem(.unreachable) }
            let destination = tile.destination.flatMap {
                ManagementHomeOverview.Destination(rawValue: $0.rawValue)
            }
            guard validDestination(id, destination) else { throw APIProblem(.unreachable) }
            let reading: ManagementHomeReading = switch tile.reading {
            case let .case1(value): try .loaded(verifiedCount(value.count))
            case let .case2(value): try .partial(verifiedCount(value.loadedCount))
            case .case3: .unavailable
            case .case4: .notAdmitted
            }
            return ManagementHomeOverview.Tile(id: id, destination: destination, reading: reading)
        }
        guard Set(tiles.map(\.id)).count == tiles.count else { throw APIProblem(.unreachable) }
        let leave: ManagementHomeReading = switch overview.mobileApprovals.leave {
        case let .case1(value): try .loaded(verifiedCount(value.count))
        case let .case2(value): try .partial(verifiedCount(value.loadedCount))
        case .case3: .unavailable
        case .case4: .notAdmitted
        }
        let correction: ManagementHomeReading = switch overview.mobileApprovals.attendanceCorrection {
        case let .case1(value): try .loaded(verifiedCount(value.count))
        case let .case2(value): try .partial(verifiedCount(value.loadedCount))
        case .case3: .unavailable
        case .case4: .notAdmitted
        }
        return ManagementHomeOverview(
            evaluatedForCairoDate: day, authorityRevision: revision, tiles: tiles,
            leave: leave, attendanceCorrection: correction
        )
    }

    private static func validDestination(
        _ id: ManagementHomeOverview.TileID, _ destination: ManagementHomeOverview.Destination?
    ) -> Bool {
        switch id {
        case .people: destination == .people
        case .roles: destination == .roles
        case .interviews: destination == nil || destination == .calendar
        }
    }

    private static func verifiedCount(_ count: Int) throws -> Int {
        guard (0 ... 9_007_199_254_740_991).contains(count) else { throw APIProblem(.unreachable) }
        return count
    }
}
