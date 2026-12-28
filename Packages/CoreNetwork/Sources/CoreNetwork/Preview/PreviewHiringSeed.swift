#if DEBUG
import Foundation

/// Invented hiring rows. Numbers: roles 70xx, candidates 71xx, applications 72xx, interviews 73xx, links 74xx.
enum PreviewHiringSeed {
    static func roles() -> [PreviewJSON] {
        [
            role(7001, "Sample Accountant", "Finance", status: "open", salary: (18000, 24000)),
            role(7002, "Sample Designer", "Design", status: "open", salary: nil),
            role(7003, "Sample Driver", "Operations", status: "placed", salary: (8000, 9000)),
        ]
    }

    static func candidates() -> [PreviewJSON] {
        [
            candidate(7101, "Nour Example", "Accountant", salary: (15000, 20000)),
            candidate(7102, "Karim Example", "Designer", salary: nil),
            candidate(7103, "Salma Example", "Driver", salary: nil),
            candidate(7104, "Hady Example", "Analyst", salary: nil, archived: true),
        ]
    }

    static func applications() -> [PreviewJSON] {
        [
            application(7201, candidate: 7101, role: 7001, stage: "screen"),
            application(7202, candidate: 7102, role: 7002, stage: "applied"),
            application(7203, candidate: 7103, role: 7003, stage: "placed"),
            application(7204, candidate: 7104, role: 7001, stage: "lost"),
        ]
    }

    static func interviews() -> [PreviewJSON] {
        [
            interview(7301, "Nour Example", kind: "video", days: 2,
                      place: "https://meet.example.invalid/sample-room"),
            interview(7302, "Karim Example", kind: "onsite", days: -3, place: "Sample office"),
        ]
    }

    static func links() -> [PreviewJSON] {
        [
            [
                "id": .string(PreviewClock.id(7401)), "roleId": .string(PreviewClock.id(7001)),
                "label": "Careers page", "labelAr": "صفحة الوظائف", "channel": "Careers page",
                "status": "active", "isDefault": true, "archivedAt": nil,
                "createdAt": .string(PreviewClock.instant(-10)), "updatedAt": .string(PreviewClock.instant(-10)),
            ],
        ]
    }

    static func role(
        _ number: Int, _ title: String, _ department: String, status: String, salary: (Int, Int)?
    ) -> PreviewJSON {
        [
            "id": .string(PreviewClock.id(number)), "title": .string(title), "dept": .string(department),
            "city": "Sample City", "seniority": "Mid", "experience": "3 yrs", "priority": "medium",
            "status": .string(status), "vacancies": 2,
            "salaryMin": salary.map { .number(Double($0.0)) } ?? .null,
            "salaryMax": salary.map { .number(Double($0.1)) } ?? .null,
            "skills": ["Sample skill"], "deadline": .string(PreviewClock.day(30)),
            "openedAt": .string(PreviewClock.instant(-20)), "archivedAt": nil,
            "createdAt": .string(PreviewClock.instant(-20)), "updatedAt": .string(PreviewClock.instant(-2)),
        ]
    }

    private static func candidate(
        _ number: Int, _ name: String, _ title: String, salary: (Int, Int)?, archived: Bool = false
    ) -> PreviewJSON {
        let mail = name.lowercased().replacingOccurrences(of: " ", with: ".") + "@example.invalid"
        return [
            "id": .string(PreviewClock.id(number)), "name": .string(name), "title": .string(title),
            "company": "Sample Works", "city": "Sample City", "exp": "4 yrs", "skills": ["Sample skill"],
            "source": "Referral", "email": .string(mail), "phone": "+20 100 000 0000",
            "currentSalary": salary.map { .number(Double($0.0)) } ?? .null,
            "expectedSalary": salary.map { .number(Double($0.1)) } ?? .null,
            "noticePeriod": "1 month", "talentPool": false, "warm": .bool(number == 7101),
            "archivedAt": archived ? .string(PreviewClock.instant(-1)) : .null,
            "createdAt": .string(PreviewClock.instant(-30)),
            "updatedAt": .string(PreviewClock.instant(-(number - 7100))),
        ]
    }

    private static func application(_ number: Int, candidate: Int, role: Int, stage: String) -> PreviewJSON {
        [
            "id": .string(PreviewClock.id(number)), "candidateId": .string(PreviewClock.id(candidate)),
            "roleId": .string(PreviewClock.id(role)), "stageKey": .string(stage), "matchScore": 80,
            "sourceChannel": "LinkedIn", "via": nil, "hiringLinkId": nil,
            "enteredStageAt": .string(PreviewClock.instant(-4)), "archivedAt": nil,
            "createdAt": .string(PreviewClock.instant(-12)), "updatedAt": .string(PreviewClock.instant(-4)),
        ]
    }

    /// Isolated fixture for candidate-specific history: never changes the default screenshots.
    static func applicationInterviews() -> [PreviewJSON] {
        var scheduledPast = interview(7303, "Nour Example", kind: "video", days: -1, place: "Sample office")
        scheduledPast["applicationId"] = .string(PreviewClock.id(7201))
        scheduledPast["status"] = "scheduled"
        var future = interview(7304, "Nour Example", kind: "onsite", days: 3, place: "Sample office")
        future["applicationId"] = .string(PreviewClock.id(7201))
        var completed = interview(7305, "Nour Example", kind: "phone", days: -4, place: "")
        completed["applicationId"] = .string(PreviewClock.id(7201))
        var other = interview(7306, "Karim Example", kind: "video", days: 5, place: "")
        other["applicationId"] = .string(PreviewClock.id(7202))
        return [completed, scheduledPast, future, other] + interviews()
    }

    private static func interview(
        _ number: Int, _ name: String, kind: String, days: Int, place: String
    ) -> PreviewJSON {
        let status = days > 0 ? "scheduled" : "completed"
        return [
            "id": .string(PreviewClock.id(number)), "applicationId": nil, "kind": .string(kind),
            "status": .string(status), "title": nil, "roleTitle": "Sample Accountant",
            "candidateName": .string(name), "candidateEmail": nil, "locationOrLink": .string(place),
            "startsAt": .string(PreviewClock.instant(days)), "endsAt": .string(PreviewClock.instant(days)),
            "bookedAt": nil, "bookedSlot": nil, "archivedAt": nil,
            "createdAt": .string(PreviewClock.instant(-5)), "updatedAt": .string(PreviewClock.instant(-5)),
        ]
    }
}
#endif
