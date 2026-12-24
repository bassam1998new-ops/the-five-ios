@testable import DesignSystem
import Foundation
import Testing

struct FiveActionFeedbackTests {
    @Test func initialOrReplayedFeedbackIsSilent() {
        let existingID = UUID()
        let firstResultID = UUID()
        let secondResultID = UUID()
        var gate = FiveActionFeedbackGate()

        #expect(!gate.shouldDeliver(existingID))
        #expect(!gate.shouldDeliver(nil))
        #expect(!gate.shouldDeliver(existingID))
        #expect(gate.shouldDeliver(firstResultID))
        #expect(!gate.shouldDeliver(firstResultID))
        #expect(gate.shouldDeliver(secondResultID))
        #expect(!gate.shouldDeliver(firstResultID))
    }

    @Test func firstNewResultAfterIdleIsDeliveredOnce() {
        let resultID = UUID()
        var gate = FiveActionFeedbackGate()
        #expect(!gate.shouldDeliver(nil))
        #expect(gate.shouldDeliver(resultID))
        #expect(!gate.shouldDeliver(nil))
        #expect(!gate.shouldDeliver(resultID))
    }

    @Test func outcomeHapticsHaveDistinctSemantics() {
        #expect(FiveActionFeedback.Kind.success.haptic == .approve)
        #expect(FiveActionFeedback.Kind.failure.haptic == .error)
        #expect(FiveActionFeedback.Kind.warning.haptic == .warning)
        #expect(FiveActionFeedback.Kind.information.haptic == nil)
    }

    @Test func inlineStatusTextRemainsLegible() throws {
        for dark in [false, true] {
            let foreground = try #require(FiveColorCatalog.rgba(named: "inkSecondary", dark: dark))
            let background = try #require(FiveColorCatalog.rgba(named: "grouped", dark: dark))
            #expect(FiveContrast.ratio(foreground: foreground, background: background) >= 4.5)
        }
    }
}
