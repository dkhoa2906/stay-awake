import Foundation
import IOKit.ps

enum HealthMonitor {
    static func currentPower() -> PowerSnapshot {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
              !sources.isEmpty else {
            return PowerSnapshot(hasBattery: false, batteryPercent: nil, onACPower: true, isCharging: false)
        }

        var hasBattery = false
        var batteryPercent: Int?
        var onACPower = false
        var isCharging = false

        for source in sources {
            guard let desc = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }

            if let powerState = desc[kIOPSPowerSourceStateKey as String] as? String,
               powerState == (kIOPSACPowerValue as String) {
                onACPower = true
            }

            let sourceType = desc[kIOPSTypeKey as String] as? String
            if sourceType == (kIOPSInternalBatteryType as String) || desc[kIOPSCurrentCapacityKey as String] != nil {
                hasBattery = true
                if let current = desc[kIOPSCurrentCapacityKey as String] as? Int,
                   let maxCap = desc[kIOPSMaxCapacityKey as String] as? Int,
                   maxCap > 0 {
                    batteryPercent = Int((Double(current) / Double(maxCap) * 100.0).rounded())
                } else if let current = desc[kIOPSCurrentCapacityKey as String] as? Int {
                    batteryPercent = current
                }
                if let charging = desc[kIOPSIsChargingKey as String] as? Bool {
                    isCharging = charging
                }
            }
        }

        if !hasBattery {
            onACPower = true
        }

        return PowerSnapshot(
            hasBattery: hasBattery,
            batteryPercent: batteryPercent,
            onACPower: onACPower,
            isCharging: isCharging
        )
    }

    static func currentThermal() -> ThermalLevel {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return .nominal
        case .fair: return .fair
        case .serious: return .serious
        case .critical: return .critical
        @unknown default: return .nominal
        }
    }
}
