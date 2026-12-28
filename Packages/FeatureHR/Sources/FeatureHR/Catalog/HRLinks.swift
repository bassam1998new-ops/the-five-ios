import CoreContracts

/// Where a website link leads in the app.
enum HRLinkTarget: Equatable {
    case page(HRSpaceDestination)
    /// The app has the page, but this person may not see it.
    case refused
    /// The app has no page for this link, so the row is only marked read.
    case nothing
}

/// Website paths the app has a page for. Notifications and push messages both open through this list.
enum HRLinks {
    private struct Route {
        let path: String
        let destinations: [HRSpaceDestination]
        /// A server feature the page needs beyond the destination itself.
        var feature: HRServerFeature?

        init(_ path: String, _ destinations: [HRSpaceDestination], feature: HRServerFeature? = nil) {
            self.path = path
            self.destinations = destinations
            self.feature = feature
        }
    }

    /// The first match wins, so a longer path comes before its parent.
    private static let routes: [Route] = [
        Route("/leave-mine", [.employee(.leave)]),
        Route("/leaves", [.management(.leaves)]),
        // A payslip question has no page for the person answering it yet.
        Route("/requests/payroll", []),
        // A decision on your own transport or accommodation request links here too.
        Route("/requests", [.management(.requests), .employee(.requests)]),
        // A request to change someone's details links to the website's people page.
        Route("/people?tab=requests", [.management(.requests), .management(.people)]),
        Route("/payslips-mine", [.employee(.payslips)]),
        Route("/payroll/run", [.management(.payrollRuns), .management(.payrollOverview)]),
        Route("/payroll", [.management(.payrollOverview)]),
        Route("/pipeline", [.management(.hiringPipeline)]),
        Route("/candidates", [.management(.candidates)]),
        Route("/roles", [.management(.roles)]),
        Route("/hiring-links", [.management(.hiringLinks)]),
        Route("/calendar", [.management(.calendar)]),
        Route("/tasks", [.management(.tasks)]),
        // Without a management space, help lives on the account page.
        Route("/support", [.management(.support), .employee(.me)], feature: .support),
        Route("/people", [.management(.people)]),
        Route("/attendance-mine", [.employee(.attendance)]),
        Route("/home/check-in", [.employee(.checkIn), .employee(.attendance)]),
        // A decision on an attendance correction links here.
        Route("/home", [.employee(.attendance), .employee(.home), .management(.home)]),
        Route("/documents-mine", [.employee(.documents)]),
        Route("/documents", [.management(.documents), .employee(.documents)]),
        Route("/me", [.employee(.me), .management(.profile)]),
    ]

    static func target(
        for section: String?, features: Set<HRServerFeature>, allowed: (HRSpaceDestination) -> Bool
    ) -> HRLinkTarget {
        guard let section,
              let path = section.split(whereSeparator: { $0 == "?" || $0 == "#" }).first.map(String.init),
              let route = routes.first(where: { route in
                  path == route.path || path.hasPrefix(route.path + "/")
                      || route.path.contains("?") && section.hasPrefix(route.path)
              }),
              !route.destinations.isEmpty
        else { return .nothing }
        let isOn = route.feature.map(features.contains) ?? true
        guard isOn, let destination = route.destinations.first(where: allowed) else { return .refused }
        return .page(destination)
    }
}
