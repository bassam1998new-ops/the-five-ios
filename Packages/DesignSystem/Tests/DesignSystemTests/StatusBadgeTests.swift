@testable import DesignSystem
import Testing

struct StatusBadgeTests {
    @Test func allFiveStatesHaveDistinctLabelsAndDotColors() {
        let kinds = FiveStatusKind.allCases
        #expect(kinds.count == 5)
        let english = kinds.map { $0.defaultLabel(arabic: false) }
        let arabic = kinds.map { $0.defaultLabel(arabic: true) }
        #expect(Set(english).count == 5)
        #expect(Set(arabic).count == 5)
        #expect(english == ["Pending", "Approved", "Rejected", "Overdue", "Draft"])

        let dots = kinds.map(\.dotAssetName)
        #expect(Set(dots).count >= 4)
        for kind in kinds {
            #expect(!kind.defaultLabel(arabic: false).isEmpty)
            #expect(!kind.dotAssetName.isEmpty)
            #expect(!kind.foregroundAssetName.isEmpty)
            #expect(!kind.backgroundAssetName.isEmpty)
            #expect(kind.usesDotAndLabel)
        }
    }

    @Test func statusNeverReliesOnColorAlone() {
        for kind in FiveStatusKind.allCases {
            #expect(kind.usesDotAndLabel)
            #expect(kind.defaultLabel(arabic: false) != kind.dotAssetName)
        }
    }
}
