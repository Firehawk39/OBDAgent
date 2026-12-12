import Foundation
import CoreLocation
import SwiftUI
import MapKit

@MainActor
final class GPSRouteManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var isEnabled: Bool = false
    @Published var backgroundLoggingEnabled: Bool = true
    @Published var latestCoordinate: CLLocationCoordinate2D?
    @Published var latestAltitudeMeters: Double?
    @Published var latestSpeedKmh: Double?
    @Published var latestCourseDegrees: Double?
    @Published var horizontalAccuracyMeters: Double?
    @Published var authorizationStatus: CLAuthorizationStatus = .notDetermined

    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.activityType = .automotiveNavigation
        manager.distanceFilter = 5.0 // Meters
        authorizationStatus = manager.authorizationStatus
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        if enabled {
            if manager.authorizationStatus == .notDetermined {
                if backgroundLoggingEnabled {
                    manager.requestAlwaysAuthorization()
                } else {
                    manager.requestWhenInUseAuthorization()
                }
            } else if backgroundLoggingEnabled && manager.authorizationStatus == .authorizedWhenInUse {
                manager.requestAlwaysAuthorization()
            }
            applyBackgroundConfig()
            manager.startUpdatingLocation()
        } else {
            manager.allowsBackgroundLocationUpdates = false
            manager.stopUpdatingLocation()
        }
    }

    func setBackgroundLogging(_ enabled: Bool) {
        backgroundLoggingEnabled = enabled
        if enabled && isEnabled && (manager.authorizationStatus == .notDetermined || manager.authorizationStatus == .authorizedWhenInUse) {
            manager.requestAlwaysAuthorization()
        }
        applyBackgroundConfig()
    }

    private func applyBackgroundConfig() {
        let activeBg = isEnabled && backgroundLoggingEnabled
        manager.allowsBackgroundLocationUpdates = activeBg
        manager.pausesLocationUpdatesAutomatically = !activeBg
        manager.showsBackgroundLocationIndicator = activeBg
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            if self.isEnabled && (status == .authorizedWhenInUse || status == .authorizedAlways) {
                manager.startUpdatingLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        let coord = loc.coordinate
        let alt = loc.altitude
        let spd = loc.speed >= 0 ? loc.speed * 3.6 : nil
        let course = loc.course >= 0 ? loc.course : nil
        let acc = loc.horizontalAccuracy >= 0 ? loc.horizontalAccuracy : nil
        Task { @MainActor in
            self.latestCoordinate = coord
            self.latestAltitudeMeters = alt
            self.latestSpeedKmh = spd
            self.latestCourseDegrees = course
            self.horizontalAccuracyMeters = acc
        }
    }

    func reverseGeocode(_ coord: CLLocationCoordinate2D) async -> String? {
        let loc = CLLocation(latitude: coord.latitude, longitude: coord.longitude)
        guard let placemarks = try? await geocoder.reverseGeocodeLocation(loc),
              let p = placemarks.first else {
            return nil
        }
        let parts = [p.subLocality, p.locality].compactMap { $0 }.filter { !$0.isEmpty }
        if !parts.isEmpty { return parts.joined(separator: ", ") }
        return p.name
    }
}

struct RouteMapView: UIViewRepresentable {
    let coordinates: [CLLocationCoordinate2D]
    var startTitle: String = "Point A (Start)"
    var endTitle: String = "Point B (End)"

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.showsUserLocation = true
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        map.removeOverlays(map.overlays)
        map.removeAnnotations(map.annotations)
        guard !coordinates.isEmpty else { return }

        let polyline = MKPolyline(coordinates: coordinates, count: coordinates.count)
        map.addOverlay(polyline)

        if let first = coordinates.first {
            let startPin = MKPointAnnotation()
            startPin.coordinate = first
            startPin.title = startTitle
            map.addAnnotation(startPin)
        }
        if let last = coordinates.last, coordinates.count > 1 {
            let endPin = MKPointAnnotation()
            endPin.coordinate = last
            endPin.title = endTitle
            map.addAnnotation(endPin)
        }

        let rect = polyline.boundingMapRect
        if !rect.isNull && !rect.isEmpty {
            map.setVisibleMapRect(rect, edgePadding: UIEdgeInsets(top: 32, left: 32, bottom: 32, right: 32), animated: true)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let poly = overlay as? MKPolyline {
                let renderer = MKPolylineRenderer(polyline: poly)
                renderer.strokeColor = .systemBlue
                renderer.lineWidth = 4
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }
    }
}
