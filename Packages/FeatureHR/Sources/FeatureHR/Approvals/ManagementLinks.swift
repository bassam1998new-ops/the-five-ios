import CoreContracts

/// The other management pages, grouped for the home page.
enum ManagementLinks {
    struct Group: Equatable {
        let titleKey: String
        let pages: [HRSpaceDestination]
    }

    /// Only pages this person may open.
    static func groups(_ permitted: Set<HRSpaceDestination>) -> [Group] {
        let ordered = HRSpaceDestination.ordered(for: .management).filter(permitted.contains)
        return HRHomeGroup.allCases.compactMap { group in
            let pages = ordered.filter { $0.entry.group == group }
            return pages.isEmpty ? nil : Group(titleKey: group.titleKey, pages: pages)
        }
    }
}
