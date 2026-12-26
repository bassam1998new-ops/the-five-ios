import CoreContracts

/// The tabs at the bottom of the app. A tab shows only while it holds a page the person may open.
public enum HRSpaceTab: Hashable, Sendable {
    case home
    case attendance
    case payslips
    case leave
    case me
    case people
    case hiring
    case payroll
    case more

    public static func ordered(for space: HRSpace) -> [Self] {
        switch space {
        case .employee: [.home, .attendance, .payslips, .leave, .me]
        case .management: [.home, .people, .hiring, .payroll, .more]
        }
    }

    public var titleKey: String {
        switch self {
        case .home: "shell.home"
        case .attendance: "space.route.attendance"
        case .payslips: "space.route.payslips"
        case .leave: "shell.leave"
        case .me: "space.me"
        case .people: "space.route.people"
        case .hiring: "space.route.hiring"
        case .payroll: "space.route.payroll"
        case .more: "space.route.more"
        }
    }

    public var symbol: String {
        switch self {
        case .home: "house"
        case .attendance: "clock"
        case .payslips: "doc.text"
        case .leave: "calendar"
        case .me: "person.crop.circle"
        case .people: "person.2"
        case .hiring: "person.badge.plus"
        case .payroll: "creditcard"
        case .more: "ellipsis.circle"
        }
    }
}

/// The headings of the management home page's list of pages.
enum HRHomeGroup: String, CaseIterable {
    case work
    case hiring
    case payroll
    case company
    case you

    var titleKey: String {
        "home.group.\(rawValue)"
    }
}
