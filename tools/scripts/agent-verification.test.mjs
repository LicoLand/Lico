import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { chmodSync, existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";

import {
  loadPolicy,
  materializeTask,
  planAgent,
  repositoryRoot,
  selfTest,
} from "./agent-verification.mjs";

const driverAgents = {
  "openclaw-acp": "openclaw",
  "claude-code-stream-json": "claude-code",
  "codex-app-server": "codex",
  "antigravity-cli": "antigravity",
  "opencode-serve": "opencode",
  "copilot-acp": "copilot",
  "kilo-code-serve": "kilo-code",
  "hermes-acp": "hermes",
  "kimi-code-acp": "kimi-code",
  "pi-rpc": "pi",
  "deepseek-harness-sdk-jsonrpc": "deepseek-harness",
  "lico-agent-rpc": "lico-agent",
};

test("the harness describes shipped runtimes and covers all production conversation drivers", () => {
  const { drivers } = JSON.parse(
    readFileSync(join(repositoryRoot, "tools", "agent-conversation-drivers.json"), "utf8"),
  );
  const policy = loadPolicy();
  const policyIds = new Set(policy.agents.map((agent) => agent.agentId));
  const shipped = new Set(["devin", "factory"]);
  assert.ok(drivers.length > 0);
  for (const driver of drivers) {
    const agentId = driverAgents[driver.driverId];
    assert.ok(agentId, `Map the new driver ${driver.driverId} explicitly`);
    shipped.add(agentId);
  }
  assert.deepEqual(policyIds, shipped);
  for (const agent of policy.agents) {
    assert.deepEqual(Object.keys(agent).sort(), ["agentId", "binary", "isolation", "laneStatus", "productionLane"]);
  }
});

test("a pending executor blocks the plan even with an explicit model", () => {
  const plan = planAgent("copilot", { model: "fixture/model", env: { PATH: "" } });
  assert.equal(plan.status, "blocked");
  assert.equal(plan.reason, "executor-pending");
  assert.equal(plan.model, "fixture/model");
  assert.equal(plan.liveInferenceStarted, false);
});

test("planning requires an explicit nonempty model and a known runtime", () => {
  for (const model of [undefined, "", "  "]) {
    assert.throws(() => planAgent("codex", { model }), /--model requires a value/);
  }
  assert.throws(() => planAgent("unlisted", { model: "fixture/model" }), /Unknown Agent/);
  assert.equal(planAgent("codex", { model: "fixture/model", env: { PATH: "" } }).reason, "binary_missing");
});

test("the plan CLI uses the caller's model and never invokes the executable", () => {
  const temporary = mkdtempSync(join(tmpdir(), "licoup-agent-policy-"));
  try {
    const executable = join(temporary, "devin");
    writeFileSync(executable, '#!/bin/sh\n: > "$0.invoked"\nexit 1\n');
    chmodSync(executable, 0o755);
    const run = (...args) => spawnSync(process.execPath, [
      join(repositoryRoot, "tools", "scripts", "agent-verification.mjs"), "plan", ...args,
    ], { encoding: "utf8", env: { PATH: temporary } });
    for (const args of [["--agent", "devin"], ["--model", "--agent", "devin"]]) {
      const missing = run(...args);
      assert.equal(missing.status, 1);
      assert.match(missing.stderr, /--model requires a value/);
    }
    const result = run("--agent", "devin", "--model", "fixture/model");
    assert.equal(result.status, 0, result.stderr);
    const plan = JSON.parse(result.stdout);
    assert.equal(plan.status, "configured");
    assert.equal(plan.executable, executable);
    assert.equal(existsSync(`${executable}.invoked`), false);
    assert.equal(plan.model, "fixture/model");
    assert.equal(plan.isolation, "disposable-native-state");
    assert.deepEqual(plan.runPolicy, {
      userTurnsPerAgent: 1, automaticRetries: false,
      automaticModelEscalation: false, backgroundHealthPrompts: false,
    });
    assert.equal(plan.liveInferenceStarted, false);
  } finally {
    rmSync(temporary, { recursive: true, force: true });
  }
});

test("task materialization keeps acceptance outside the Agent workspace", () => {
  const temporary = mkdtempSync(join(tmpdir(), "licoup-agent-task-"));
  try {
    const workspace = join(temporary, "workspace");
    materializeTask(workspace);
    assert.equal(readFileSync(join(workspace, "csv_report.py"), "utf8").includes("split(\",\")"), true);
    assert.throws(() => readFileSync(join(workspace, "acceptance.py")), /ENOENT/);
    assert.throws(() => materializeTask(workspace), /must be empty/);
  } finally {
    rmSync(temporary, { recursive: true, force: true });
  }
});

test("canonical task self-test proves the defect, repair, and scope guard", () => {
  const result = selfTest();
  assert.equal(result.passed, true);
  assert.deepEqual(result.baseline.acceptanceFailedVariants, [0, 1]);
  assert.deepEqual(result.repaired.acceptancePassedVariants, [0, 1]);
  assert.equal(result.liveInferenceStarted, false);
});
