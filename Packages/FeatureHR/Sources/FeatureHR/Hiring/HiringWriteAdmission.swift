import Foundation

/// Read reach is not permission to change a candidate. Until the generated authority answers
/// for stage and assignment actions, the production page receives the held value.
/// Candidate intake separately uses the server's verified canAdd answer.
struct HiringWriteAdmission: Equatable, Sendable {
    var assignableRoles: Set<UUID> = []
    var stageMoves: Set<UUID> = []
    var stageEmails: Set<UUID> = []

    static let held = Self()
}
