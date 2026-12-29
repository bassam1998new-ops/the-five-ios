import CoreNetwork
import DesignSystem
@testable import FeatureHR
import Testing

@Suite("Employee record presentation")
struct EmployeePresentationTests {
    @Test func recordedAttendanceUsesOnlyItsReturnedState() {
        #expect(EmployeeRecordTone.attendance(.present) == .approved)
        #expect(EmployeeRecordTone.attendance(.late) == .pending)
        #expect(EmployeeRecordTone.attendance(.absent) == .rejected)
        #expect(EmployeeRecordTone.attendance(.notStarted) == .draft)
        #expect(EmployeeRecordTone.attendance(.leave) == .draft)
        #expect(EmployeeRecordTone.attendance(.weekend) == .draft)
        #expect(EmployeeRecordTone.attendance(.holiday) == .draft)
        #expect(EmployeeRecordTone.attendance(.other("unrecognized")) == .draft)
    }

    @Test func documentToneDoesNotInventAnExpiryOrAnApproval() {
        #expect(EmployeeRecordTone.document(.none) == .draft)
        #expect(EmployeeRecordTone.document(.valid) == .approved)
        #expect(EmployeeRecordTone.document(.expiring(days: 0)) == .pending)
        #expect(EmployeeRecordTone.document(.expiring(days: 30)) == .pending)
        #expect(EmployeeRecordTone.document(.expired) == .rejected)
    }

    @Test func newPersonalHeadingsAreLocalizedWithoutChangingStoredNames() {
        #expect(FiveFeatureLocalization.text("home.welcome", language: .english, table: "EmployeeHome") == "Welcome")
        #expect(FiveFeatureLocalization.text("home.welcome", language: .arabic, table: "EmployeeHome") == "أهلًا بك")
        let expected = ["list.latest", "list.previous", "list.view"]
        for key in expected {
            let en = FiveFeatureLocalization.text(key, language: .english, table: "Payslips")
            let ar = FiveFeatureLocalization.text(key, language: .arabic, table: "Payslips")
            #expect(en != key && ar != key && en != ar)
        }
    }
}
