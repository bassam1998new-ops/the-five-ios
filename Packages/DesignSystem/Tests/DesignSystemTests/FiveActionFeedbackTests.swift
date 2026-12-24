@testable import DesignSystem
import Foundation
import Testing

struct FiveActionFeedbackTests {
    @Test func initialOrReplayedFeedbackIsSilent() {
        let existingID = UUID()
        let firstResultID = UUID()
        let secondResultID = UUID()
        var gate = FiveActionFeedbackGate()

        let initial = gate.shouldDeliver(existingID)
        #expect(!initial)
        let idle = gate.shouldDeliver(nil)
        #expect(!idle)
        let initialReplay = gate.shouldDeliver(existingID)
        #expect(!initialReplay)
        let firstResult = gate.shouldDeliver(firstResultID)
        #expect(firstResult)
        let duplicate = gate.shouldDeliver(firstResultID)
        #expect(!duplicate)
        let secondResult = gate.shouldDeliver(secondResultID)
        #expect(secondResult)
        let earlierReplay = gate.shouldDeliver(firstResultID)
        #expect(!earlierReplay)
    }

    @Test func firstNewResultAfterIdleIsDeliveredOnce() {
        let resultID = UUID()
        var gate = FiveActionFeedbackGate()
        let initial = gate.shouldDeliver(nil)
        #expect(!initial)
        let result = gate.shouldDeliver(resultID)
        #expect(result)
        let idle = gate.shouldDeliver(nil)
        #expect(!idle)
        let replay = gate.shouldDeliver(resultID)
        #expect(!replay)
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
