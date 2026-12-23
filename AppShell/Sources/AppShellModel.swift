import FeatureFinance
import FeatureHR
import FeatureWorkplace
import Observation

@MainActor
@Observable
final class AppShellModel {
    let title = "The Five"

    let registeredFeatureEntryPoints: [String] = [
        String(describing: FeatureHRRootView.self),
        String(describing: FeatureWorkplaceRootView.self),
        String(describing: FeatureFinanceRootView.self),
    ]
}
