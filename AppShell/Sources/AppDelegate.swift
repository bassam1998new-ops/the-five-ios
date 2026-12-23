import CoreObservability
import DesignSystem
import OSLog
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        DesignFonts.registerAll()
        let result = Observability.start(configuration: .fromRuntime())
        Logger(subsystem: "space.thefive.app", category: "Observability")
            .info("start_duration_ms=\(result.durationMilliseconds, privacy: .public)")
        return true
    }
}
