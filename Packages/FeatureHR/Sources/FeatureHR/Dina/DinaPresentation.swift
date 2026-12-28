import Foundation

/// The current phone stream has no workspace tool events or write intents. Only the web's
/// general-answer starters are advertised; a payroll, attendance or approval shortcut would lie.
enum DinaStarter: String, CaseIterable, Sendable {
    case message, topic

    var symbol: String {
        switch self {
        case .message: "square.and.pencil"
        case .topic: "magnifyingglass"
        }
    }

    var labelKey: String { "starter.\(rawValue)" }
    var promptKey: String { "starter.\(rawValue).prompt" }
}

/// Actual scroll geometry, not an assumed timer or the last message's text length.
struct DinaScrollReading: Equatable, Sendable {
    let top: CGFloat
    let height: CGFloat
    let viewport: CGFloat

    var distance: CGFloat { max(0, top + height - viewport) }
}

/// Stream growth and keyboard resizing do not mean the viewer has chosen to leave the bottom.
/// A genuine scroll away from the edge does; Jump to Latest deliberately rearms following.
struct DinaScrollFollow: Equatable, Sendable {
    private(set) var reading: DinaScrollReading?
    private(set) var followsLatest = true

    var showsJump: Bool { !followsLatest && (reading?.distance ?? 0) > 80 }

    mutating func observe(_ next: DinaScrollReading) {
        if next.distance <= 80 {
            followsLatest = true
        } else if let previous = reading {
            let sameSize = abs(previous.height - next.height) < 1 && abs(previous.viewport - next.viewport) < 1
            if sameSize, abs(previous.top - next.top) > 1 {
                followsLatest = false
            }
        }
        reading = next
    }

    mutating func manualScroll() { followsLatest = false }

    mutating func endManualScroll() {
        if let reading, reading.distance <= 80 { followsLatest = true }
    }

    mutating func jump() { followsLatest = true }

    mutating func reset() { self = DinaScrollFollow() }
}
