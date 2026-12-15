import Foundation

enum AwakeMode: String, Codable, CaseIterable, Sendable {
    /// Prevents system idle sleep while allowing the display to sleep (recommended for hardware longevity & remote work).
    case systemOnly = "system_only"
    /// Prevents both system idle sleep and display sleep.
    case systemAndDisplay = "system_and_display"

    var displayName: String {
        switch self {
        case .systemOnly: return "Remote / Healthy (Screen Off)"
        case .systemAndDisplay: return "Keep Screen On"
        }
    }

    var shortLabel: String {
        switch self {
        case .systemOnly: return "System Only"
        case .systemAndDisplay: return "System + Screen"
        }
    }
}

enum ThermalLevel: String, Codable, Sendable {
    case nominal
    case fair
    case serious
    case critical

    var label: String {
        switch self {
        case .nominal: return "Cool (Nominal)"
        case .fair: return "Warm (Fair)"
        case .serious: return "Hot (Serious)"
        case .critical: return "Critical"
        }
    }
}

struct PowerSnapshot: Codable, Sendable, Equatable {
    let hasBattery: Bool
    let batteryPercent: Int?
    let onACPower: Bool
    let isCharging: Bool
}

struct HealthConfig: Codable, Sendable, Equatable {
    var lowBatteryGuardEnabled: Bool = true
    var minBatteryPercent: Int = 20
    var acPowerOnly: Bool = false
    var thermalGuardEnabled: Bool = true
}

struct StayAwakeStatus: Codable, Sendable {
    let active: Bool
    let mode: AwakeMode
    let startedAt: Date?
    let expiresAt: Date?
    let remainingSeconds: Int?
    let reason: String?
    let lastEvent: String?
    let power: PowerSnapshot
    let thermal: ThermalLevel
    let healthConfig: HealthConfig
    let assertionActive: Bool
    let appVersion: String
}

struct ControlRequest: Codable, Sendable {
    let action: String
    let durationMinutes: Int?
    let untilTime: String?
    let mode: AwakeMode?
    let reason: String?
    let lowBatteryGuardEnabled: Bool?
    let minBatteryPercent: Int?
    let acPowerOnly: Bool?
    let thermalGuardEnabled: Bool?
}

struct ControlResponse: Codable, Sendable {
    let ok: Bool
    let message: String?
    let status: StayAwakeStatus?
}
