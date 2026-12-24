@testable import DesignSystem
import SwiftUI
import Testing

@MainActor
struct TakeoverRichRowLayoutTests {
    @Test func compactLeaveRowsKeepValuesAndStatusesTogether() throws {
        let english = try height(of: sampleRow(arabic: false), width: 280)
        let arabic = try height(of: sampleRow(arabic: true), width: 280, direction: .rightToLeft)

        // The captured regression measured more than 200pt because the metadata was squeezed to letters.
        #expect((44 ... 112).contains(english))
        #expect((44 ... 112).contains(arabic))
    }

    @Test func detailDatesDoNotInflateNativeRows() throws {
        let english = try height(
            of: TakeoverRichRow(title: "From", value: "Dec 27, 2026"),
            width: 300
        )
        let arabic = try height(
            of: TakeoverRichRow(title: "من", value: "27 ديسمبر 2026"),
            width: 300,
            direction: .rightToLeft
        )

        #expect((44 ... 80).contains(english))
        #expect((44 ... 80).contains(arabic))
    }

    @Test func narrowAndAccessibilityWidthsStackWholeGroups() throws {
        let row = sampleRow(arabic: false)
        let standard = try height(of: row, width: 280)
        let narrow = try height(of: row, width: 210)
        let accessibility = try height(
            of: row,
            width: 280,
            dynamicType: .accessibility3
        )
        #expect(narrow > standard)
        #expect(narrow < 160)
        #expect(accessibility > standard)
    }

    private func sampleRow(arabic: Bool) -> TakeoverRichRow {
        TakeoverRichRow(
            title: arabic ? "إجازة سنوية" : "Annual leave",
            subtitle: arabic ? "27 ديسمبر – 29 ديسمبر" : "Dec 27 – Dec 29",
            leading: .symbol(name: "calendar", tint: Color.five.moduleAccentLeave),
            value: arabic ? "3 أيام" : "3 days",
            status: .init(kind: .pending, label: arabic ? "قيد الانتظار" : "Pending")
        )
    }

    private func height(
        of row: TakeoverRichRow,
        width: CGFloat,
        direction: LayoutDirection = .leftToRight,
        dynamicType: DynamicTypeSize = .large
    ) throws -> Int {
        let content = row
            .environment(\.layoutDirection, direction)
            .dynamicTypeSize(dynamicType)
            .frame(width: width)
        let renderer = ImageRenderer(content: content)
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        #expect(image.width == Int(width))
        return image.height
    }
}
