// The system looks a `loc-key` up in the app's own bundle, which only a built app has.
#if os(iOS)
import Foundation
import Testing

@Suite("Push sentences")
struct PushTextTests {
    @Test(arguments: ["en", "ar"])
    func everyVisiblePushTypeHasASentence(language: String) throws {
        let path = try #require(Bundle.main.path(
            forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: language
        ))
        let texts = try #require(NSDictionary(contentsOfFile: path) as? [String: String])
        let types = [
            "leave_requested", "leave_withdrawn", "leave_approved", "leave_rejected",
            "attendance_approved", "attendance_rejected", "leave_question", "leave_replied", "attendance_question",
            "hiring", "payroll", "leave", "attendance", "approval",
        ]
        for type in types {
            #expect(texts["push_" + type]?.isEmpty == false, "\(language) push_\(type)")
        }
    }
}
#endif
