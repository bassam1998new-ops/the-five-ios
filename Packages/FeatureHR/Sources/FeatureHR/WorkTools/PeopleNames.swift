import CoreNetwork
import Foundation

extension HRFeatureContext {
    /// Names for the employee ids a page shows. Empty without People access or when they cannot be read.
    func peopleNames() async -> [UUID: String] {
        guard features.contains("people"), can(.management(.people)),
              case let .success(names) = await api.documentOwnerNames(scope)
        else { return [:] }
        return names
    }
}
