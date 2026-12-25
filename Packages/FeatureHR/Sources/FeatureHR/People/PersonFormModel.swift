import CoreNetwork
import Foundation
import Observation

/// Adding a person, or changing the whole record of one. The server checks every field.
@MainActor
@Observable
public final class PersonFormModel {
    public let context: HRFeatureContext
    /// Nil adds a new person.
    public let id: UUID?
    public var draft: PersonDetails
    public let write: SafeWrite<PersonDetails, UUID>
    /// Who the person may report to. Empty until read.
    private(set) var managers: [UUID: String] = [:]
    private let original: PersonDetails
    @ObservationIgnored private let onSaved: @MainActor () async -> Void

    public init(
        context: HRFeatureContext, person: PersonRecord? = nil,
        onSaved: @escaping @MainActor () async -> Void = {}
    ) {
        self.context = context
        id = person?.id
        original = person.map(PersonDetails.init) ?? PersonDetails()
        draft = original
        self.onSaved = onSaved
        let id = person?.id
        write = SafeWrite { details, key in
            if let id {
                await context.api.updatePersonDetails(context.scope, key: key, id: id, details)
            } else {
                await context.api.addPerson(context.scope, key: key, details)
            }
        }
    }

    public var isAdding: Bool {
        id == nil
    }

    public var isLocked: Bool {
        write.isSending || write.unconfirmedDraft != nil
    }

    public var isDirty: Bool {
        draft != original
    }

    public var canSave: Bool {
        isDirty && !prepared.name.isEmpty && !write.isSending
    }

    /// Numbers typed on an Arabic keyboard become `0-9`.
    private var prepared: PersonDetails {
        var details = draft
        details.name = details.name.trimmingCharacters(in: .whitespacesAndNewlines)
        details.email = AccountInput.normalized(details.email)
        details.phone = AccountInput.normalized(details.phone)
        details.nationalID = AccountInput.normalized(details.nationalID)
        details.code = AccountInput.normalized(details.code)
        return details
    }

    func loadManagers() async {
        guard !isAdding else { return }
        managers = await context.peopleNames().filter { $0.key != id }
    }

    public func edited() {
        write.clear()
    }

    public func save() async {
        guard let details = write.unconfirmedDraft ?? (canSave ? prepared : nil) else { return }
        await write.send(details)
        if write.isSaved {
            await confirmed()
        } else if case let .refused(problem) = write.phase {
            context.noteEmployeeProblem(problem)
        }
    }

    /// After the server's receipt, including one reached by checking again.
    public func confirmed() async {
        await onSaved()
    }
}
