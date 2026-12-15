import Foundation
import Combine
import UserNotifications

@MainActor
final class StayAwakeController: ObservableObject {
    static let appVersion = "1.0.0"

    @Published private(set) var active = false
    @Published var mode: AwakeMode = .systemOnly
    @Published private(set) var startedAt: Date?
    @Published private(set) var expiresAt: Date?
    @Published private(set) var remainingSeconds: Int?
    @Published private(set) var reason: String?
    @Published private(set) var lastEvent: String?
    @Published private(set) var power: PowerSnapshot
    @Published private(set) var thermal: ThermalLevel
    @Published var healthConfig: HealthConfig

    var onStateChange: (() -> Void)?

    private let assertionManager = PowerAssertionManager()
    private var ticker: Timer?
    private var socketServer: SocketServer?
    private var tickCount = 0

    let homeDirectoryURL: URL
    var socketPath: String {
        homeDirectoryURL.appendingPathComponent("control.sock").path
    }
    var stateFileURL: URL {
        homeDirectoryURL.appendingPathComponent("state.json")
    }

    private enum DefaultsKey {
        static let mode = "stayAwake.mode"
        static let lowBatteryGuard = "stayAwake.lowBatteryGuardEnabled"
        static let minBattery = "stayAwake.minBatteryPercent"
        static let acOnly = "stayAwake.acPowerOnly"
        static let thermalGuard = "stayAwake.thermalGuardEnabled"
    }

    init() {
        if let customHome = ProcessInfo.processInfo.environment["STAY_AWAKE_HOME"], !customHome.isEmpty {
            self.homeDirectoryURL = URL(fileURLWithPath: customHome, isDirectory: true)
        } else {
            self.homeDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(".stay-awake", isDirectory: true)
        }

        self.power = HealthMonitor.currentPower()
        self.thermal = HealthMonitor.currentThermal()

        let defaults = UserDefaults.standard
        if let savedMode = defaults.string(forKey: DefaultsKey.mode),
           let parsedMode = AwakeMode(rawValue: savedMode) {
            self.mode = parsedMode
        }

        var config = HealthConfig()
        if defaults.object(forKey: DefaultsKey.lowBatteryGuard) != nil {
            config.lowBatteryGuardEnabled = defaults.bool(forKey: DefaultsKey.lowBatteryGuard)
        }
        if defaults.object(forKey: DefaultsKey.minBattery) != nil {
            let val = defaults.integer(forKey: DefaultsKey.minBattery)
            config.minBatteryPercent = max(5, min(80, val))
        }
        if defaults.object(forKey: DefaultsKey.acOnly) != nil {
            config.acPowerOnly = defaults.bool(forKey: DefaultsKey.acOnly)
        }
        if defaults.object(forKey: DefaultsKey.thermalGuard) != nil {
            config.thermalGuardEnabled = defaults.bool(forKey: DefaultsKey.thermalGuard)
        }
        self.healthConfig = config

        try? FileManager.default.createDirectory(at: homeDirectoryURL, withIntermediateDirectories: true)
        setupNotificationsIfBundled()
        startSocketServer()
        startTicker()
        persistState()
    }

    func shutdown() {
        ticker?.invalidate()
        ticker = nil
        assertionManager.release()
        active = false
        socketServer?.stop()
        persistState()
    }

    // MARK: - Public Controls

    @discardableResult
    func enable(
        durationMinutes: Int? = nil,
        untilTime: String? = nil,
        mode: AwakeMode? = nil,
        reason: String? = nil
    ) -> ControlResponse {
        refreshHealthSnapshots()

        let targetMode = mode ?? self.mode
        if let violation = healthGuardViolation() {
            lastEvent = violation
            persistState()
            onStateChange?()
            return ControlResponse(ok: false, message: violation, status: currentStatus())
        }

        var targetExpiry: Date?
        if let untilStr = untilTime, !untilStr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let parsedDate = parseUntilTime(untilStr) else {
                return ControlResponse(
                    ok: false,
                    message: "Invalid untilTime '\(untilStr)'. Expected 24h format HH:MM (e.g. 23:30).",
                    status: currentStatus()
                )
            }
            targetExpiry = parsedDate
        } else if let mins = durationMinutes, mins > 0 {
            targetExpiry = Date().addingTimeInterval(TimeInterval(mins * 60))
        }

        let awakeReason = reason?.isEmpty == false ? reason! : "Stay Awake (Remote & Scheduled Keep-Awake)"
        guard assertionManager.activate(mode: targetMode, reason: awakeReason) else {
            return ControlResponse(
                ok: false,
                message: "Failed to create macOS IOKit power assertion.",
                status: currentStatus()
            )
        }

        self.mode = targetMode
        savePreferences()

        self.active = true
        self.startedAt = Date()
        self.expiresAt = targetExpiry
        self.reason = awakeReason
        self.remainingSeconds = targetExpiry.map { max(0, Int($0.timeIntervalSinceNow.rounded(.up))) }
        self.lastEvent = targetExpiry == nil
            ? "Enabled indefinitely (\(targetMode.shortLabel))"
            : "Enabled until \(formatClockTime(targetExpiry!)) (\(targetMode.shortLabel))"

        persistState()
        onStateChange?()

        return ControlResponse(ok: true, message: lastEvent, status: currentStatus())
    }

    @discardableResult
    func disable(eventReason: String = "Turned off manually") -> ControlResponse {
        assertionManager.release()
        active = false
        startedAt = nil
        expiresAt = nil
        remainingSeconds = nil
        reason = nil
        lastEvent = eventReason
        persistState()
        onStateChange?()
        return ControlResponse(ok: true, message: eventReason, status: currentStatus())
    }

    @discardableResult
    func extend(durationMinutes: Int) -> ControlResponse {
        guard durationMinutes > 0 else {
            return ControlResponse(ok: false, message: "durationMinutes must be > 0", status: currentStatus())
        }
        if !active {
            return enable(durationMinutes: durationMinutes, mode: mode, reason: "Stay Awake (Extended)")
        }
        let base = expiresAt ?? Date()
        let nextExpiry = base.addingTimeInterval(TimeInterval(durationMinutes * 60))
        expiresAt = nextExpiry
        remainingSeconds = max(0, Int(nextExpiry.timeIntervalSinceNow.rounded(.up)))
        lastEvent = "Extended by \(durationMinutes)m (until \(formatClockTime(nextExpiry)))"
        persistState()
        onStateChange?()
        return ControlResponse(ok: true, message: lastEvent, status: currentStatus())
    }

    @discardableResult
    func sleepDisplayNow() -> ControlResponse {
        let ok = assertionManager.sleepDisplayNow()
        let msg = ok ? "Display put to sleep (system assertion unchanged)." : "Failed to sleep display."
        lastEvent = msg
        persistState()
        onStateChange?()
        return ControlResponse(ok: ok, message: msg, status: currentStatus())
    }

    func updateMode(_ newMode: AwakeMode) {
        mode = newMode
        savePreferences()
        if active {
            _ = assertionManager.activate(mode: newMode, reason: reason ?? "Stay Awake")
            lastEvent = "Switched mode to \(newMode.shortLabel)"
        }
        persistState()
        onStateChange?()
    }

    func updateHealthConfig(_ newConfig: HealthConfig) {
        var sanitized = newConfig
        sanitized.minBatteryPercent = max(5, min(80, newConfig.minBatteryPercent))
        healthConfig = sanitized
        savePreferences()
        evaluateHealthGuards()
        persistState()
        onStateChange?()
    }

    func currentStatus() -> StayAwakeStatus {
        StayAwakeStatus(
            active: active,
            mode: mode,
            startedAt: startedAt,
            expiresAt: expiresAt,
            remainingSeconds: remainingSeconds,
            reason: reason,
            lastEvent: lastEvent,
            power: power,
            thermal: thermal,
            healthConfig: healthConfig,
            assertionActive: assertionManager.isHoldingAssertion,
            appVersion: Self.appVersion
        )
    }

    // MARK: - Formatting

    func menuBarTitle() -> String {
        guard active else { return "" }
        guard let rem = remainingSeconds else { return " ∞" }
        return " " + Self.formatCompactDuration(rem)
    }

    static func formatCompactDuration(_ totalSeconds: Int) -> String {
        let clamped = max(0, totalSeconds)
        let h = clamped / 3600
        let m = (clamped % 3600) / 60
        let s = clamped % 60
        if h > 0 {
            return String(format: "%dh%02dm", h, m)
        } else if m > 0 {
            return String(format: "%dm%02ds", m, s)
        } else {
            return "\(s)s"
        }
    }

    static func formatHMS(_ totalSeconds: Int) -> String {
        let clamped = max(0, totalSeconds)
        let h = clamped / 3600
        let m = (clamped % 3600) / 60
        let s = clamped % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }

    // MARK: - Internals

    private func startTicker() {
        ticker = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.onTick()
            }
        }
        if let ticker {
            RunLoop.main.add(ticker, forMode: .common)
        }
    }

    private func onTick() {
        tickCount += 1

        if tickCount % 5 == 0 || active {
            refreshHealthSnapshots()
        }

        if active {
            if let exp = expiresAt {
                let rem = Int(exp.timeIntervalSinceNow.rounded(.up))
                if rem <= 0 {
                    _ = disable(eventReason: "Timer expired automatically")
                    sendNotification(title: "Stay Awake Ended", body: "Scheduled timer expired. Normal macOS sleep resumed.")
                    return
                }
                remainingSeconds = rem
            }

            evaluateHealthGuards()
            if tickCount % 5 == 0 {
                persistState()
            }
            onStateChange?()
        } else if tickCount % 15 == 0 {
            persistState()
        }
    }

    private func refreshHealthSnapshots() {
        power = HealthMonitor.currentPower()
        thermal = HealthMonitor.currentThermal()
    }

    private func evaluateHealthGuards() {
        guard active else { return }
        if let violation = healthGuardViolation() {
            _ = disable(eventReason: violation)
            sendNotification(title: "Stay Awake Auto-Stopped", body: violation)
        }
    }

    private func healthGuardViolation() -> String? {
        if healthConfig.acPowerOnly && !power.onACPower {
            return "AC Power Only guard triggered (Mac unplugged)."
        }
        if healthConfig.lowBatteryGuardEnabled && power.hasBattery && !power.onACPower,
           let pct = power.batteryPercent, pct <= healthConfig.minBatteryPercent {
            return "Low Battery Guard triggered (battery \(pct)% ≤ \(healthConfig.minBatteryPercent)%)."
        }
        if healthConfig.thermalGuardEnabled && thermal == .critical {
            return "Thermal Guard triggered (system temperature is Critical)."
        }
        return nil
    }

    private func startSocketServer() {
        let server = SocketServer(socketPath: socketPath) { [weak self] req in
            await MainActor.run {
                guard let self else {
                    return ControlResponse(ok: false, message: "Controller unavailable", status: nil)
                }
                return self.handleControlRequest(req)
            }
        }
        server.start()
        self.socketServer = server
    }

    private func handleControlRequest(_ req: ControlRequest) -> ControlResponse {
        switch req.action.lowercased() {
        case "ping":
            return ControlResponse(ok: true, message: "pong", status: currentStatus())
        case "status":
            refreshHealthSnapshots()
            return ControlResponse(ok: true, message: nil, status: currentStatus())
        case "enable":
            return enable(
                durationMinutes: req.durationMinutes,
                untilTime: req.untilTime,
                mode: req.mode,
                reason: req.reason
            )
        case "disable":
            return disable(eventReason: req.reason ?? "Disabled via MCP")
        case "extend":
            return extend(durationMinutes: req.durationMinutes ?? 60)
        case "sleep_display":
            return sleepDisplayNow()
        case "set_config":
            if let newMode = req.mode {
                updateMode(newMode)
            }
            var cfg = healthConfig
            if let v = req.lowBatteryGuardEnabled { cfg.lowBatteryGuardEnabled = v }
            if let v = req.minBatteryPercent { cfg.minBatteryPercent = v }
            if let v = req.acPowerOnly { cfg.acPowerOnly = v }
            if let v = req.thermalGuardEnabled { cfg.thermalGuardEnabled = v }
            updateHealthConfig(cfg)
            return ControlResponse(ok: true, message: "Configuration updated", status: currentStatus())
        default:
            return ControlResponse(ok: false, message: "Unknown action '\(req.action)'", status: currentStatus())
        }
    }

    private func parseUntilTime(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ":")
        guard parts.count == 2,
              let hour = Int(parts[0]),
              let minute = Int(parts[1]),
              (0...23).contains(hour),
              (0...59).contains(minute) else {
            return nil
        }

        let cal = Calendar.current
        let now = Date()
        var comps = cal.dateComponents([.year, .month, .day], from: now)
        comps.hour = hour
        comps.minute = minute
        comps.second = 0

        guard var target = cal.date(from: comps) else { return nil }
        if target <= now {
            target = cal.date(byAdding: .day, value: 1, to: target) ?? target.addingTimeInterval(86400)
        }
        return target
    }

    private func formatClockTime(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        return fmt.string(from: date)
    }

    private func savePreferences() {
        let defaults = UserDefaults.standard
        defaults.set(mode.rawValue, forKey: DefaultsKey.mode)
        defaults.set(healthConfig.lowBatteryGuardEnabled, forKey: DefaultsKey.lowBatteryGuard)
        defaults.set(healthConfig.minBatteryPercent, forKey: DefaultsKey.minBattery)
        defaults.set(healthConfig.acPowerOnly, forKey: DefaultsKey.acOnly)
        defaults.set(healthConfig.thermalGuardEnabled, forKey: DefaultsKey.thermalGuard)
    }

    private func persistState() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(currentStatus()) {
            try? data.write(to: stateFileURL, options: .atomic)
        }
    }

    private nonisolated func setupNotificationsIfBundled() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func sendNotification(title: String, body: String) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }
}
