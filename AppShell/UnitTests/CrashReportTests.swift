// Sentry's own event type exists only where the kit is built.
#if os(iOS) && canImport(CrashReportsSentry)
import CoreObservability
@testable import CrashReportsSentry
import Sentry
import Testing

@Suite("Crash reports")
struct CrashReportTests {
    private static let note = "Fictional employee asked for family leave"

    @Test func nothingWrittenOrPersonalLeavesThePhone() throws {
        let note = Self.note
        let event = Event(level: .fatal)
        event.message = SentryMessage(formatted: note)
        event.user = User(userId: note)
        event.serverName = note
        event.transaction = note
        event.extra = ["note": note]
        event.tags = ["note": note, "method": "POST"]
        event.breadcrumbs = [Breadcrumb(level: .info, category: note)]
        event.context = [
            "device": ["name": note, "model": "iPhone"], "culture": ["timezone": note], "note": ["note": note],
        ]
        let exception = Exception(value: note, type: "NSRangeException")
        exception.mechanism = Mechanism(type: "nsexception")
        exception.mechanism?.desc = note
        exception.mechanism?.data = ["note": note]
        event.exceptions = [exception]

        let sent = try #require(SentryEventScrubber.scrub(event))
        #expect(sent.exceptions?.first?.type == "NSRangeException")
        #expect(sent.tags == ["method": "POST"])
        #expect(sent.context?["device"]?["model"] as? String == "iPhone")
        #expect(!String(describing: sent.serialize()).contains(note))
    }

    @Test func anErrorKeepsItsTypeAndRequest() throws {
        let error = SanitizedError(CocoaError(.coderReadCorrupt))
        let report = try #require(UnexpectedErrorReport(error, requestId: "synthetic-id", metadata: ["method": "GET"]))
        let sent = try #require(SentryEventScrubber.scrub(SentryCrashReporter.event(for: report)))
        #expect(sent.exceptions?.first?.type == error.typeName)
        #expect(sent.tags?["requestId"] == "synthetic-id")
        #expect(sent.fingerprint == report.fingerprint)
    }
}
#endif
