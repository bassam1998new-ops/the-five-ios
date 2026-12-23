import CoreObservability
import Foundation

final class RecordingCrashReporter: CrashReporter, @unchecked Sendable {
    struct CapturedError: Sendable {
        var error: SanitizedError
        var requestId: String?
        var metadata: [String: String]
    }

    private let lock = NSLock()
    private var storedBreadcrumbs: [ObservabilityBreadcrumb] = []
    private var storedErrors: [CapturedError] = []
    private var storedStartCount = 0

    var breadcrumbs: [ObservabilityBreadcrumb] {
        lock.lock()
        defer { lock.unlock() }
        return storedBreadcrumbs
    }

    var errors: [CapturedError] {
        lock.lock()
        defer { lock.unlock() }
        return storedErrors
    }

    var startCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return storedStartCount
    }

    func start(configuration: ObservabilityConfiguration) {
        _ = configuration
        lock.lock()
        storedStartCount += 1
        lock.unlock()
    }

    func addBreadcrumb(_ breadcrumb: ObservabilityBreadcrumb) {
        lock.lock()
        storedBreadcrumbs.append(breadcrumb)
        lock.unlock()
    }

    func captureError(_ error: SanitizedError, requestId: String?, metadata: [String: String]) {
        lock.lock()
        storedErrors.append(CapturedError(error: error, requestId: requestId, metadata: metadata))
        lock.unlock()
    }
}

final class RecordingAnalyticsTracker: AnalyticsTracker, @unchecked Sendable {
    private let lock = NSLock()
    private var storedEvents: [ObservabilityEvent] = []
    private var storedStartCount = 0

    var events: [ObservabilityEvent] {
        lock.lock()
        defer { lock.unlock() }
        return storedEvents
    }

    var startCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return storedStartCount
    }

    func start(configuration: ObservabilityConfiguration) {
        _ = configuration
        lock.lock()
        storedStartCount += 1
        lock.unlock()
    }

    func track(_ event: ObservabilityEvent) {
        lock.lock()
        storedEvents.append(event)
        lock.unlock()
    }
}

func sampleEmail() -> String {
    "person" + "@" + "example.invalid"
}

func sampleArabicEmail() -> String {
    "مستخدم" + "@" + "example.invalid"
}

func sampleEncodedEmail() -> String {
    "person" + "%40" + "example.invalid"
}
