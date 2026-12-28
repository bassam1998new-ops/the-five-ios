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
    private var original: PersonDetails
    @ObservationIgnored private let stillCurrent: @MainActor () -> Bool
    @ObservationIgnored private let onSaved: @MainActor () async -> Void

    public init(
        context: HRFeatureContext, person: PersonRecord? = nil,
        stillCurrent: @escaping @MainActor () -> Bool = { true },
        onSaved: @escaping @MainActor () async -> Void = {}
    ) {
        self.context = context
        id = person?.id
        let initialDetails = person.map(PersonDetails.init) ?? PersonDetails()
        original = initialDetails
        draft = initialDetails
        self.onSaved = onSaved
        self.stillCurrent = stillCurrent
        let id = person?.id
        write = SafeWrite { details, key in
            guard context.isCurrent(), stillCurrent() else { return .failure(APIProblem(.denied)) }
            let api = context.managementAPI
            if let id {
                return await api.updatePersonDetails(context.scope, key: key, id: id, details)
            }
            return await api.addPerson(context.scope, key: key, details)
        }
        context.onRetirement { [weak self] in self?.retire() }
    }

    private func retire() {
        write.retire()
        draft = PersonDetails()
        original = PersonDetails()
        managers = [:]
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
        context.isCurrent() && stillCurrent() && isDirty && !prepared.name.isEmpty && !write.isSending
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
        guard context.isCurrent(), stillCurrent(), context.can(.management(.people)), !isAdding else { return }
        let names = await context.managementAPI.documentOwnerNames(context.scope)
        guard context.isCurrent(), stillCurrent() else { return }
        if case let .success(people) = names {
            managers = people.filter { $0.key != id }
        }
    }

    public func edited() {
        write.clear()
    }

    public func save() async {
        guard context.isCurrent(), stillCurrent(),
              let details = write.unconfirmedDraft ?? (canSave ? prepared : nil) else { return }
        await write.send(details)
        if write.isSaved {
            await confirmed()
        } else if case let .refused(problem) = write.phase {
            context.reportManagementProblem(problem)
        }
    }

    /// After the server's receipt, including one reached by checking again.
    public func confirmed() async {
        guard context.isCurrent() else { return }
        await onSaved()
    }
}
