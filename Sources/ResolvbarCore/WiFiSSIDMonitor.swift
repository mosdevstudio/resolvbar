import CoreLocation
import CoreWLAN
import Foundation

public enum WiFiLocationAuthState: Sendable, Equatable {
    case notDetermined
    case authorized
    case denied
}

/// Strictly opt-in Wi-Fi SSID reader.
/// Does NOT instantiate `CLLocationManager` or request Location Services unless the user explicitly enables
/// Wi-Fi Auto-Switch in Settings.
@MainActor
public final class WiFiSSIDMonitor: NSObject, CLLocationManagerDelegate {
    private var locationManager: CLLocationManager?
    private let onAuthChange: @MainActor () -> Void

    public init(onAuthChange: @escaping @MainActor () -> Void) {
        self.onAuthChange = onAuthChange
        super.init()
    }

    public var authorizationState: WiFiLocationAuthState {
        let status: CLAuthorizationStatus
        if let locationManager {
            status = locationManager.authorizationStatus
        } else {
            status = CLLocationManager().authorizationStatus
        }
        switch status {
        case .authorizedAlways, .authorized:
            return .authorized
        case .denied, .restricted:
            return .denied
        case .notDetermined:
            return .notDetermined
        @unknown default:
            return .denied
        }
    }

    public func requestLocationAuthorizationIfNeeded() {
        let manager = locationManager ?? {
            let m = CLLocationManager()
            m.delegate = self
            self.locationManager = m
            return m
        }()
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
    }

    public func currentSSID() -> String? {
        guard let ssid = CWWiFiClient.shared().interface()?.ssid(), !ssid.isEmpty else {
            return nil
        }
        return ssid
    }

    public nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in
            self?.onAuthChange()
        }
    }
}
