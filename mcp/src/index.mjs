#!/usr/bin/env node
import net from "node:net";
import fs from "node:fs";
import path from "node:path";
import os from "node:os";
import readline from "node:readline";
import { spawn, execFile } from "node:child_process";
import { fileURLToPath } from "node:url";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const PROJECT_ROOT = path.resolve(__dirname, "../..");

const STAY_AWAKE_HOME =
  process.env.STAY_AWAKE_HOME && process.env.STAY_AWAKE_HOME.trim() !== ""
    ? process.env.STAY_AWAKE_HOME
    : path.join(os.homedir(), ".stay-awake");
const SOCKET_PATH = path.join(STAY_AWAKE_HOME, "control.sock");

const SUPPORTED_PROTOCOL_VERSIONS = ["2025-06-18", "2025-03-26", "2024-11-05"];

const TOOLS = [
  {
    name: "stay_awake_status",
    description:
      "Get current Stay Awake state, remaining countdown timer, power/battery status, thermal level, and health guard settings.",
    inputSchema: {
      type: "object",
      properties: {},
      additionalProperties: false,
    },
  },
  {
    name: "stay_awake_enable",
    description:
      "Enable Stay Awake to prevent macOS idle sleep for remote Claude Code sessions. Defaults to system_only mode so the display can still sleep to protect hardware longevity and save power. Supports auto-off via duration_minutes or until_time (HH:MM). Automatically launches Stay Awake.app if not running.",
    inputSchema: {
      type: "object",
      properties: {
        duration_minutes: {
          type: "integer",
          minimum: 1,
          description:
            "Auto-turn-off after N minutes. Omit (with no until_time) for indefinite mode (still protected by battery/thermal guards).",
        },
        until_time: {
          type: "string",
          pattern: "^([01]?\\d|2[0-3]):[0-5]\\d$",
          description:
            "Auto-turn-off at local clock time in 24h HH:MM format (e.g. '23:30'). Rolls to tomorrow if already past today.",
        },
        mode: {
          type: "string",
          enum: ["system_only", "system_and_display"],
          description:
            "system_only (recommended default: keeps CPU/network awake while letting display sleep) or system_and_display.",
        },
        reason: {
          type: "string",
          description: "Optional note describing why Stay Awake is enabled.",
        },
      },
      additionalProperties: false,
    },
  },
  {
    name: "stay_awake_disable",
    description:
      "Disable Stay Awake and restore normal macOS idle sleep behavior.",
    inputSchema: {
      type: "object",
      properties: {
        reason: {
          type: "string",
          description: "Optional reason for disabling.",
        },
      },
      additionalProperties: false,
    },
  },
  {
    name: "stay_awake_extend",
    description:
      "Extend the active Stay Awake timer by N minutes (or enable for N minutes if currently idle).",
    inputSchema: {
      type: "object",
      properties: {
        duration_minutes: {
          type: "integer",
          minimum: 1,
          description: "Number of minutes to add to the current timer.",
        },
      },
      required: ["duration_minutes"],
      additionalProperties: false,
    },
  },
  {
    name: "stay_awake_sleep_display",
    description:
      "Immediately put only the Mac display to sleep while keeping the system awake for remote work (reduces heat and power draw).",
    inputSchema: {
      type: "object",
      properties: {},
      additionalProperties: false,
    },
  },
  {
    name: "stay_awake_configure_health",
    description:
      "Configure Mac battery and thermal health guards and power mode.",
    inputSchema: {
      type: "object",
      properties: {
        low_battery_guard_enabled: {
          type: "boolean",
          description: "Auto-disable Stay Awake when battery drops to min_battery_percent while unplugged.",
        },
        min_battery_percent: {
          type: "integer",
          minimum: 5,
          maximum: 80,
          description: "Battery threshold percentage (5-80, default 20) for Low Battery Guard.",
        },
        ac_power_only: {
          type: "boolean",
          description: "Only allow Stay Awake when connected to AC power.",
        },
        thermal_guard_enabled: {
          type: "boolean",
          description: "Auto-disable Stay Awake if macOS reports Critical thermal state.",
        },
        mode: {
          type: "string",
          enum: ["system_only", "system_and_display"],
          description: "Switch awake mode.",
        },
      },
      additionalProperties: false,
    },
  },
];

function findAppBinaryPath() {
  const candidates = [
    process.env.STAY_AWAKE_APP_BIN,
    path.join(PROJECT_ROOT, "build", "Stay Awake.app", "Contents", "MacOS", "StayAwake"),
    "/Applications/Stay Awake.app/Contents/MacOS/StayAwake",
    path.join(os.homedir(), "Applications", "Stay Awake.app", "Contents", "MacOS", "StayAwake"),
  ].filter(Boolean);

  for (const candidate of candidates) {
    if (fs.existsSync(candidate)) {
      return candidate;
    }
  }
  return null;
}

function sendSocketCommand(payload, timeoutMs = 2500) {
  return new Promise((resolve, reject) => {
    const client = net.createConnection({ path: SOCKET_PATH });
    let buffer = "";
    let settled = false;

    const timer = setTimeout(() => {
      if (!settled) {
        settled = true;
        client.destroy();
        reject(new Error("Timed out waiting for Stay Awake socket response"));
      }
    }, timeoutMs);

    client.on("connect", () => {
      client.write(JSON.stringify(payload) + "\n");
    });

    client.on("data", (chunk) => {
      buffer += chunk.toString("utf8");
      const newlineIdx = buffer.indexOf("\n");
      if (newlineIdx !== -1 && !settled) {
        settled = true;
        clearTimeout(timer);
        const line = buffer.slice(0, newlineIdx).trim();
        client.end();
        try {
          resolve(JSON.parse(line));
        } catch (err) {
          reject(new Error(`Invalid JSON from Stay Awake app: ${err.message}`));
        }
      }
    });

    client.on("error", (err) => {
      if (!settled) {
        settled = true;
        clearTimeout(timer);
        reject(err);
      }
    });
  });
}

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function ensureAppRunningAndSend(payload) {
  try {
    return await sendSocketCommand(payload);
  } catch (err) {
    if (err.code !== "ENOENT" && err.code !== "ECONNREFUSED") {
      throw err;
    }
  }

  const binPath = findAppBinaryPath();
  if (binPath) {
    const child = spawn(binPath, ["--background"], {
      detached: true,
      stdio: "ignore",
      env: process.env,
    });
    child.unref();
  } else {
    // Fallback to LaunchServices if binary isn't at known paths
    await new Promise((resolve) => {
      execFile("open", ["-g", "-a", "Stay Awake", "--args", "--background"], () => resolve());
    });
  }

  const deadline = Date.now() + 4000;
  while (Date.now() < deadline) {
    await sleep(150);
    try {
      return await sendSocketCommand(payload);
    } catch {
      // retry until socket is ready
    }
  }

  throw new Error(
    `Could not connect to Stay Awake.app at ${SOCKET_PATH}. Make sure Stay Awake.app is built and runnable.`
  );
}

function readPmsetBatteryFallback() {
  return new Promise((resolve) => {
    execFile("/usr/bin/pmset", ["-g", "batt"], (err, stdout) => {
      if (err) {
        resolve({ raw: null });
        return;
      }
      const text = stdout.trim();
      const pctMatch = text.match(/(\d+)%/);
      const onAC = text.includes("AC Power");
      resolve({
        onACPower: onAC,
        batteryPercent: pctMatch ? Number(pctMatch[1]) : null,
        raw: text,
      });
    });
  });
}

async function handleToolCall(name, args = {}) {
  switch (name) {
    case "stay_awake_status": {
      try {
        const res = await sendSocketCommand({ action: "status" });
        return {
          appRunning: true,
          ...res,
        };
      } catch {
        const batt = await readPmsetBatteryFallback();
        return {
          ok: true,
          appRunning: false,
          message: "Stay Awake.app is not running (macOS normal sleep is active).",
          status: {
            active: false,
            assertionActive: false,
            power: batt,
          },
        };
      }
    }

    case "stay_awake_enable": {
      return await ensureAppRunningAndSend({
        action: "enable",
        durationMinutes: args.duration_minutes ?? null,
        untilTime: args.until_time ?? null,
        mode: args.mode ?? null,
        reason: args.reason ?? "Enabled via MCP (Claude Code)",
      });
    }

    case "stay_awake_disable": {
      try {
        return await sendSocketCommand({
          action: "disable",
          reason: args.reason ?? "Disabled via MCP",
        });
      } catch {
        return {
          ok: true,
          appRunning: false,
          message: "Stay Awake.app is not running; sleep is already normal.",
          status: { active: false, assertionActive: false },
        };
      }
    }

    case "stay_awake_extend": {
      return await ensureAppRunningAndSend({
        action: "extend",
        durationMinutes: args.duration_minutes,
      });
    }

    case "stay_awake_sleep_display": {
      return await ensureAppRunningAndSend({
        action: "sleep_display",
      });
    }

    case "stay_awake_configure_health": {
      return await ensureAppRunningAndSend({
        action: "set_config",
        lowBatteryGuardEnabled: args.low_battery_guard_enabled ?? null,
        minBatteryPercent: args.min_battery_percent ?? null,
        acPowerOnly: args.ac_power_only ?? null,
        thermalGuardEnabled: args.thermal_guard_enabled ?? null,
        mode: args.mode ?? null,
      });
    }

    default:
      throw new Error(`Unknown tool: ${name}`);
  }
}

function writeMessage(msg) {
  process.stdout.write(JSON.stringify(msg) + "\n");
}

function sendResult(id, result) {
  writeMessage({ jsonrpc: "2.0", id, result });
}

function sendError(id, code, message, data) {
  const error = { code, message };
  if (data !== undefined) error.data = data;
  writeMessage({ jsonrpc: "2.0", id, error });
}

async function handleRequest(msg) {
  if (!msg || msg.jsonrpc !== "2.0" || typeof msg.method !== "string") {
    if (msg && msg.id !== undefined) {
      sendError(msg.id, -32600, "Invalid Request");
    }
    return;
  }

  // Notifications have no id
  if (msg.id === undefined || msg.id === null) {
    return;
  }

  try {
    switch (msg.method) {
      case "initialize": {
        const clientVersion = msg.params?.protocolVersion;
        const protocolVersion = SUPPORTED_PROTOCOL_VERSIONS.includes(clientVersion)
          ? clientVersion
          : SUPPORTED_PROTOCOL_VERSIONS[0];
        sendResult(msg.id, {
          protocolVersion,
          capabilities: {
            tools: { listChanged: false },
          },
          serverInfo: {
            name: "stay-awake-mcp",
            version: "1.0.0",
          },
        });
        break;
      }

      case "ping": {
        sendResult(msg.id, {});
        break;
      }

      case "tools/list": {
        sendResult(msg.id, { tools: TOOLS });
        break;
      }

      case "tools/call": {
        const toolName = msg.params?.name;
        const toolArgs = msg.params?.arguments ?? {};
        try {
          const data = await handleToolCall(toolName, toolArgs);
          const isError = data && data.ok === false;
          sendResult(msg.id, {
            content: [
              {
                type: "text",
                text: JSON.stringify(data, null, 2),
              },
            ],
            isError: Boolean(isError),
          });
        } catch (err) {
          sendResult(msg.id, {
            content: [
              {
                type: "text",
                text: JSON.stringify({ ok: false, error: err.message }, null, 2),
              },
            ],
            isError: true,
          });
        }
        break;
      }

      default:
        sendError(msg.id, -32601, `Method not found: ${msg.method}`);
    }
  } catch (err) {
    sendError(msg.id, -32603, err.message || "Internal error");
  }
}

const rl = readline.createInterface({
  input: process.stdin,
  crlfDelay: Infinity,
});

rl.on("line", (line) => {
  const trimmed = line.trim();
  if (!trimmed) return;
  try {
    const parsed = JSON.parse(trimmed);
    void handleRequest(parsed);
  } catch (err) {
    sendError(null, -32700, `Parse error: ${err.message}`);
  }
});
