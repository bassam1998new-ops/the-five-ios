import CoreNetwork
import DesignSystem
import Foundation

struct CheckinCopy {
    let language: FiveAppLanguage

    func callAsFunction(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: language, table: "Checkin")
    }

    /// Keys that differ between checking in and out end in `.in` or `.out`.
    func callAsFunction(_ key: String, _ kind: PunchKind) -> String {
        self("\(key).\(kind.rawValue)")
    }

    func message(_ notice: CheckinNotice) -> String {
        notice.serverText ?? self(notice.key)
    }

    func meters(_ value: Double) -> String {
        self("place.meters").replacingOccurrences(of: "%@", with: "\(Int(value.rounded()))")
    }
}
