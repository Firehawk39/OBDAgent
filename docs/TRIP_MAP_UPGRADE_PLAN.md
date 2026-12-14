# Trip Map & Detail View Upgrade Plan (Handoff for `qwen3.8:27b`)

## 1. Objective
Upgrade `RouteMapView` and `TripDetailView` so saved trips render a dark/muted Apple Maps route with:
1. A **speed-colored route polyline** (green → yellow → orange → red) + bottom-right speed legend pill (`0` → `maxSpeed`).
2. Distinct **Start** and **Finish** map markers.
3. A **Start Location / Finish Location** timeline card below the map showing street address + `lat, lon` coordinates (`%.5f, %.5f`).
4. A **2-column trip stat grid** (Duration, Avg Speed, Max Speed, Max RPM, Harsh Brakes, Rapid Accels, Stops, Elevation Gain) above the existing Consumption and OBD Data cards.
5. An explicit **empty-map fallback** when `trip.routePoints.isEmpty` (explaining that GPS Tracking must be enabled in Settings before/during a drive).

---

## 2. Hard Constraints (Must Follow)
- **Minimum OS:** **iOS 15.0+** / Swift 5.9. **Do NOT use iOS 16/17-only SwiftUI MapKit APIs** (`Map { MapPolyline(...) }`, `MapContentBuilder`, etc.). Use `UIViewRepresentable` wrapping `MKMapView`.
- **Module separation:** Keep `CarOBDCore` free of `SwiftUI`, `UIKit`, and `MapKit`. All UI/MapKit changes belong in `CarOBDiOS/Sources/CarOBDApp/`.
- **iPhone SE 1st Gen (`iPhone8,4`, `320x568` pt) & CarBridge (`1190x413` pt) performance rules:**
  - Use `.csCard()` from `AppTheme.swift` (it automatically disables shadows when `CSTheme.isLegacyDevice` is true). **Do NOT add new `.shadow(...)` modifiers.**
  - **Dynamic Accent Color Rule:** **Never hardcode `#FFB300` / `.orange` / `.yellow`.** All UI icons, stat badges, timeline accents, and the moving route arrow MUST follow the user's selected app accent color:
    - In SwiftUI (`TripDetailView`): read `@Environment(\.carobdThemeStamp) private var themeStamp` and use `csAccentColor(for: themeStamp)` (or `CSTheme.amber`, defined in `AppTheme.swift`).
    - In UIKit (`RouteMapView` / `MKAnnotationView` arrow tint): use `(AccentColorPreset(rawValue: CSTheme.accentIndex) ?? .amberGold).uiColor` (from `AppTheme.swift` lines 66–79).
    - *(Note: the route polyline itself still uses the semantic speed heatmap `green -> yellow -> orange -> red` so speed zones stay readable regardless of accent theme.)*
  - **Hyundai Sans Font Rule:** **Never use `.font(.system(...))`, `.caption`, `.headline`, etc.** Every text element in `TripDetailView` must use `CSTheme.headFont(size:weight:)` (headings/hero numbers) or `CSTheme.textFont(size:weight:)` (labels/coordinates/subtitles) from `AppTheme.swift` so it renders in `HyundaiSansHeadOffice` / `HyundaiSansTextOffice`.
  - **Single-overlay rule:** Do NOT add hundreds of separate `MKPolyline` overlays (slow on A9). Add **one** `MKPolyline` and draw per-segment speed colors inside **one** custom `MKOverlayRenderer`.
  - **Idempotent `updateUIView`:** Guard `RouteMapView.updateUIView` so switching OBD chart channels (`selectedChannel`) in `TripDetailView` does **not** remove/re-add overlays and annotations.

---

## 3. Existing Code & Data Models (Verified)
- `TripRoutePoint` (`CarOBDiOS/Sources/CarOBDCore/Protocol/TripLogbookStore.swift`):
  ```swift
  public struct TripRoutePoint: Codable, Sendable, Equatable {
      public let latitude: Double
      public let longitude: Double
      public let speedKmh: Double
      public let altitudeMeters: Double?
      public let timestamp: Date
  }
  ```
  `speedKmh` is **already recorded per waypoint**—no `CarOBDCore` model migration is needed.
- `TripRecord` (`TripLogbookStore.swift`): already has `startTime`, `endTime`, `startPlace`, `endPlace`, `distanceKm`, `maxSpeedKmh`, `avgSpeedKmh`, `drivingSeconds`, `idleSeconds`, `stopsCount`, `fuelUsedLiters`, `fuelCost`, `maxRPM`, `elevationGainMeters`, `harshBrakingCount`, `rapidAccelCount`, `routePoints`, `telemetryPoints`.
- `RouteMapView` (`CarOBDiOS/Sources/CarOBDApp/GPSRouteManager.swift`, lines 102–156): currently takes `coordinates: [CLLocationCoordinate2D]` and draws a single `.systemBlue` `MKPolyline`.
- `GPSRouteManager.reverseGeocode(_:)` (`GPSRouteManager.swift`, lines 90–100): currently returns `[p.subLocality, p.locality]`.
- `TripDetailView` (`CarOBDiOS/Sources/CarOBDApp/MainTabsView.swift`, lines 121–260): currently renders `RouteMapView` only if `!trip.routePoints.isEmpty`, followed by the 3-column Waypoints/Precision/Detection strip, Consumption card, and `obdDataCard`.

---

## 4. Exact Implementation Steps

### Step 1: Improve Street-Level Reverse Geocoding
**File:** `CarOBDiOS/Sources/CarOBDApp/GPSRouteManager.swift` (`reverseGeocode`, lines 90–99)
- Format placemark as street + city when available:
  - Combine `[p.thoroughfare, p.subThoroughfare].compactMap { $0 }` into street (or `p.name` if thoroughfare is nil), then append `p.locality` / `p.subLocality`.
  - Example output: `"Via di Città 24, Siena"` instead of only `"Siena"`.

### Step 2: Upgrade `RouteMapView` to Dark Map + Speed-Gradient Renderer
**File:** `CarOBDiOS/Sources/CarOBDApp/GPSRouteManager.swift` (lines 102–156)

1. **Update `RouteMapView` inputs:**
   - Replace `let coordinates: [CLLocationCoordinate2D]` with `let routePoints: [TripRoutePoint]` (or keep `coordinates` + add `speedsKmh: [Double]`, `maxSpeedKmh: Double`). Using `routePoints: [TripRoutePoint]` is cleanest since `TripDetailView` already has `trip.routePoints`.
   - Check if any other file calls `RouteMapView` (verify `DiagnosticsAndToolsViews.swift` line 799—if `DataRecordingView` passes `[CLLocationCoordinate2D]`, either provide a convenience `init(coordinates:startTitle:endTitle:)` or pass `TripRoutePoint`s).
2. **Dark/Muted Map Styling in `makeUIView`:**
   - Set `map.mapType = .mutedStandard`
   - Set `map.overrideUserInterfaceStyle = CSTheme.isLight ? .light : .dark`
   - Set `map.showsCompass = false`, `map.showsScale = false`
3. **Single-Overlay `SpeedGradientPolylineRenderer: MKOverlayRenderer`:**
   - Subclass `MKOverlayRenderer` storing `points: [MKMapPoint]`, `speedsKmh: [Double]`, and `maxSpeedKmh: Double`.
   - In `draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext)`:
     - Early return if `points.count < 2`.
     - Compute `lineWidth = MKRoadWidthAtZoomScale(zoomScale) * 1.4` (clamped sensibly, or `max(4.0 / zoomScale, ...)` so it stays crisp at all zoom levels).
     - Set `context.setLineCap(.round)`, `context.setLineJoin(.round)`, `context.setLineWidth(lineWidth)`.
     - Loop `i` from `0..<(points.count - 1)`:
       - Convert `points[i]` and `points[i+1]` with `point(for:)`.
       - Compute `avgSpeed = (speedsKmh[i] + speedsKmh[i+1]) * 0.5`.
       - Normalize `t = min(1.0, max(0.0, avgSpeed / max(10.0, maxSpeedKmh)))`.
       - Interpolate `UIColor` along `green (0.0) -> yellow (0.45) -> orange (0.75) -> red (1.0)`.
       - `context.setStrokeColor(color.cgColor)`, `context.move(to: p0)`, `context.addLine(to: p1)`, `context.strokePath()`.
4. **Custom Start & Finish Annotations:**
   - Add a small `TripEndpointAnnotation: NSObject, MKAnnotation` with `isStart: Bool`, `coordinate`, `title`.
   - In `MKMapViewDelegate.mapView(_:viewFor:)`:
     - Return a lightweight `MKAnnotationView` (or `MKMarkerAnnotationView`) with green/white dot for start (`isStart == true`) and red/checkered glyph (`flag.checkered`) for finish (`isStart == false`).
5. **Idempotency Guard in `Coordinator`:**
   - Store `lastPointCount: Int` and `lastFirstCoord: CLLocationCoordinate2D?` in `Coordinator`.
   - Skip `removeOverlays`/`addOverlay`/`setVisibleMapRect` if unchanged.
6. **Point A → Point B Arrow Sweep Animation (Medium-Fast, ~3.0s one-shot):**
   - Add a `TripArrowAnnotation: NSObject, MKAnnotation` (`@objc dynamic var coordinate: CLLocationCoordinate2D`) plus a lightweight `MKAnnotationView` using `UIImage(systemName: "location.north.fill")` tinted with the active app accent `(AccentColorPreset(rawValue: CSTheme.accentIndex) ?? .amberGold).uiColor` and a subtle dark/white contrast ring.
   - In `Coordinator`, run a one-shot `CADisplayLink` when the trip map appears (duration **`3.0` seconds**, ease-in-out progress `t = 0.0...1.0`, or **instant snap** if `UIAccessibility.isReduceMotionEnabled` is true):
     - **Do NOT touch or redraw the `MKPolyline` overlay per frame** — the speed-gradient route stays 100% static.
     - Precompute cumulative normalized arc-lengths `0.0...1.0` across `routePoints` once when setting up the route.
     - On each display-link tick, interpolate `(latitude, longitude)` and compute the segment bearing (`atan2(dLon, dLat)`) to rotate `arrowView.transform = CGAffineTransform(rotationAngle: bearingRadians)` and update `arrowAnnotation.coordinate`.
     - As soon as `t >= 1.0` (arrow reaches Point B), **invalidate and nil out the `CADisplayLink`** so there is **0% CPU/GPU usage** after the 3-second sweep.
     - Also invalidate the `CADisplayLink` in `dismantleUIView` / `Coordinator.deinit` so dismissing `TripDetailView` early never leaks.

### Step 3: Upgrade `TripDetailView` UI
**File:** `CarOBDiOS/Sources/CarOBDApp/MainTabsView.swift` (`TripDetailView`, lines 121–260)

1. **Inject `@EnvironmentObject var vm: OBDViewModel`** (ensure `TripsTabView` passes `.environmentObject(vm)` if needed—`.sheet` inherits `EnvironmentObject` from `TripsTabView`, verify in `MainTabsView.swift`).
2. **Top Hero Header:**
   - Large bold distance (`String(format: "%.1f %@", convertedDistance, distanceUnit)`).
   - Subtitle: `vm.selectedPack.replacingOccurrences(of: "_", with: " ")` (or vehicle name).
   - Date/time range: `Nov 2, 2026 at 1:33 PM – 2:07 PM` using `DateFormatter`.
3. **Map Card + Speed Legend Overlay:**
   - When `!trip.routePoints.isEmpty`:
     - `ZStack(alignment: .bottomTrailing)` wrapping `RouteMapView(routePoints: trip.routePoints, startTitle: trip.startPlace, endTitle: trip.endPlace)` (`.frame(height: 220)`).
     - Bottom-right speed legend capsule (`0` — `[green→yellow→red LinearGradient bar]` — `\(Int(maxSpeedDisplay)) \(speedUnit)`), `.padding(8)`.
   - When `trip.routePoints.isEmpty`:
     - Compact `.csCard()` banner: `"No GPS route recorded for this trip. Enable GPS Tracking in Settings to map Start/Finish & speed."`
4. **Start & Finish Location Timeline Card (`.csCard()`):**
   - Two rows connected by a thin vertical line (`Rectangle().fill(CSTheme.border).frame(width: 1.5, height: 22)`):
     - Row 1 (`circle` icon): `"Start Location"`, `trip.startPlace`, and if `let first = trip.routePoints.first`, `String(format: "%.5f, %.5f", first.latitude, first.longitude)` in secondary monospaced font.
     - Row 2 (`flag.checkered` icon): `"Finish Location"`, `trip.endPlace`, and if `let last = trip.routePoints.last`, `String(format: "%.5f, %.5f", last.latitude, last.longitude)`.
5. **2-Column Stat Grid (`LazyVGrid` with 2 flexible columns, each tile `.csCard()`):**
   - `Duration` (`formatDuration(trip.drivingSeconds)`)
   - `Avg Speed` (`trip.avgSpeedKmh`, unit-converted)
   - `Max Speed` (`trip.maxSpeedKmh`, unit-converted)
   - `Max RPM` (`String(format: "%.0f rpm", trip.maxRPM)`)
   - `Harsh Brakes` (`"\(trip.harshBrakingCount)"`)
   - `Rapid Accels` (`"\(trip.rapidAccelCount)"`)
   - `Stops` (`"\(trip.stopsCount)"`)
   - `Elevation Gain` (`String(format: "%.0f m", trip.elevationGainMeters)`)
6. **Keep Existing Cards Below:**
   - Keep the existing `Consumption` card and `obdDataCard`.
7. **Responsive Landscape / iPad / CarBridge Widescreen Layout (`isWide`):**
   - Wrap `TripDetailView` body in `GeometryReader { geo in let isWide = geo.size.width > geo.size.height ... }`.
   - When **`!isWide`** (portrait iPhone SE / iPhone): keep the single-column `ScrollView` layout (Hero → Map `220pt` → Start/Finish card → 2-col stat grid → Consumption → OBD Data).
   - When **`isWide`** (iPad, landscape iPhone, or CarBridge `1190x413`): switch to an `HStack(alignment: .top, spacing: 14)` split layout:
     - **Left Pane (~52% width):** Full-height `RouteMapView` (`frame(maxHeight: .infinity)`, min height `280pt`) with the speed legend pill (`0 — maxSpeed`) in the bottom-right corner and the Point A → Point B animated arrow.
     - **Right Pane (~48% width):** Independent `ScrollView` containing the Hero header (`distance`, vehicle, date/time), Start/Finish Location timeline card, 2-column stat grid, Consumption card, and `obdDataCard`.
   - This prevents the map from pushing stats off-screen on wide/short viewports like `1190x413` CarBridge and makes full use of iPad landscape space.

---

### Step 4: Fix All Remaining Non-Hyundai-Sans Fonts
Replace all 15 remaining system font calls in `CarOBDiOS/Sources/CarOBDApp/` so **every** element uses `CSTheme.headFont(...)` / `CSTheme.textFont(...)`:

1. **`CarOBDiOS/Sources/CarOBDApp/ConnectionStageView.swift`:**
   - Line 62: `.font(.system(size: compact ? 10 : 12, weight: .bold))` → `.font(CSTheme.textFont(size: compact ? 10 : 12, weight: .bold))`
   - Line 73: `.font(.system(size: compact ? 10 : 12, weight: .bold))` → `.font(CSTheme.textFont(size: compact ? 10 : 12, weight: .bold))`
2. **`CarOBDiOS/Sources/CarOBDApp/DashboardCanvasAndThemes.swift`:**
   - Lines 213, 249, 255, 385: `.font(.caption.weight(.semibold))` → `.font(CSTheme.textFont(size: 12, weight: .semibold))`
   - Line 262: `.font(.caption.weight(.bold))` → `.font(CSTheme.textFont(size: 12, weight: .bold))`
   - Lines 272, 409, 422: `.font(.caption2)` → `.font(CSTheme.textFont(size: 11, weight: .regular))`
   - Line 405: `.font(.title3.bold())` → `.font(CSTheme.headFont(size: 20, weight: .bold))`
   - Lines 433, 451: `.font(.subheadline.bold())` → `.font(CSTheme.textFont(size: 15, weight: .bold))`
   - Lines 576, 605: `.font(.caption)` → `.font(CSTheme.textFont(size: 12, weight: .regular))`

---

## 5. Verification Checklist for `qwen3.8:27b`
1. Check all call sites of `RouteMapView` across `CarOBDiOS/Sources/CarOBDApp/` (specifically `MainTabsView.swift` and `DiagnosticsAndToolsViews.swift`) so no signature mismatch breaks compilation.
2. Verify zero iOS 16+ / SwiftUI 5 MapKit APIs are used (must compile with `iOS 15.0` deployment target in `CarOBDiOS/project.yml`).
3. Verify zero unguarded `.shadow(...)` calls were added (use `.csCard()`).
4. Run `swift test` in `CarOBDiOS/` (if on macOS/Linux) and trigger Codemagic build for `OBDAgent` to verify iOS compilation.
