import Foundation

/// Feature-local explicit copy until the shared named localization helper is integrated.
enum HiringWorkToolsCopy {
    private struct Pair: Sendable {
        let english: String
        let arabic: String

        init(_ english: String, _ arabic: String) {
            self.english = english
            self.arabic = arabic
        }

        func text(arabic: Bool) -> String {
            arabic ? self.arabic : english
        }
    }

    private static let statusLabels: [HiringWorkToolsStatus: Pair] = [
        .all: Pair("All statuses", "جميع الحالات"),
        .open: Pair("Open", "مفتوح"),
        .done: Pair("Completed", "مكتمل"),
        .active: Pair("Active", "نشط"),
        .onHold: Pair("On hold", "معلّق"),
        .placed: Pair("Placed", "تم التعيين"),
        .archived: Pair("Archived", "مؤرشف"),
        .scheduled: Pair("Scheduled", "مجدول"),
        .cancelled: Pair("Cancelled", "ملغى"),
        .available: Pair("Available", "متاح"),
        .assigned: Pair("Assigned", "مخصص"),
        .warm: Pair("Warm", "مرشح واعد"),
        .talentPool: Pair("Talent pool", "مجموعة المرشحين"),
        .unknown: Pair("Status unavailable", "الحالة غير متاحة"),
    ]

    static func status(_ value: HiringWorkToolsStatus, arabic: Bool) -> String {
        statusLabels[value]?.text(arabic: arabic) ?? (arabic ? "غير متاح" : "Unavailable")
    }

    private static let fieldLabels: [HiringWorkToolsField: Pair] = [
        .starts: Pair("Starts", "البدء"),
        .due: Pair("Due", "الموعد النهائي"),
        .localTime: Pair("Local time", "الوقت المحلي"),
        .ends: Pair("Ends", "الانتهاء"),
        .priority: Pair("Priority", "الأولوية"),
        .notes: Pair("Notes", "ملاحظات"),
        .kind: Pair("Type", "النوع"),
        .code: Pair("Asset code", "رمز الأصل"),
        .category: Pair("Category", "التصنيف"),
        .location: Pair("Location", "الموقع"),
        .department: Pair("Department", "القسم"),
        .city: Pair("City", "المدينة"),
        .seniority: Pair("Level", "المستوى"),
        .experience: Pair("Experience", "الخبرة"),
        .vacancies: Pair("Vacancies", "الشواغر"),
        .skills: Pair("Skills", "المهارات"),
        .deadline: Pair("Deadline", "الموعد النهائي"),
        .company: Pair("Company", "الشركة"),
        .source: Pair("Source", "المصدر"),
        .noticePeriod: Pair("Notice period", "فترة الإشعار"),
        .applications: Pair("Applications", "الطلبات"),
        .memberRole: Pair("Project role", "الدور في المشروع"),
        .stage: Pair("Stage", "المرحلة"),
        .enteredStage: Pair("Entered stage", "تاريخ دخول المرحلة"),
    ]

    static func field(_ value: HiringWorkToolsField, arabic: Bool) -> String {
        fieldLabels[value]?.text(arabic: arabic) ?? (arabic ? "غير متاح" : "Unavailable")
    }
}
