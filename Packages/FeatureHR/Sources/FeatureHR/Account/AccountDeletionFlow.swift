import CoreNetwork
import DesignSystem
import SwiftUI

/// Account deletion for a person who has no workspace to open. The app keeps one for each account, so
/// closing the sheet does not forget a deletion that is still unconfirmed.
@MainActor
public final class AccountDeletionFlow {
    let model: DeletionModel

    public init(access: AccountDeletionAccess, report: @escaping @MainActor (APIProblem) -> Void) {
        model = DeletionModel(access: access, report: report)
    }

    /// True once something was sent whose outcome the person must still see.
    public var holdsOutcome: Bool {
        model.isLocked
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
