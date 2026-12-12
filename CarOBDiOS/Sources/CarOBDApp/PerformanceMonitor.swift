import SwiftUI
import Combine

/// Tracks how many times specific views re-render per second.
/// Used for the Performance HUD to verify optimization effectiveness.
@MainActor
public final class PerformanceMonitor: ObservableObject {
    public static let shared = PerformanceMonitor()
    
    @Published public private(set) var rootBodyPassesPerSecond: Double = 0
    @Published public private(set) var dashboardBodyPassesPerSecond: Double = 0
    @Published public private(set) var fps: Int = 0
    @Published public private(set) var ramMB: Double = 0
    @Published public private(set) var thermalState: ProcessInfo.ThermalState = .nominal
    
    private var rootCount = 0
    private var dashCount = 0
    private var lastStatsResetAt = Date()
    private var displayLink: CADisplayLink?
    private var lastFrameTimestamp: TimeInterval = 0
    private var frameCount = 0
    private var cancellables = Set<AnyCancellable>()

    private init() {
        startDisplayLink()
        observeThermalState()
    }
    
    public func onRootBody() { rootCount += 1 }
    public func onDashboardBody() { dashCount += 1 }
    
    private func observeThermalState() {
        thermalState = ProcessInfo.processInfo.thermalState
        NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)
            .sink { [weak self] _ in
                Task { @MainActor in
                    self?.thermalState = ProcessInfo.processInfo.thermalState
                }
            }
            .store(in: &cancellables)
    }
    
    public func updateStats() {
        let now = Date()
        let interval = now.timeIntervalSince(lastStatsResetAt)
        guard interval >= 1.0 else { return }
        
        rootBodyPassesPerSecond = Double(rootCount) / interval
        dashboardBodyPassesPerSecond = Double(dashCount) / interval
        
        rootCount = 0
        dashCount = 0
        lastStatsResetAt = now
        
        // RAM
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
        let kerr: kern_return_t = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        if kerr == KERN_SUCCESS {
            ramMB = Double(info.resident_size) / 1024.0 / 1024.0
        }
    }
    
    private func startDisplayLink() {
        displayLink = CADisplayLink(target: self, selector: #selector(frameCallback))
        displayLink?.add(to: .main, forMode: .common)
    }
    
    @objc private func frameCallback(link: CADisplayLink) {
        frameCount += 1
        let elapsed = link.timestamp - lastFrameTimestamp
        if elapsed >= 1.0 {
            fps = frameCount
            frameCount = 0
            lastFrameTimestamp = link.timestamp
            updateStats()
        }
    }
}
