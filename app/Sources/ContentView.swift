import SwiftUI

struct ContentView: View {
    @ObservedObject var controller: StayAwakeController
    let onQuit: () -> Void

    @State private var customMinutesText: String = "90"
    @State private var untilDate: Date = Date().addingTimeInterval(3600 * 2)
    @State private var showCustomTimer = false
    @State private var feedbackMessage: String?

    private let presets: [(label: String, minutes: Int?)] = [
        ("30m", 30),
        ("1h", 60),
        ("2h", 120),
        ("4h", 240),
        ("∞", nil)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerSection

            timerCard

            modeSection

            healthCard

            footerSection
        }
        .padding(14)
        .frame(width: 312)
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(spacing: 10) {
            if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "png"),
               let nsImage = NSImage(contentsOf: iconURL) {
                Image(nsImage: nsImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 34, height: 34)
                    .opacity(controller.active ? 1.0 : 0.78)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Stay Awake")
                    .font(.system(size: 14, weight: .semibold))
                HStack(spacing: 5) {
                    Circle()
                        .fill(controller.active ? Color.accentColor : Color.secondary.opacity(0.45))
                        .frame(width: 6, height: 6)
                    Text(controller.active ? controller.mode.shortLabel : "Idle")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Toggle("", isOn: Binding(
                get: { controller.active },
                set: { newValue in
                    if newValue {
                        let res = controller.enable(durationMinutes: nil, mode: controller.mode, reason: "Menu Bar")
                        feedbackMessage = res.ok ? nil : res.message
                    } else {
                        _ = controller.disable(eventReason: "Menu Bar")
                        feedbackMessage = nil
                    }
                }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()
        }
    }

    // MARK: - Timer Card

    private var timerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if controller.active {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let rem = controller.remainingSeconds {
                            Text(StayAwakeController.formatHMS(rem))
                                .font(.system(size: 24, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                            if let exp = controller.expiresAt {
                                Text("Until \(exp.formatted(date: .omitted, time: .shortened))")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            Text("∞")
                                .font(.system(size: 24, weight: .semibold, design: .rounded))
                            Text("No timer")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer()

                    HStack(spacing: 4) {
                        Button("+15m") {
                            let res = controller.extend(durationMinutes: 15)
                            feedbackMessage = res.ok ? nil : res.message
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("+1h") {
                            let res = controller.extend(durationMinutes: 60)
                            feedbackMessage = res.ok ? nil : res.message
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }

            HStack(spacing: 6) {
                ForEach(presets, id: \.label) { preset in
                    Button {
                        let res = controller.enable(
                            durationMinutes: preset.minutes,
                            mode: controller.mode,
                            reason: "Preset \(preset.label)"
                        )
                        feedbackMessage = res.ok ? nil : res.message
                    } label: {
                        Text(preset.label)
                            .font(.system(size: 11.5, weight: .medium))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(0.06))
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        showCustomTimer.toggle()
                    }
                } label: {
                    Image(systemName: showCustomTimer ? "chevron.up" : "slider.horizontal.3")
                        .font(.system(size: 11))
                        .frame(width: 28, height: 24)
                        .background(Color.primary.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Custom timer")
            }

            if showCustomTimer {
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        TextField("90", text: $customMinutesText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 56)
                            .controlSize(.small)
                        Text("min")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Start") {
                            if let mins = Int(customMinutesText.trimmingCharacters(in: .whitespaces)), mins > 0 {
                                let res = controller.enable(durationMinutes: mins, mode: controller.mode, reason: "Timer \(mins)m")
                                feedbackMessage = res.ok ? nil : res.message
                            } else {
                                feedbackMessage = "Invalid minutes"
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }

                    HStack(spacing: 6) {
                        Text("Until")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        DatePicker("", selection: $untilDate, displayedComponents: .hourAndMinute)
                            .labelsHidden()
                            .controlSize(.small)
                        Spacer()
                        Button("Set") {
                            let fmt = DateFormatter()
                            fmt.dateFormat = "HH:mm"
                            let res = controller.enable(untilTime: fmt.string(from: untilDate), mode: controller.mode, reason: "Until \(fmt.string(from: untilDate))")
                            feedbackMessage = res.ok ? nil : res.message
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(.top, 2)
            }

            if let msg = feedbackMessage {
                Text(msg)
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Mode

    private var modeSection: some View {
        HStack(spacing: 8) {
            Picker("", selection: Binding(
                get: { controller.mode },
                set: { controller.updateMode($0) }
            )) {
                Text("Screen Off").tag(AwakeMode.systemOnly)
                Text("Screen On").tag(AwakeMode.systemAndDisplay)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)

            Button {
                let res = controller.sleepDisplayNow()
                feedbackMessage = res.ok ? nil : res.message
            } label: {
                Image(systemName: "moon.zzz")
                    .font(.system(size: 12))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Sleep display now")
        }
    }

    // MARK: - Health Card

    private var healthCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Health")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                healthTelemetry
            }

            Toggle(isOn: Binding(
                get: { controller.healthConfig.lowBatteryGuardEnabled },
                set: { val in
                    var cfg = controller.healthConfig
                    cfg.lowBatteryGuardEnabled = val
                    controller.updateHealthConfig(cfg)
                }
            )) {
                HStack {
                    Text("Stop below battery")
                        .font(.system(size: 12))
                    Spacer()
                    Picker("", selection: Binding(
                        get: { controller.healthConfig.minBatteryPercent },
                        set: { val in
                            var cfg = controller.healthConfig
                            cfg.minBatteryPercent = val
                            controller.updateHealthConfig(cfg)
                        }
                    )) {
                        Text("15%").tag(15)
                        Text("20%").tag(20)
                        Text("25%").tag(25)
                        Text("30%").tag(30)
                    }
                    .labelsHidden()
                    .frame(width: 64)
                    .controlSize(.small)
                    .disabled(!controller.healthConfig.lowBatteryGuardEnabled)
                }
            }
            .toggleStyle(.checkbox)

            Toggle("AC power only", isOn: Binding(
                get: { controller.healthConfig.acPowerOnly },
                set: { val in
                    var cfg = controller.healthConfig
                    cfg.acPowerOnly = val
                    controller.updateHealthConfig(cfg)
                }
            ))
            .font(.system(size: 12))
            .toggleStyle(.checkbox)

            Toggle("Thermal critical guard", isOn: Binding(
                get: { controller.healthConfig.thermalGuardEnabled },
                set: { val in
                    var cfg = controller.healthConfig
                    cfg.thermalGuardEnabled = val
                    controller.updateHealthConfig(cfg)
                }
            ))
            .font(.system(size: 12))
            .toggleStyle(.checkbox)
        }
        .padding(10)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var healthTelemetry: some View {
        HStack(spacing: 5) {
            if let pct = controller.power.batteryPercent {
                Text("\(pct)%\(controller.power.onACPower ? " AC" : "")")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            } else {
                Text("AC")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            Text("·")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)

            Text(controller.thermal.rawValue.capitalized)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(controller.thermal == .critical || controller.thermal == .serious ? .orange : .secondary)
        }
    }

    // MARK: - Footer

    private var footerSection: some View {
        HStack {
            HStack(spacing: 5) {
                Circle()
                    .fill(Color.green)
                    .frame(width: 6, height: 6)
                Text("MCP")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Quit") {
                onQuit()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
        }
    }
}
