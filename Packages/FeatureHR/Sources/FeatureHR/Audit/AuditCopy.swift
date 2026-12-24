import CoreNetwork
import DesignSystem
import Foundation

struct AuditCopy {
    let language: FiveAppLanguage

    /// Records that can be asked for by name.
    static let entities = [
        "application", "asset", "candidate", "employee", "employee_document", "interview", "leave_request",
        "leave_type", "org", "payroll_employee", "payroll_item", "payroll_run", "payroll_settings", "profile",
        "project", "request", "role", "task",
    ]

    static let verbs = [
        "add", "approve", "archive", "assign", "cancel", "connect", "create", "delete", "disconnect", "generate",
        "import", "invite", "reject", "remove", "reopen", "resend", "restore", "review", "unassign", "update",
    ]

    func text(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: language, table: "Audit")
    }

    func entity(_ code: String?) -> String {
        guard let code, Self.entities.contains(code) else { return text("entity.other") }
        return text("entity.\(code)")
    }

    /// What kind of record changed and how, never the server's code.
    func title(_ entry: AuditEntry) -> String {
        let subject = entity(entry.entity)
        guard let verb = entry.action.split(separator: ".").last.map(String.init), Self.verbs.contains(verb) else {
            return subject
        }
        return "\(subject) · \(text("verb.\(verb)"))"
    }

    func actor(_ entry: AuditEntry) -> String {
        text(entry.hasActor ? "actor.person" : "actor.system")
    }

    func time(_ date: Date) -> String {
        ApprovalsCopy(language: language).received(date)
    }
}
