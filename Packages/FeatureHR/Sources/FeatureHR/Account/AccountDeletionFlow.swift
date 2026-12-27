import CoreNetwork
import DesignSystem
import SwiftUI

/// Root-owned account deletion for an active or suspended account. The app keeps one for each account, so
/// closing the sheet does not forget a deletion that is still unconfirmed.
@MainActor
public final class AccountDeletionFlow {
    let model: DeletionModel

    public init(
        access: AccountDeletionAccess, permits: @escaping @MainActor @Sendable () -> Bool = { true },
        report: @escaping @MainActor (APIProblem) -> Void
    ) {
        model = DeletionModel(access: access, permits: permits, report: report)
    }

    /// True once something was sent whose outcome the person must still see.
    public var holdsOutcome: Bool {
        model.isLocked
    }

    public var needsCheck: Bool {
        model.isUnconfirmed && !model.authorityRetired
    }

    public func retireAuthority() {
        model.retireAuthority()
    }

    public func discard() {
        model.discard()
    }
}

/// The same screen the account page opens.
public struct AccountDeletionView: View {
    private let flow: AccountDeletionFlow
    private let language: FiveAppLanguage
    private let signOut: @MainActor () -> Void

    public init(flow: AccountDeletionFlow, language: FiveAppLanguage, signOut: @escaping @MainActor () -> Void) {
        self.flow = flow
        self.language = language
        self.signOut = signOut
    }

    public var body: some View {
        DeletionSheet(model: flow.model, language: language, signOut: signOut)
    }
}
