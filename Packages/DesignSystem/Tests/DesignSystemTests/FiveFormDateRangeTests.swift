@testable import DesignSystem
import Foundation
import Testing

struct FiveFormDateRangeTests {
    @Test func rangeKeepsCivilDateAcrossMonthBoundary() throws {
        let calendar = FiveFormDateRange.calendar
        let start = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 31, hour: 23)))
        let end = try #require(calendar.date(from: DateComponents(year: 2027, month: 2, day: 2, hour: 17)))
        var range = FiveFormDateRange(start: start, end: end)
        #expect(range.isChronological)
        #expect(calendar.component(.day, from: range.start) == 31)
        #expect(calendar.component(.month, from: range.end) == 2)
        #expect(calendar.component(.hour, from: range.start) == 0)
        #expect(calendar.component(.hour, from: range.end) == 0)

        range.changeEnd(start)
        #expect(range.start == range.end)
        #expect(range.isChronological)
        range.changeStart(end)
        #expect(!range.isChronological)
    }

    @Test func dateDisplayUsesWesternDigitsWithoutMutatingTheRange() throws {
        let calendar = FiveFormDateRange.calendar
        let date = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 31)))
        let range = FiveFormDateRange(start: date, end: date)
        let english = FiveFormDateRange.display(range.start, locale: Locale(identifier: "en_US"))
        let arabic = FiveFormDateRange.display(range.start, locale: Locale(identifier: "ar_EG"))
        let eastern = CharacterSet(charactersIn: "٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹")

        #expect(english.contains("31"))
        #expect(english.contains("2027"))
        #expect(arabic.contains("31"))
        #expect(arabic.contains("2027"))
        #expect(arabic.rangeOfCharacter(from: eastern) == nil)
        #expect(range.start == date)
        #expect(range.end == date)
    }

    @Test func onlyMeaningfulDateCommitsProduceFeedback() {
        let first = Date(timeIntervalSince1970: 1_801_353_600)
        let second = Date(timeIntervalSince1970: 1_801_440_000)
        let third = Date(timeIntervalSince1970: 1_801_526_400)
        let original = FiveFormDateRange(start: first, end: second)
        let edited = FiveFormDateRange(start: first, end: third)
        let invalid = FiveFormDateRange(start: third, end: first)
        let stillInvalid = FiveFormDateRange(start: third, end: second)

        #expect(FiveFormDateRange.feedback(from: original, to: original) == .none)
        #expect(FiveFormDateRange.feedback(from: original, to: edited) == .selection)
        #expect(FiveFormDateRange.feedback(from: edited, to: invalid) == .warning)
        #expect(FiveFormDateRange.feedback(from: invalid, to: stillInvalid) == .none)
        #expect(FiveFormDateRange.feedback(from: stillInvalid, to: original) == .selection)
    }
}
