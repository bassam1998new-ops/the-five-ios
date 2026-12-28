import CoreObservability
import OSLog
import UIKit
#if canImport(CrashReportsSentry)
import CrashReportsSentry
#endif

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        let configuration = ObservabilityConfiguration.fromRuntime()
        let result = Observability.start(
            configuration: configuration,
            crashReporter: configuration.isSentryEnabled ? Self.crashReporter : nil
        )
        Logger(subsystem: "space.thefive.app", category: "Observability")
            .info("start_duration_ms=\(result.durationMilliseconds, privacy: .public)")
        return true
    }

    private static var crashReporter: (any CrashReporter)? {
        #if canImport(CrashReportsSentry)
        SentryCrashReporter()
        #else
        nil
        #endif
    }
}
