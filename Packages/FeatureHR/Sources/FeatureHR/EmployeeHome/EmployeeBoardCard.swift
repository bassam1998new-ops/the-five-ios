import CoreNetwork
import DesignSystem
import SwiftUI

/// A personal-space section: shared V85 surface, with an optional semantic edge
/// for the one record that needs attention. Its title is never a link or grant.
struct EmployeeBoardCard<Content: View>: View {
    var title: String?
    var symbol: String?
    var accent: Color?
    @ViewBuilder var content: Content

    var body: some View {
        FiveSurface {
            VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                if let title {
                    HStack(alignment: .firstTextBaseline, spacing: CGFloat.five.space8) {
                        if let symbol {
                            Image(systemName: symbol)
                                .font(Font.five.headline)
                                .foregroundStyle(Color.five.primaryAction)
                                .accessibilityHidden(true)
                        }
                        FiveSectionHeading(title)
                    }
                }
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .overlay(alignment: .leading) {
            if let accent {
                Capsule()
                    .fill(accent)
                    .frame(width: CGFloat.five.space4)
                    .padding(.vertical, CGFloat.five.space12)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
        }
    }
}

/// The badge's words always describe the returned record. Colour does not
/// imply a punch exists, a payment is complete or an unknown day is absent.
enum EmployeeRecordTone {
    static func attendance(_ state: AttendanceState) -> FiveStatusKind {
        switch state {
        case .present: .approved
        case .late: .pending
        case .absent: .rejected
        case .leave, .notStarted, .weekend, .holiday, .other: .draft
        }
    }

    static func document(_ expiry: DocumentExpiry) -> FiveStatusKind {
        switch expiry {
        case .none: .draft
        case .valid: .approved
        case .expiring: .pending
        case .expired: .rejected
        }
    }
}
