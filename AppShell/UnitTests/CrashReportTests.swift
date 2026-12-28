// Sentry's own event type exists only where the kit is built.
#if os(iOS) && canImport(CrashReportsSentry)
import CoreObservability
@testable import CrashReportsSentry
import Foundation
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
        #expect(sent.tags == nil && sent.fingerprint == nil)
        #expect(sent.context?["device"]?["model"] as? String == "iPhone")
        #expect(!String(describing: sent.serialize()).contains(note))
    }

    @Test func allowedNativeFieldsCannotCarryArbitraryText() throws {
        let note = Self.note
        let event = Event(level: .fatal)
        event.tags = Dictionary(uniqueKeysWithValues: UnexpectedErrorReport.tagNames.map { ($0, note) })
        event.fingerprint = [note]
        event.environment = note
        event.releaseName = note
        event.dist = note
        event.platform = note
        event.context = [
            "app": ["app_identifier": note, "app_version": note, "app_build": note],
            "device": ["family": note, "model": "iPhone 17 Pro", "model_id": note, "arch": note],
            "os": ["name": note, "version": note, "build": note],
        ]
        let frame = Frame()
        frame.instructionAddress = "0x1234"
        frame.imageAddress = note
        frame.fileName = note
        frame.function = note
        frame.module = note
        frame.package = note
        frame.contextLine = note
        frame.preContext = [note]
        frame.postContext = [note]
        frame.vars = ["private": note]
        let stack = SentryStacktrace(frames: [frame], registers: ["x0": note])
        event.stacktrace = stack
        let thread = SentryThread(threadId: 1)
        thread.name = note
        thread.stacktrace = stack
        event.threads = [thread]
        let exception = Exception(value: note, type: note)
        exception.module = note
        exception.mechanism = Mechanism(type: note)
        exception.mechanism?.helpLink = note
        exception.stacktrace = stack
        event.exceptions = [exception]
        let image = DebugMeta()
        image.debugID = UUID().uuidString
        image.type = "macho"
        image.codeFile = note
        image.imageAddress = "0x1234"
        event.debugMeta = [image]

        let sent = try #require(SentryEventScrubber.scrub(event))
        #expect(sent.eventId == event.eventId)
        #expect(sent.tags == nil && sent.fingerprint == nil)
        #expect(sent.exceptions?.first?.type == SentryEventScrubber.hidden)
        #expect(sent.stacktrace?.frames.first?.instructionAddress == "0x1234")
        #expect(sent.debugMeta?.first?.imageAddress == "0x1234")
        #expect(sent.context?["device"]?["model"] as? String == "iPhone 17 Pro")
        #expect(!String(describing: sent.serialize()).contains(note))
    }

    @Test func aNativeEventWithoutAnExceptionKeepsItsIdentityAndSafeClassification() throws {
        let event = Event(level: .fatal)
        event.message = SentryMessage(formatted: Self.note)
        let sent = try #require(SentryEventScrubber.scrub(event))
        #expect(sent.eventId == event.eventId && sent.level == .fatal)
        #expect(sent.exceptions?.first?.type == "NativeDiagnostic")
        #expect(!String(describing: sent.serialize()).contains(Self.note))
    }

    @Test func anErrorKeepsItsTypeAndRequest() throws {
        let error = SanitizedError(CocoaError(.coderReadCorrupt))
        let report = try #require(UnexpectedErrorReport(error, requestId: "synthetic-id", metadata: ["method": "GET"]))
        let event = SentryCrashReporter.event(for: report)
        event.tags = ["method": Self.note, "requestId": Self.note]
        event.fingerprint = [Self.note]
        event.exceptions = [Exception(value: Self.note, type: Self.note)]
        let sent = try #require(SentryEventScrubber.scrub(event))
        #expect(sent.exceptions?.first?.type == error.typeName)
        #expect(sent.tags?["requestId"] == "synthetic-id")
        #expect(sent.fingerprint == report.fingerprint)
        #expect(!String(describing: sent.serialize()).contains(Self.note))
        let repeated = try #require(SentryEventScrubber.scrub(event))
        #expect(repeated.tags == nil && repeated.fingerprint == nil)
        #expect(!String(describing: repeated.serialize()).contains(Self.note))
    }
}
#endif
