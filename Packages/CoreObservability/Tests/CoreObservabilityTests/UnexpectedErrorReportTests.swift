import CoreObservability
import Foundation
import Testing

struct UnexpectedErrorReportTests {
    private struct Unreadable: Error {}
    private let failure = SanitizedError(Unreadable())

    private func report(_ metadata: [String: String], error: SanitizedError? = nil) -> UnexpectedErrorReport? {
        UnexpectedErrorReport(error ?? failure, requestId: "synthetic-id", metadata: metadata)
    }

    @Test func serverFaultsAreReportedAndAnswersThePersonSeesAreNot() {
        #expect(report(["statusCode": "500"]) != nil)
        #expect(report(["statusCode": "503"]) != nil)
        for status in ["400", "401", "403", "404", "409", "422", "429"] {
            #expect(report(["statusCode": status]) == nil, "\(status)")
        }
    }

    @Test func anAnswerTheAppCannotReadIsReportedAndALostConnectionIsNot() {
        #expect(report([:]) != nil)
        #expect(report([:], error: SanitizedError(URLError(.notConnectedToInternet))) == nil)
        #expect(report([:], error: SanitizedError(URLError(.cancelled))) == nil)
        #expect(report([:], error: SanitizedError(CancellationError())) == nil)
    }

    @Test func onlyTheAllowedFieldsAreKept() throws {
        let note = "Fictional employee asked for family leave"
        let made = try #require(report([
            "statusCode": "500", "method": "POST", "routeTemplate": "/v1/hr/leaves/{id}", "note": note, "path": note,
        ]))
        #expect(made.name == "Unreadable")
        #expect(made.tags == [
            "statusCode": "500", "method": "POST", "routeTemplate": "/v1/hr/leaves/{id}",
            "domain": failure.domain, "code": "0", "requestId": "synthetic-id",
        ])
        #expect(!made.fingerprint.contains("synthetic-id"))
    }

    @Test func aCallerCannotPutFreeTextIntoAllowedTransportValues() throws {
        let note = "Fictional employee asked for family leave"
        #expect(UnexpectedErrorReport(failure, requestId: note, metadata: ["statusCode": note]) == nil)
        #expect(report(["statusCode": "700"]) == nil)
        let made = try #require(UnexpectedErrorReport(
            failure, requestId: note, metadata: [
                "method": note, "routeTemplate": note, "domain": note, "code": note, "requestId": note,
            ]
        ))
        #expect(made.tags == ["domain": failure.domain, "code": "0"])
        #expect(!made.fingerprint.joined().contains(note))
    }

    @Test func theEnvironmentIsOnePlainWord() {
        func environment(_ value: String) -> String? {
            ObservabilityConfiguration.load(from: ["SENTRY_ENVIRONMENT": value]).environment
        }
        #expect(environment("staging") == "staging")
        for refused in ["", "$(SENTRY_ENVIRONMENT)", "https://example.invalid", "example.invalid", "Two words"] {
            #expect(environment(refused) == nil, "\(refused)")
        }
    }
}
