import Foundation

/// Never substitute a payroll line ID for the employee ID on this route.
public struct PayItemSubject: Sendable, Hashable {
    public let run: UUID
    public let employee: UUID

    public init(run: UUID, employee: UUID) {
        self.run = run
        self.employee = employee
    }
}

public enum PayItemKind: String, Sendable, CaseIterable {
    case bonus, deduction, reimbursement, advance, loan

    public static let creatable: [Self] = [.bonus, .deduction, .advance, .loan]
}

public struct PayrollPayItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let kind: PayItemKind
    public let label: String
    public let minor: Int
    public let total: Int?
    public let remaining: Int?
    public let canChange: Bool
    public let canRemove: Bool
}

public struct PayrollPayItems: Equatable, Sendable {
    public enum Block: String, Sendable { case notDraft = "not_draft", correction, readOnly = "read_only", locked }
    public let subject: PayItemSubject
    public let currency: String
    public let period: String
    public let version: Int
    public let needsCalculation: Bool
    /// Nil *on a successful authorized read* permits additions. Per-line grants still govern edits and removal.
    public let blocked: Block?
    public let items: [PayrollPayItem]

    public func allows(_ change: PayItemChange) -> Bool {
        guard blocked == nil else { return false }
        switch change {
        case let .add(kind, label, minor, installments):
            guard PayItemKind.creatable.contains(kind), (1 ... 1_000_000_000).contains(minor),
                  Self.validLabel(label, required: kind == .bonus || kind == .deduction) else { return false }
            return kind == .loan ? installments.map { (1 ... 120).contains($0) } == true : installments == nil
        case let .edit(id, label, minor):
            guard let item = items.first(where: { $0.id == id }), item.canChange,
                  (0 ... 1_000_000_000).contains(minor) else { return false }
            if item.kind == .loan {
                return label == nil && minor != item.minor && item.remaining.map { minor <= $0 } == true
            }
            return minor > 0 && (minor != item.minor || label != item.label) && Self.validLabel(
                label ?? "",
                required: true
            )
        case let .remove(id):
            return items.first { $0.id == id }?.canRemove == true
        }
    }

    private static func validLabel(_ text: String, required: Bool) -> Bool {
        text.utf16.count <= 160 && (!required || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
}

public enum PayItemChange: Equatable, Sendable {
    case add(kind: PayItemKind, label: String, minor: Int, installments: Int?)
    case edit(id: UUID, label: String?, minor: Int)
    case remove(id: UUID)
}

public struct PayItemIntent: Equatable, Sendable {
    public let subject: PayItemSubject
    public let version: Int
    public let change: PayItemChange

    public init?(snapshot: PayrollPayItems, change: PayItemChange) {
        guard snapshot.allows(change) else { return nil }
        subject = snapshot.subject
        version = snapshot.version
        self.change = change
    }
}
