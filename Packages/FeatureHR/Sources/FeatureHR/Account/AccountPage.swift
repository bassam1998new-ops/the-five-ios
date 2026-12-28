import CoreNetwork
import DesignSystem
import Foundation
import SwiftUI

/// The person's own details and account, the same page in both spaces.
struct AccountPage: View {
    let context: HRFeatureContext

    @State private var account: AccountModel
    @State private var sessions: SessionsModel
    @State private var deletion: DeletionModel
    @State private var password: PasswordLinkModel
    @State private var showsSessions = false
    @State private var showsDeletion = false

    init(context: HRFeatureContext) {
        self.context = context
        _account = State(initialValue: AccountModel(context: context))
        _sessions = State(initialValue: SessionsModel(api: context.api, scope: context.scope, report: context.report))
        _deletion = State(initialValue: DeletionModel(api: context.api, scope: context.scope, report: context.report))
        _password = State(initialValue: PasswordLinkModel(
            api: context.api, scope: context.scope, report: context.report,
            request: context.account.sendPasswordLink
        ))
    }

    var body: some View {
        styledList
            .task(id: context.language) { await load() }
            .refreshable { await load() }
            .sheet(item: $account.editor) { editor in
                ProfileEditSheet(editor: editor, model: account, language: context.language)
            }
            .sheet(isPresented: $showsDeletion) {
                DeletionSheet(model: deletion, language: context.language, signOut: context.account.signOut)
            }
            .navigationDestination(isPresented: $showsSessions) {
                SessionsPage(model: sessions, context: context)
            }
            .accessibilityIdentifier("account-page")
    }

    @ViewBuilder
    private var styledList: some View {
        if context.space == .employee {
            accountList.fiveBoardList()
        } else {
            accountList
        }
    }

    private var accountList: some View {
        List {
            ProfileSections(model: account, context: context)
            if context.space == .employee {
                // The management space has its own pages for these.
                HRHelpSections(context: context)
            }
            AccountSettingsSections(
                context: context,
                password: password,
                openSessions: { showsSessions = true },
                openDeletion: {
                    if let open = context.account.openDeletion {
                        open()
                    } else {
                        showsDeletion = true
                    }
                }
            )
        }
    }

    private func load() async {
        await account.load()
        guard context.isCurrent(), !Task.isCancelled else { return }
        await password.load(profileEmail: account.linked?.email)
    }
}

extension HRFeatureContext {
    /// The explicit Employee Me grant plus its linked identity is required even from Management.
    /// A stale ID in a management-only or explicitly denied personal space is not a personal grant.
    var personalProfileEmployeeID: UUID? {
        isCurrent() && everywhere.contains(.employee(.me)) ? employeeID : nil
    }
}
