import CoreNetwork
import Foundation

/// Whether a record read after a lost answer already shows a change.
extension HiringRoleFields {
    func isApplied(to role: HiringRole) -> Bool {
        func same<Value: Equatable>(_ sent: Value?, _ saved: Value) -> Bool {
            sent.map { $0 == saved } ?? true
        }
        let gone = removed.allSatisfy { field in
            switch field {
            case .salaryMin: role.salaryMin == nil
            case .salaryMax: role.salaryMax == nil
            case .deadline: role.deadline == nil
            }
        }
        return gone && same(title, role.title) && same(department, role.department ?? "")
            && same(city, role.city ?? "") && same(seniority, role.seniority ?? "")
            && same(experience, role.experience ?? "") && same(priority, role.priority)
            && same(vacancies, role.vacancies) && same(salaryMin, role.salaryMin ?? -1)
            && same(salaryMax, role.salaryMax ?? -1) && same(skills, role.skills)
            && same(deadline, role.deadline ?? "")
    }
}

extension HiringInterviewChange {
    func isApplied(to interview: HiringInterview) -> Bool {
        switch self {
        case let .reschedule(start, end, place):
            // The server may drop fractions of a second.
            func same(_ sent: Date, _ saved: Date?) -> Bool {
                saved.map { abs($0.timeIntervalSince(sent)) < 1 } ?? false
            }
            return same(start, interview.startsAt) && same(end, interview.endsAt)
                && place == (interview.locationOrLink ?? "")
        case .cancel:
            return interview.status == .cancelled
        case .completed:
            return interview.status == .completed
        case .noShow:
            return interview.status == .noShow
        }
    }
}
