import AppKit
import IOKit.ps
import Observation

/// One set of system observers for all windows. No polling while idle.
@MainActor @Observable
final class ResourceMonitor {
    static let shared = ResourceMonitor()
    private(set) var policy = ResourcePolicy(memoryBytes: ProcessInfo.processInfo.physicalMemory)
    var mode = ResourceMode(rawValue: UserDefaults.standard.string(forKey: "resourceMode") ?? "") ?? .automatic {
        didSet {
            UserDefaults.standard.set(mode.rawValue, forKey: "resourceMode")
            refresh()
        }
    }
    @ObservationIgnored private var pressure = ResourcePolicy.Pressure.normal
    private let memory = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)

    private init() {
        memory.setEventHandler { [weak self] in
            guard let self else { return }
            let event = self.memory.data
            self.pressure = event.contains(.critical) ? .critical : event.contains(.warning) ? .warning : .normal
            self.refresh(purge: self.pressure != .normal)
        }
        memory.resume()
        for name in [ProcessInfo.thermalStateDidChangeNotification, Notification.Name.NSProcessInfoPowerStateDidChange] {
            _ = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in ResourceMonitor.shared.refresh() }
            }
        }
        if let source = IOPSNotificationCreateRunLoopSource({ _ in
            Task { @MainActor in ResourceMonitor.shared.refresh() }
        }, nil)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
        refresh()
    }

    private func refresh(purge: Bool = false) {
        let process = ProcessInfo.processInfo
        let power = powerSource()
        let next = ResourcePolicy(memoryBytes: process.physicalMemory, mode: mode, onBattery: power.battery,
                                  batteryPercent: power.percent, lowPower: process.isLowPowerModeEnabled,
                                  hot: process.thermalState == .serious || process.thermalState == .critical,
                                  pressure: pressure)
        ImagePipeline.shared.adjustMemory(toMiB: next.artworkMiB, purge: purge)
        if next != policy { policy = next }
    }

    private func powerSource() -> (battery: Bool, percent: Int?) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return (false, nil) }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            let battery = description[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue
            guard let charge = description[kIOPSCurrentCapacityKey] as? Int,
                  let capacity = description[kIOPSMaxCapacityKey] as? Int, capacity > 0 else { return (battery, nil) }
            return (battery, charge * 100 / capacity)
        }
        return (false, nil)
    }
}
