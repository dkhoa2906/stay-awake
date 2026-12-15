<p align="center">
  <img src="assets/cover.png" alt="Stay Awake" width="100%" />
</p>

# Stay Awake

Minimalist macOS menu bar utility and MCP server that keeps your Mac awake for remote sessions while protecting battery and thermal health.

<p align="center">
  <img src="assets/ui.png" alt="Stay Awake menu bar UI" width="380" />
</p>

---

## Why Stay Awake?

- **Screen-Off by Default** — Uses IOKit `PreventUserIdleSystemSleep` so SSH, network, and Claude Code stay alive while the display sleeps normally.
- **Auto-Off Timer** — Quick presets (`30m` – `8h`, `∞`), custom minutes, or schedule until a clock time (`HH:MM`).
- **Hardware Guards** — Auto-stops on low battery (default `20%`), optional AC-only mode, and critical thermal protection.
- **Claude Code MCP** — Shared state over `~/.stay-awake/control.sock`; auto-launches the app when triggered remotely.

---

## Download

1. Grab `StayAwake-vX.Y.Z.zip` from the [latest release](https://github.com/dkhoa2906/stay-awake/releases/latest), unzip, and drag **Stay Awake.app** into `/Applications`.
2. The app is ad-hoc signed (not notarized), so on first launch right-click → **Open**, or run:
   ```bash
   xattr -cr "/Applications/Stay Awake.app"
   ```
3. Optional, for Claude Code: download `stay-awake-mcp.mjs` from the same release and register it:
   ```bash
   claude mcp add -s user stay-awake -- node /path/to/stay-awake-mcp.mjs
   ```

> Requirements: macOS 14+, Node.js 18+ (MCP only).

## Build from Source

```bash
git clone https://github.com/dkhoa2906/stay-awake.git
cd stay-awake
./scripts/build-app.sh
./scripts/install.sh
open -a "Stay Awake"
```

> Requirements: macOS 14+, Swift 6 (Xcode Command Line Tools), Node.js 18+.

To produce the release artifacts yourself: `./scripts/package-release.sh` (outputs to `dist/`).

---

## MCP Tools

Registered automatically by `./scripts/install.sh`, or manually:

```bash
claude mcp add -s user stay-awake -- node /path/to/stay-awake/mcp/src/index.mjs
```

| Tool | Purpose |
| --- | --- |
| `stay_awake_status` | Current state, countdown, battery, and thermal telemetry |
| `stay_awake_enable` | Enable with `duration_minutes`, `until_time`, `mode`, `reason` |
| `stay_awake_disable` | Restore normal macOS sleep |
| `stay_awake_extend` | Add minutes to the active timer |
| `stay_awake_sleep_display` | Turn off display immediately while keeping system awake |
| `stay_awake_configure_health` | Update battery threshold, AC-only, thermal guard, and mode |

---

## Structure

```text
stay-awake/
├── app/
│   ├── Info.plist
│   ├── Resources/          # AppIcon.icns & AppIcon.png
│   └── Sources/            # Swift 6 + SwiftUI + IOKit
├── assets/
│   ├── cover.png           # GitHub cover
│   ├── logo.png            # App logo
│   └── ui.png              # UI screenshot
├── mcp/
│   └── src/index.mjs       # Zero-dependency MCP stdio server
└── scripts/
    ├── build-app.sh
    ├── generate-icon.swift
    ├── install.sh
    ├── package-release.sh
    └── test-e2e.mjs
```

## License

[MIT](LICENSE)
