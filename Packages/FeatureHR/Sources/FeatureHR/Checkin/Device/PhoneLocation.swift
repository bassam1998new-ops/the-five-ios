#if os(iOS)
import CoreContracts
import CoreLocation

/// One reading of the phone's location, asking for permission the first time it is needed.
public struct PhoneLocation: LocationReading {
    public init() {}

    @MainActor
    public func current() async -> Result<DeviceFix, LocationFailure> {
        await LocationRequest().run()
    }
}

@MainActor
private final class LocationRequest: NSObject, @preconcurrency CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<Result<DeviceFix, LocationFailure>, Never>?
    private var isReading = false

    func run() async -> Result<DeviceFix, LocationFailure> {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            manager.desiredAccuracy = kCLLocationAccuracyBest
            manager.delegate = self
            proceed()
        }
    }

    private func proceed() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            guard manager.accuracyAuthorization == .fullAccuracy else {
                finish(.failure(.approximateOnly))
                return
            }
            guard !isReading else { return }
            isReading = true
            manager.requestLocation()
        default:
            finish(.failure(.denied))
        }
    }

    private func finish(_ result: Result<DeviceFix, LocationFailure>) {
        manager.delegate = nil
        continuation?.resume(returning: result)
        continuation = nil
    }

    func locationManagerDidChangeAuthorization(_: CLLocationManager) {
        guard continuation != nil else { return }
        proceed()
    }

    func locationManager(_: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last, location.horizontalAccuracy >= 0 else {
            finish(.failure(.unavailable))
            return
        }
        finish(.success(DeviceFix(
            latitude: location.coordinate.latitude, longitude: location.coordinate.longitude,
            accuracyMeters: location.horizontalAccuracy, takenAt: location.timestamp
        )))
    }

    func locationManager(_: CLLocationManager, didFailWithError _: any Error) {
        finish(.failure(manager.authorizationStatus == .denied ? .denied : .unavailable))
    }
}
#endif
