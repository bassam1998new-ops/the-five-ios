import CoreAuth

/// A section of the server's permission record, by its name there.
enum HRSection: String {
    case archive
    case assets
    case audit
    case calendar
    case candidates
    case dina = "ai"
    case documents
    case finance
    case attendance = "fingerprint"
    case home
    case imports = "import"
    case leaves
    case overview
    case payroll
    case people
    case pipeline
    case profile
    case projects
    case reports
    case roles
    case settings
    case tasks
}

/// What the permission record must say before a page opens.
enum HRPageNeed: Equatable {
    /// Everyone who has the space.
    case nothing
    /// A linked employee record: the page is about the person themselves.
    case employeeRecord
    /// Any reach into the section.
    case any(HRSection)
    /// A reach past themselves, to a team or everyone, into one of the sections.
    case beyondSelf([HRSection])
    /// Everyone's records. The server refuses a team reach.
    case everyone(HRSection)
    /// Company-wide reach in every listed section, not one or a team reach.
    case everyoneIn([HRSection])

    func isMet(by authority: SessionAuthority) -> Bool {
        switch self {
        case .nothing: true
        case .employeeRecord: authority.employeeID != nil
        case let .any(section): authority.reach(section) != .none
        case let .beyondSelf(sections): sections.contains { [.all, .team].contains(authority.reach($0)) }
        case let .everyone(section): authority.reach(section) == .all
        case let .everyoneIn(sections): !sections.isEmpty && sections.allSatisfy { authority.reach($0) == .all }
        }
    }
}

extension SessionAuthority {
    /// None when the record does not list the section, whatever reach it also carries.
    func reach(_ section: HRSection) -> SectionReach {
        sections.contains(section.rawValue) ? reaches[section.rawValue] ?? .none : .none
    }
}
