#!/usr/bin/env node
import assert from "node:assert/strict";
import { spawn, execFileSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import readline from "node:readline";

const ROOT = path.resolve(path.dirname(new URL(import.meta.url).pathname), "..");
const MCP_ENTRY = path.join(ROOT, "mcp", "src", "index.mjs");
const TEST_HOME = fs.mkdtempSync(path.join(os.tmpdir(), "stay-awake-test-"));

let reqId = 1;
const pending = new Map();

const server = spawn("node", [MCP_ENTRY], {
  env: {
    ...process.env,
    STAY_AWAKE_HOME: TEST_HOME,
  },
  stdio: ["pipe", "pipe", "pipe"],
});

server.stderr.on("data", (d) => {
  process.stderr.write(`[mcp stderr] ${d}`);
});

const rl = readline.createInterface({ input: server.stdout });
rl.on("line", (line) => {
  const msg = JSON.parse(line);
  if (msg.id && pending.has(msg.id)) {
    const { resolve } = pending.get(msg.id);
    pending.delete(msg.id);
    resolve(msg);
  }
});

function rpc(method, params = {}) {
  const id = reqId++;
  return new Promise((resolve, reject) => {
    const t = setTimeout(() => reject(new Error(`Timeout on ${method}`)), 8000);
    pending.set(id, {
      resolve: (msg) => {
        clearTimeout(t);
        resolve(msg);
      },
    });
    server.stdin.write(JSON.stringify({ jsonrpc: "2.0", id, method, params }) + "\n");
  });
}

function parseToolPayload(resp) {
  assert.ok(resp.result, `Expected result, got: ${JSON.stringify(resp)}`);
  const text = resp.result.content[0].text;
  return JSON.parse(text);
}

async function run() {
  console.log("1. Testing MCP initialize...");
  const initRes = await rpc("initialize", {
    protocolVersion: "2025-03-26",
    capabilities: {},
    clientInfo: { name: "e2e-test", version: "1.0.0" },
  });
  assert.equal(initRes.result.serverInfo.name, "stay-awake-mcp");

  console.log("2. Testing tools/list...");
  const listRes = await rpc("tools/list");
  const toolNames = listRes.result.tools.map((t) => t.name);
  assert.deepEqual(toolNames, [
    "stay_awake_status",
    "stay_awake_enable",
    "stay_awake_disable",
    "stay_awake_extend",
    "stay_awake_sleep_display",
    "stay_awake_configure_health",
  ]);

  console.log("3. Testing initial stay_awake_status (app not running)...");
  const status0 = parseToolPayload(await rpc("tools/call", { name: "stay_awake_status", arguments: {} }));
  assert.equal(status0.appRunning, false);
  assert.equal(status0.status.active, false);

  console.log("4. Testing stay_awake_enable (auto-launches Stay Awake.app, 30m timer, system_only)...");
  const enableRes = parseToolPayload(
    await rpc("tools/call", {
      name: "stay_awake_enable",
      arguments: { duration_minutes: 30, mode: "system_only", reason: "E2E test" },
    })
  );
  assert.equal(enableRes.ok, true, `Enable failed: ${JSON.stringify(enableRes)}`);
  assert.equal(enableRes.status.active, true);
  assert.equal(enableRes.status.mode, "system_only");
  assert.equal(enableRes.status.assertionActive, true);
  assert.ok(enableRes.status.remainingSeconds > 1700 && enableRes.status.remainingSeconds <= 1800);

  console.log("5. Verifying macOS pmset assertions include our Stay Awake assertion...");
  const assertions = execFileSync("/usr/bin/pmset", ["-g", "assertions"], { encoding: "utf8" });
  assert.ok(assertions.includes("E2E test"), "Expected pmset -g assertions to show active Stay Awake assertion");

  console.log("6. Testing stay_awake_extend (+15m)...");
  const extendRes = parseToolPayload(
    await rpc("tools/call", {
      name: "stay_awake_extend",
      arguments: { duration_minutes: 15 },
    })
  );
  assert.equal(extendRes.ok, true);
  assert.ok(extendRes.status.remainingSeconds > 2600 && extendRes.status.remainingSeconds <= 2700);

  console.log("7. Testing stay_awake_configure_health (min_battery_percent=25)...");
  const cfgRes = parseToolPayload(
    await rpc("tools/call", {
      name: "stay_awake_configure_health",
      arguments: { min_battery_percent: 25, thermal_guard_enabled: true },
    })
  );
  assert.equal(cfgRes.ok, true);
  assert.equal(cfgRes.status.healthConfig.minBatteryPercent, 25);

  console.log("8. Testing stay_awake_enable with until_time ('23:55')...");
  const untilRes = parseToolPayload(
    await rpc("tools/call", {
      name: "stay_awake_enable",
      arguments: { until_time: "23:55" },
    })
  );
  assert.equal(untilRes.ok, true);
  assert.equal(untilRes.status.active, true);
  assert.ok(untilRes.status.expiresAt);

  console.log("9. Verifying state.json was persisted...");
  const statePath = path.join(TEST_HOME, "state.json");
  assert.ok(fs.existsSync(statePath), "state.json should exist");
  const persisted = JSON.parse(fs.readFileSync(statePath, "utf8"));
  assert.equal(persisted.active, true);

  console.log("10. Testing stay_awake_disable...");
  const disableRes = parseToolPayload(
    await rpc("tools/call", {
      name: "stay_awake_disable",
      arguments: { reason: "E2E done" },
    })
  );
  assert.equal(disableRes.ok, true);
  assert.equal(disableRes.status.active, false);
  assert.equal(disableRes.status.assertionActive, false);

  console.log("ALL E2E TESTS PASSED!");
}

try {
  await run();
} finally {
  server.kill();
  try {
    // Clean up test StayAwake process bound to TEST_HOME
    execFileSync("pkill", ["-f", `${TEST_HOME}`], { stdio: "ignore" });
  } catch {
    // ignore if none
  }
  try {
    // Also check if StayAwake binary was spawned with env STAY_AWAKE_HOME=TEST_HOME via ps eww
    const psOut = execFileSync("ps", ["-axo", "pid,command"], { encoding: "utf8" });
    for (const line of psOut.split("\n")) {
      if (line.includes("StayAwake") && line.includes("stay-awake")) {
        const pid = Number(line.trim().split(/\s+/)[0]);
        if (pid) {
          try {
            const envOut = execFileSync("ps", ["eww", "-p", String(pid)], { encoding: "utf8" });
            if (envOut.includes(TEST_HOME)) {
              process.kill(pid, "SIGTERM");
            }
          } catch {}
        }
      }
    }
  } catch {}
  fs.rmSync(TEST_HOME, { recursive: true, force: true });
}
