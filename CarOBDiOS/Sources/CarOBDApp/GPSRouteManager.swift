import Foundation
import CoreLocation
import SwiftUI
import MapKit
import CarOBDCore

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

    func requestAuthorizationIfNeeded() {
        let status = manager.authorizationStatus
        authorizationStatus = status
        if status == .notDetermined {
            if backgroundLoggingEnabled {
                manager.requestAlwaysAuthorization()
            } else {
                manager.requestWhenInUseAuthorization()
            }
        } else if backgroundLoggingEnabled && status == .authorizedWhenInUse {
            manager.requestAlwaysAuthorization()
        }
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
        // Street-level: thoroughfare + subThoroughfare (or placemark name) combined with the city,
        // e.g. "Via di Città 24, Siena" instead of just "Siena".
        let streetParts = [p.thoroughfare, p.subThoroughfare].compactMap { $0 }.filter { !$0.isEmpty }
        let street: String? = !streetParts.isEmpty
            ? streetParts.joined(separator: " ")
            : (p.name ?? nil)
        let cityParts = [p.subLocality, p.locality].compactMap { $0 }.filter { !$0.isEmpty }
        let city: String? = !cityParts.isEmpty
            ? cityParts.joined(separator: ", ")
            : (p.administrativeArea ?? nil)
        switch (street, city) {
        case (let s?, let c?): return "\(s), \(c)"
        case (let s?, nil): return s
        case (nil, let c?): return c
        case (nil, nil): return p.name
        }
    }
}

// MARK: - Speed-gradient trip map

/// Shared green → yellow → orange → red color scale used by both the route
/// polyline renderer and the legend, so the two always agree on what a color means.
enum RouteSpeedColor {
    static let stops: [(position: Double, color: UIColor)] = [
        (0.00, UIColor(red: 0.13, green: 0.77, blue: 0.37, alpha: 1)),
        (0.50, UIColor(red: 0.99, green: 0.76, blue: 0.04, alpha: 1)),
        (0.75, UIColor(red: 0.96, green: 0.49, blue: 0.13, alpha: 1)),
        (1.00, UIColor(red: 0.90, green: 0.22, blue: 0.20, alpha: 1))
    ]

    static func color(for t: Double) -> UIColor {
        let v = min(1.0, max(0.0, t))
        guard v > stops.first!.position else { return stops.first!.color }
        guard v < stops.last!.position else { return stops.last!.color }
        for i in 0..<(stops.count - 1) where v >= stops[i].position && v <= stops[i + 1].position {
            let span = stops[i + 1].position - stops[i].position
            let f = span > 0 ? (v - stops[i].position) / span : 0
            return mix(stops[i].color, stops[i + 1].color, CGFloat(f))
        }
        return stops.last!.color
    }

    private static func mix(_ a: UIColor, _ b: UIColor, _ f: CGFloat) -> UIColor {
        var ar: CGFloat = 0, ag: CGFloat = 0, ab: CGFloat = 0
        var br: CGFloat = 0, bg: CGFloat = 0, bb: CGFloat = 0
        a.getRed(&ar, green: &ag, blue: &ab, alpha: nil)
        b.getRed(&br, green: &bg, blue: &bb, alpha: nil)
        return UIColor(red: ar + (br - ar) * f, green: ag + (bg - ag) * f, blue: ab + (bb - ab) * f, alpha: 1)
    }
}

/// Start/End route endpoint pin (green start, red finish).
final class TripEndpointAnnotation: NSObject, MKAnnotation {
    let isStart: Bool
    let coordinate: CLLocationCoordinate2D
    let title: String?
    var subtitle: String? { get { nil } }

    init(coordinate: CLLocationCoordinate2D, isStart: Bool, title: String) {
        self.coordinate = coordinate
        self.isStart = isStart
        self.title = title
    }
}

/// Draws the trip polyline as a per-segment speed gradient (green → red),
/// with an optional glowing accent dot sweeping once from Point A to Point B.
final class SpeedGradientPolylineRenderer: MKPolylineRenderer {
    private var points: [MKMapPoint] = []
    private var speedsKmh: [Double] = []
    private var maxSpeedKmh: Double = 0
    var dotProgress: CGFloat? = nil
    var accentColor: UIColor = AccentColorPreset.electricCyan.uiColor

    override init(overlay: MKOverlay) {
        super.init(overlay: overlay)
    }

    override init(polyline: MKPolyline) {
        super.init(polyline: polyline)
    }

    convenience init(polyline: MKPolyline, points: [MKMapPoint], speedsKmh: [Double], maxSpeedKmh: Double, dotProgress: CGFloat? = nil, accentColor: UIColor = AccentColorPreset.electricCyan.uiColor) {
        self.init(polyline: polyline)
        self.points = points
        self.speedsKmh = speedsKmh
        self.maxSpeedKmh = maxSpeedKmh
        self.dotProgress = dotProgress
        self.accentColor = accentColor
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        guard points.count >= 2, zoomScale > 0 else { return }
        let width = max(3.0 / zoomScale, min(14.0 / zoomScale, MKRoadWidthAtZoomScale(zoomScale) * 1.4))
        context.setLineCap(.round)
        context.setLineJoin(.round)
        let hasSpeeds = !speedsKmh.isEmpty
        let maxRef = maxSpeedKmh > 0.01 ? maxSpeedKmh : 1

        // Pass 0: subtle dark halo for contrast over any map style.
        context.setLineWidth(width * 1.7)
        context.setStrokeColor(UIColor(white: 0, alpha: 0.22).cgColor)
        for i in 0..<(points.count - 1) {
            context.beginPath()
            context.move(to: point(for: points[i]))
            context.addLine(to: point(for: points[i + 1]))
            context.strokePath()
        }

        // Pass 1: per-segment speed color (mid-scale when there's no speed data).
        context.setLineWidth(width)
        for i in 0..<(points.count - 1) {
            let t: Double
            if hasSpeeds {
                let speed = (i < speedsKmh.count) ? speedsKmh[i] : 0
                t = maxRef > 0 ? min(1.0, max(0.0, speed / maxRef)) : 0.5
            } else {
                t = 0.5
            }
            context.setStrokeColor(RouteSpeedColor.color(for: t).cgColor)
            context.beginPath()
            context.move(to: point(for: points[i]))
            context.addLine(to: point(for: points[i + 1]))
            context.strokePath()
        }

        // Option 3: Glowing accent dot with white center sweeping along the route.
        if let rawProgress = dotProgress {
            let clamped = min(1.0, max(0.0, rawProgress))
            let totalSegs = CGFloat(points.count - 1)
            let segFloat = clamped * totalSegs
            let idx = min(points.count - 2, max(0, Int(floor(segFloat))))
            let frac = min(1.0, max(0.0, segFloat - CGFloat(idx)))
            let p1 = point(for: points[idx])
            let p2 = point(for: points[idx + 1])
            let pos = CGPoint(x: p1.x + (p2.x - p1.x) * frac, y: p1.y + (p2.y - p1.y) * frac)

            let haloR = width * 2.1
            context.setFillColor(accentColor.withAlphaComponent(0.32).cgColor)
            context.fillEllipse(in: CGRect(x: pos.x - haloR, y: pos.y - haloR, width: haloR * 2, height: haloR * 2))

            let ringR = width * 1.35
            context.setFillColor(accentColor.cgColor)
            context.fillEllipse(in: CGRect(x: pos.x - ringR, y: pos.y - ringR, width: ringR * 2, height: ringR * 2))

            let coreR = width * 0.72
            context.setFillColor(UIColor.white.cgColor)
            context.fillEllipse(in: CGRect(x: pos.x - coreR, y: pos.y - coreR, width: coreR * 2, height: coreR * 2))
        }
    }
}

// MARK: - SwiftUI trip map

struct RouteMapUIView: UIViewRepresentable {
    let coordinates: [CLLocationCoordinate2D]
    var startTitle: String
    var endTitle: String
    var speedsKmh: [Double]
    var maxSpeedKmh: Double
    var isLight: Bool = false

    init(coordinates: [CLLocationCoordinate2D], startTitle: String, endTitle: String, speedsKmh: [Double], maxSpeedKmh: Double, isLight: Bool = false) {
        self.coordinates = coordinates
        self.startTitle = startTitle
        self.endTitle = endTitle
        self.speedsKmh = speedsKmh
        self.maxSpeedKmh = maxSpeedKmh
        self.isLight = isLight
    }

    /// Stable identity of the drawn route so `updateUIView` can skip redundant work
    /// (e.g. switching OBD chart channels in `TripDetailView` must not re-fit the map).
    private var routeSignature: String {
        var lat = 0.0, lon = 0.0
        for c in coordinates { lat += c.latitude; lon += c.longitude }
        return "\(coordinates.count)|\(lat)|\(lon)|\(speedsKmh.count)|\(maxSpeedKmh)|\(startTitle)|\(endTitle)"
    }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.showsUserLocation = false
        map.pointOfInterestFilter = .excludingAll
        // Dark / muted map styling (plan Step 2.2) that follows the app theme.
        map.mapType = .mutedStandard
        map.overrideUserInterfaceStyle = isLight ? .light : .dark
        map.showsCompass = false
        map.showsScale = false
        map.isScrollEnabled = false
        map.isZoomEnabled = false
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        map.isUserInteractionEnabled = false
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        map.overrideUserInterfaceStyle = isLight ? .light : .dark
        guard context.coordinator.appliedSignature != routeSignature else { return }
        context.coordinator.appliedSignature = routeSignature
        context.coordinator.speedsKmh = speedsKmh
        context.coordinator.maxSpeedKmh = maxSpeedKmh
        context.coordinator.startTitle = startTitle
        context.coordinator.endTitle = endTitle
        context.coordinator.routeMapPoints = coordinates.map { MKMapPoint($0) }
        context.coordinator.stopReveal()

        map.removeOverlays(map.overlays)
        map.removeAnnotations(map.annotations)
        guard !coordinates.isEmpty else { return }

        let polyline = MKPolyline(coordinates: coordinates, count: coordinates.count)
        map.addOverlay(polyline)

        if let first = coordinates.first {
            map.addAnnotation(TripEndpointAnnotation(coordinate: first, isStart: true, title: startTitle))
        }
        if let last = coordinates.last, coordinates.count > 1 {
            map.addAnnotation(TripEndpointAnnotation(coordinate: last, isStart: false, title: endTitle))
        }

        if coordinates.count > 1 {
            context.coordinator.startReveal()
        }

        let rect = polyline.boundingMapRect
        if !rect.isNull && !rect.isEmpty {
            map.setVisibleMapRect(rect, edgePadding: UIEdgeInsets(top: 40, left: 40, bottom: 44, right: 40), animated: false)
        }
    }

    static func dismantleUIView(_ uiView: MKMapView, coordinator: Coordinator) {
        coordinator.stopReveal()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var appliedSignature: String?
        var speedsKmh: [Double] = []
        var maxSpeedKmh: Double = 0
        var startTitle: String = "Start"
        var endTitle: String = "End"
        var routeMapPoints: [MKMapPoint] = []
        private weak var activeRenderer: SpeedGradientPolylineRenderer?
        private var displayLink: CADisplayLink?
        private var revealStartTime: CFTimeInterval?

        deinit {
            displayLink?.invalidate()
            displayLink = nil
        }

        func stopReveal() {
            displayLink?.invalidate()
            displayLink = nil
            revealStartTime = nil
            activeRenderer?.dotProgress = nil
            activeRenderer?.setNeedsDisplay()
            activeRenderer = nil
        }

        func startReveal() {
            displayLink?.invalidate()
            displayLink = nil
            revealStartTime = nil
            let link = CADisplayLink(target: self, selector: #selector(handleRevealTick))
            displayLink = link
            link.add(to: .main, forMode: .common)
        }

        @objc private func handleRevealTick(_ link: CADisplayLink) {
            guard let renderer = activeRenderer else { return }
            let start: CFTimeInterval
            if let existing = revealStartTime {
                start = existing
            } else {
                revealStartTime = link.timestamp
                start = link.timestamp
            }
            let elapsed = max(0, link.timestamp - start)
            let duration: CFTimeInterval = 2.0
            let progress = min(1.0, max(0.0, elapsed / duration))
            renderer.dotProgress = CGFloat(progress)
            renderer.setNeedsDisplay()
            if progress >= 1.0 {
                stopReveal()
            }
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let poly = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let rawPts = poly.points()
            let pts = Array(UnsafeBufferPointer(start: rawPts, count: poly.pointCount))
            let accent = (AccentColorPreset(rawValue: CSTheme.accentIndex) ?? .performanceRed).uiColor
            let initialDot: CGFloat? = (displayLink != nil && pts.count >= 2) ? 0.0 : nil
            let renderer = SpeedGradientPolylineRenderer(
                polyline: poly,
                points: pts,
                speedsKmh: speedsKmh,
                maxSpeedKmh: maxSpeedKmh,
                dotProgress: initialDot,
                accentColor: accent
            )
            if displayLink != nil {
                activeRenderer = renderer
            }
            return renderer
        }

        private enum LabelSide {
            case above, below, leading, trailing
        }

        private func bestLabelSide(isStart: Bool) -> LabelSide {
            guard routeMapPoints.count >= 2 else { return isStart ? .above : .below }
            let anchor = isStart ? routeMapPoints[0] : routeMapPoints[routeMapPoints.count - 1]
            let sliceCount = min(40, routeMapPoints.count - 1)
            let nearby: ArraySlice<MKMapPoint> = isStart
                ? routeMapPoints[1...sliceCount]
                : routeMapPoints[(routeMapPoints.count - 1 - sliceCount)..<(routeMapPoints.count - 1)]

            // Compute route bounding-box center so ties favor pointing outward.
            var minX = routeMapPoints[0].x, maxX = routeMapPoints[0].x
            var minY = routeMapPoints[0].y, maxY = routeMapPoints[0].y
            for p in routeMapPoints {
                if p.x < minX { minX = p.x }
                if p.x > maxX { maxX = p.x }
                if p.y < minY { minY = p.y }
                if p.y > maxY { maxY = p.y }
            }
            let cx = (minX + maxX) / 2, cy = (minY + maxY) / 2
            let outX = anchor.x - cx, outY = anchor.y - cy
            let outLen = max(1e-6, hypot(outX, outY))

            let candidates: [(LabelSide, Double, Double, Double)] = [
                (.below, 0, 1, 0.04),
                (.above, 0, -1, 0.03),
                (.trailing, 1, 0, 0.0),
                (.leading, -1, 0, 0.0)
            ]

            var bestSide: LabelSide = isStart ? .above : .below
            var bestScore = -Double.infinity
            for (side, dx, dy, layoutBias) in candidates {
                // Penalize route segments heading into this candidate direction.
                var maxAlignment = 0.0
                var avgAlignment = 0.0
                var n = 0.0
                for p in nearby {
                    let vx = p.x - anchor.x
                    let vy = p.y - anchor.y
                    let dist = hypot(vx, vy)
                    guard dist > 1e-6 else { continue }
                    let dot = (vx * dx + vy * dy) / dist
                    if dot > maxAlignment { maxAlignment = dot }
                    avgAlignment += max(0, dot)
                    n += 1
                }
                let meanPos = n > 0 ? avgAlignment / n : 0
                let outward = (outX * dx + outY * dy) / outLen
                let score = -(maxAlignment * 0.65 + meanPos * 0.35) + outward * 0.25 + layoutBias
                if score > bestScore {
                    bestScore = score
                    bestSide = side
                }
            }
            return bestSide
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let endpoint = annotation as? TripEndpointAnnotation else { return nil }
            let reuseID = endpoint.isStart ? "CS_TRIP_START" : "CS_TRIP_END"
            let view = MKAnnotationView(annotation: endpoint, reuseIdentifier: reuseID)
            view.frame = CGRect(x: 0, y: 0, width: 28, height: 28)
            view.centerOffset = .zero
            view.image = Self.endpointImage(isStart: endpoint.isStart)
            view.canShowCallout = true

            if let text = endpoint.title, !text.isEmpty {
                let container = UIView()
                container.backgroundColor = UIColor.black.withAlphaComponent(0.68)
                container.layer.cornerRadius = 5
                container.layer.masksToBounds = true
                container.translatesAutoresizingMaskIntoConstraints = false

                let label = UILabel()
                label.text = text
                label.font = .systemFont(ofSize: 9.5, weight: .semibold)
                label.textColor = .white
                label.lineBreakMode = .byTruncatingTail
                label.numberOfLines = 1
                label.translatesAutoresizingMaskIntoConstraints = false
                container.addSubview(label)
                view.addSubview(container)

                NSLayoutConstraint.activate([
                    label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 5),
                    label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -5),
                    label.topAnchor.constraint(equalTo: container.topAnchor, constant: 2),
                    label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -2),
                    container.widthAnchor.constraint(lessThanOrEqualToConstant: 140)
                ])

                switch bestLabelSide(isStart: endpoint.isStart) {
                case .above:
                    NSLayoutConstraint.activate([
                        container.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                        container.bottomAnchor.constraint(equalTo: view.topAnchor, constant: -4)
                    ])
                case .below:
                    NSLayoutConstraint.activate([
                        container.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                        container.topAnchor.constraint(equalTo: view.bottomAnchor, constant: 4)
                    ])
                case .leading:
                    NSLayoutConstraint.activate([
                        container.centerYAnchor.constraint(equalTo: view.centerYAnchor),
                        container.trailingAnchor.constraint(equalTo: view.leadingAnchor, constant: -4)
                    ])
                case .trailing:
                    NSLayoutConstraint.activate([
                        container.centerYAnchor.constraint(equalTo: view.centerYAnchor),
                        container.leadingAnchor.constraint(equalTo: view.trailingAnchor, constant: 4)
                    ])
                }
            }
            return view
        }

        static func endpointImage(isStart: Bool) -> UIImage {
            let size = CGSize(width: 28, height: 28)
            let fill: UIColor = isStart ? .systemGreen : .systemRed
            let symbolName = isStart ? "mappin" : "flag.fill"
            let symbolConfig = UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)
            let symbol = UIImage(systemName: symbolName, withConfiguration: symbolConfig)?
                .withTintColor(.white, renderingMode: .alwaysOriginal)
            return UIGraphicsImageRenderer(size: size).image { ctx in
                UIColor.white.setFill()
                ctx.cgContext.fillEllipse(in: CGRect(x: 1, y: 1, width: 26, height: 26))
                fill.setFill()
                ctx.cgContext.fillEllipse(in: CGRect(x: 3, y: 3, width: 22, height: 22))
                if let symbol {
                    let s = symbol.size
                    symbol.draw(at: CGPoint(x: (size.width - s.width) / 2, y: (size.height - s.height) / 2))
                } else {
                    UIColor.white.setFill()
                    ctx.cgContext.fillEllipse(in: CGRect(x: 10, y: 10, width: 8, height: 8))
                }
            }
        }

    }
}

// MARK: - Legend & RouteMapView

/// Small overlay legend for the speed gradient (0 → max in the user's unit).
struct RouteSpeedLegend: View {
    var maxSpeedKmh: Double
    var isImperial: Bool

    var body: some View {
        let maxDisplay = isImperial ? maxSpeedKmh * 0.621371 : maxSpeedKmh
        let unitLabel = isImperial ? "mph" : "km/h"
        return VStack(alignment: .leading, spacing: 5) {
            Text("SPEED")
                .font(CSTheme.textFont(size: 9, weight: .bold))
                .foregroundColor(.white.opacity(0.85))
            HStack(spacing: 6) {
                Text("0")
                    .font(CSTheme.textFont(size: 9, weight: .semibold))
                    .foregroundColor(.white)
                    .monospacedDigit()
                LinearGradient(
                    stops: RouteSpeedColor.stops.map { .init(color: Color(uiColor: $0.color), location: CGFloat($0.position)) },
                    startPoint: .leading, endPoint: .trailing
                )
                .frame(width: 108, height: 6)
                .cornerRadius(3)
                .clipped()
                Text(String(format: "%.0f %@", maxDisplay, unitLabel))
                    .font(CSTheme.textFont(size: 9, weight: .semibold))
                    .foregroundColor(.white)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.55))
        .cornerRadius(8)
    }
}

/// SwiftUI trip map: renders a `TripRecord`'s route as a speed-gradient polyline
/// with start/end pins, a speed legend, and an empty state when no GPS was recorded.
struct RouteMapView: View {
    @Environment(\.carobdThemeStamp) private var themeStamp
    let coordinates: [CLLocationCoordinate2D]
    let startTitle: String
    let endTitle: String
    let speedsKmh: [Double]
    let maxSpeedKmh: Double
    let isImperial: Bool

    init(
        coordinates: [CLLocationCoordinate2D],
        startTitle: String = "Start",
        endTitle: String = "End",
        speedsKmh: [Double] = [],
        maxSpeedKmh: Double = 0,
        isImperial: Bool = false
    ) {
        self.coordinates = coordinates
        self.startTitle = startTitle
        self.endTitle = endTitle
        self.speedsKmh = speedsKmh
        self.maxSpeedKmh = maxSpeedKmh
        self.isImperial = isImperial
    }

    init(trip: TripRecord, isImperial: Bool = false, startAddress: String? = nil, endAddress: String? = nil) {
        let coords = trip.routePoints.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        let speeds = trip.routePoints.map { $0.speedKmh }
        self.coordinates = coords
        self.speedsKmh = speeds
        self.maxSpeedKmh = trip.maxSpeedKmh > 0 ? trip.maxSpeedKmh : (speeds.max() ?? 0)
        self.startTitle = startAddress ?? "Start"
        self.endTitle = endAddress ?? "End"
        self.isImperial = isImperial
    }

    var body: some View {
        if coordinates.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "map")
                    .font(CSTheme.textFont(size: 40, weight: .light))
                    .foregroundColor(CSTheme.textSecondary.opacity(0.6))
                Text("No GPS route was recorded for this trip.")
                    .font(CSTheme.textFont(size: 13, weight: .medium))
                    .foregroundColor(CSTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: .black).opacity(0.12))
        } else {
            RouteMapUIView(
                coordinates: coordinates,
                startTitle: startTitle,
                endTitle: endTitle,
                speedsKmh: speedsKmh,
                maxSpeedKmh: maxSpeedKmh,
                isLight: themeStamp >= 100
            )
            .overlay(alignment: .bottomLeading) {
                if !speedsKmh.isEmpty && maxSpeedKmh > 0 {
                    RouteSpeedLegend(maxSpeedKmh: maxSpeedKmh, isImperial: isImperial)
                        .padding(10)
                }
            }
        }
    }
}
