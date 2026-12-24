import CoreAuth
import Foundation

/// Where the push address comes from. The app has none until a messaging SDK is added.
public protocol PushTokenSource: Sendable {
    func currentToken() async -> String?
}

/// Keeps the server's push address for this install in step with who is signed in.
///
/// Without a token source or an accepted bundle id it sends nothing at all. Operations run one after
/// another, so a removal at sign-out cannot be overtaken by a registration that was already on its way.
public actor PushRegistration {
    public struct Install: Sendable {
        let appID: PushAppID
        let build: Int
        let deviceID: @Sendable () -> UUID
        let language: @Sendable () -> String

        public init(
            appID: PushAppID, build: Int,
            deviceID: @escaping @Sendable () -> UUID, language: @escaping @Sendable () -> String
        ) {
            self.appID = appID
            self.build = build
            self.deviceID = deviceID
            self.language = language
        }
    }

    private struct Attempt: Equatable {
        let scope: SessionScope
        let registration: PushTokenRegistration
        let key: UUID
    }

    private let api: LiveAPI
    private let source: (any PushTokenSource)?
    private let install: Install?
    private var scope: SessionScope?
    private var confirmed: (scope: SessionScope, registration: PushTokenRegistration)?
    private var pending: Attempt?
    private var tail: Task<Void, Never>?

    public init(api: LiveAPI, source: (any PushTokenSource)?, install: Install?) {
        self.api = api
        self.source = source
        self.install = install
    }

    /// Call after sign-in and whenever the signed-in scope changes.
    public func signedIn(_ scope: SessionScope) async {
        await enqueue {
            await self.adopt(scope)
            await self.register()
        }
    }

    /// Call when the token or the app language changes.
    public func refresh() async {
        await enqueue { await self.register() }
    }

    /// Call before the session ends, and before the account is deleted.
    public func willSignOut() async {
        await enqueue { await self.remove() }
    }

    /// A random id made once and kept with the app's preferences.
    public static func installationID(suite: String? = nil, key: String = "push-installation-id") -> UUID {
        let defaults = suite.flatMap(UserDefaults.init(suiteName:)) ?? .standard
        if let saved = defaults.string(forKey: key).flatMap(UUID.init(uuidString:)) {
            return saved
        }
        let value = UUID()
        defaults.set(value.uuidString, forKey: key)
        return value
    }

    private func enqueue(_ operation: @escaping @Sendable () async -> Void) async {
        let previous = tail
        let next = Task {
            await previous?.value
            await operation()
        }
        tail = next
        await next.value
    }

    private func adopt(_ next: SessionScope) {
        scope = next
    }

    private func register() async {
        guard let scope, let source, let install, let token = await source.currentToken(),
              (20 ... 4096).contains(token.count)
        else { return }
        let registration = PushTokenRegistration(
            deviceID: install.deviceID(), appID: install.appID, token: token,
            build: install.build, locale: install.language()
        )
        if let confirmed, confirmed.scope == scope, confirmed.registration == registration {
            return
        }
        // The same content keeps its key until the server confirms it.
        if pending?.scope != scope || pending?.registration != registration {
            pending = Attempt(scope: scope, registration: registration, key: UUID())
        }
        guard let pending else { return }
        switch await api.registerPushToken(scope, key: pending.key, registration: registration) {
        case .success: break
        case let .failure(problem) where problem.kind == .savedEarlier: break
        case let .failure(problem):
            // The server keeps a refusal under its key, so the next attempt needs a new one.
            if !problem.leavesWriteUnconfirmed {
                self.pending = nil
            }
            return
        }
        confirmed = (scope, registration)
        self.pending = nil
    }

    private func remove() async {
        defer {
            scope = nil
            confirmed = nil
            pending = nil
        }
        // An earlier launch may have registered, so removal does not depend on this one having done so.
        guard let scope, source != nil, let install else { return }
        _ = await api.deletePushToken(scope, deviceID: install.deviceID())
    }
}
