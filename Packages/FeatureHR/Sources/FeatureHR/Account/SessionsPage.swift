import CoreNetwork
import DesignSystem
import SwiftUI

struct SessionsPage: View {
    @Bindable var model: SessionsModel
    let context: HRFeatureContext

    @State private var target: AccountSession?
    @State private var confirmsOthers = false

    private var language: FiveAppLanguage {
        context.language
    }

    var body: some View {
        List {
            noticeSection
            if let sessions = model.sessions.value {
                list(sessions)
                othersSection(sessions)
            } else if model.sessions.problem != nil {
                failed
            } else {
                LiveStateView(model.sessions, language: language) { await model.load() } content: { _ in EmptyView() }
            }
        }
        .navigationTitle(copy("settings.devices"))
        .task(id: context.language) { await model.load() }
        .refreshable { await model.load() }
        .confirmationDialog(
            AccountCopy.format("devices.signOut.title", language, name(target)),
            isPresented: Binding(get: { target != nil }, set: {
                if !$0 {
                    target = nil
                }
            }),
            titleVisibility: .visible, presenting: target
        ) { session in
            Button(copy("devices.signOut"), role: .destructive) {
                Task { await model.signOut(session, name: name(session)) }
            }
            .accessibilityIdentifier("device-sign-out-confirm")
            Button(copy("action.cancel"), role: .cancel) {}
        } message: { _ in
            Text(copy("devices.signOut.body"))
        }
        .accessibilityIdentifier("devices-page")
    }

    @ViewBuilder
    private var noticeSection: some View {
        if let notice = model.notice {
            Section {
                switch notice {
                case let .signedOut(name):
                    Text(AccountCopy.format("devices.signedOut", language, name))
                case let .notListed(name):
                    Text(AccountCopy.format("devices.notListed", language, name))
                case .othersSignedOut:
                    Text(copy("devices.othersSignedOut"))
                case .othersStillListed:
                    Text(copy("devices.othersStillListed"))
                case .othersUnverified:
                    Text(copy("devices.othersUnverified"))
                case .noOtherDevices:
                    Text(copy("devices.noOtherDevices"))
                case let .failed(message):
                    Text(message ?? copy("devices.failed")).foregroundStyle(Color.five.destructive)
                }
            }
            .accessibilityIdentifier("devices-notice")
        }
    }

    private var failed: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            Text(copy("devices.loadFailed"))
            Button(copy("action.retry")) {
                Task { await model.load() }
            }
            .frame(minHeight: CGFloat.five.minTapTarget)
            .accessibilityIdentifier("devices-retry")
        }
    }

    private func list(_ sessions: [AccountSession]) -> some View {
        Section {
            if model.sessions.problem != nil {
                failed
            }
            ForEach(sessions.prefix(model.visibleCount)) { session in
                row(session)
            }
            if sessions.count > model.visibleCount {
                Button(copy("devices.showMore")) {
                    model.visibleCount += SessionsModel.pageSize
                }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("devices-show-more")
            }
        }
    }

    private func row(_ session: AccountSession) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(name(session)).font(Font.five.headline)
                if let date = session.signedInAt {
                    detail("devices.signedIn", AccountCopy.dateTime(date, language))
                }
                if session.isCurrent {
                    detail("devices.lastActive", copy("devices.now"))
                } else if let date = session.lastActiveAt {
                    detail("devices.lastActive", AccountCopy.dateTime(date, language))
                }
            }
            .accessibilityElement(children: .combine)
            if session.isCurrent {
                Text(copy("devices.thisDevice"))
                    .font(Font.five.secondary.weight(.semibold))
                    .accessibilityIdentifier("device-current")
            } else {
                Button(copy("devices.signOut"), role: .destructive) { target = session }
                    .buttonStyle(.borderless)
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .disabled(!model.canAct)
                    .accessibilityLabel(AccountCopy.format("devices.signOutNamed", language, name(session)))
                    .accessibilityIdentifier("device-sign-out")
            }
        }
    }

    private func detail(_ key: String, _ value: String) -> some View {
        Text(AccountCopy.format(key, language, value))
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.inkSecondary)
    }

    @ViewBuilder
    private func othersSection(_ sessions: [AccountSession]) -> some View {
        if sessions.contains(where: { !$0.isCurrent }) || model.others.unconfirmedDraft != nil {
            Section {
                Button(copy("devices.signOutOthers"), role: .destructive) { confirmsOthers = true }
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .disabled(!model.canAct)
                    .accessibilityIdentifier("devices-sign-out-others")
                    .confirmationDialog(
                        copy("devices.signOutOthers.title"), isPresented: $confirmsOthers, titleVisibility: .visible
                    ) {
                        Button(copy("devices.signOutOthers"), role: .destructive) {
                            Task { await model.signOutOthers() }
                        }
                        .accessibilityIdentifier("devices-sign-out-others-confirm")
                        Button(copy("action.cancel"), role: .cancel) {}
                    } message: {
                        Text(copy("devices.signOutOthers.body"))
                    }
                AccountWriteNotice(write: model.others, language: language, disabled: model.isBusy) {
                    await model.retryOthers()
                }
            }
        }
    }

    private func name(_ session: AccountSession?) -> String {
        AccountCopy.deviceName(session?.userAgent, language)
    }

    private func copy(_ key: String) -> String {
        AccountCopy.text(key, language)
    }
}
