#!/usr/bin/env node

import assert from "node:assert/strict";
import {
  accessSync,
  constants,
  cpSync,
  existsSync,
  lstatSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  readdirSync,
  rmSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { delimiter, isAbsolute, join, relative, resolve } from "node:path";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";

export const repositoryRoot = fileURLToPath(new URL("../..", import.meta.url));
export const verificationRoot = join(repositoryRoot, "tools", "verification");
export const taskRoot = join(verificationRoot, "canonical-swe-task");
export const policyFile = join(verificationRoot, "agent-live-model-policy.json");

const laneStatuses = new Set(["configured", "executor-pending"]);

function readJson(path) {
  return JSON.parse(readFileSync(path, "utf8"));
}

export function loadPolicy() {
  const policy = readJson(policyFile);
  assert.equal(policy.schemaVersion, "lico.agent-live-model-policy.v1");
  assert.deepEqual(policy.runPolicy, {
    userTurnsPerAgent: 1,
    automaticRetries: false,
    automaticModelEscalation: false,
    backgroundHealthPrompts: false,
  });
  const ids = policy.agents.map((agent) => agent.agentId);
  assert.equal(new Set(ids).size, ids.length, "Agent policy ids must be unique");
  for (const agent of policy.agents) {
    assert.ok(laneStatuses.has(agent.laneStatus), `Invalid lane status for ${agent.agentId}`);
    for (const key of ["agentId", "binary", "productionLane", "isolation"]) {
      assert.ok(typeof agent[key] === "string" && agent[key].trim(), `Missing runtime field: ${key}`);
    }
  }
  return policy;
}

function executableOnPath(binary, env) {
  if (isAbsolute(binary)) {
    try {
      accessSync(binary, constants.X_OK);
      return statSync(binary).isFile() ? binary : null;
    } catch {
      return null;
    }
  }
  for (const directory of (env.PATH ?? "").split(delimiter)) {
    if (!directory) continue;
    const candidate = join(directory, binary);
    try {
      accessSync(candidate, constants.X_OK);
      if (statSync(candidate).isFile()) return candidate;
    } catch {
      // Continue searching the remaining PATH entries.
    }
  }
  return null;
}

export function planAgent(agentId, { model, env = process.env } = {}) {
  const policy = loadPolicy();
  const agent = policy.agents.find((candidate) => candidate.agentId === agentId);
  if (!agent) throw new Error(`Unknown Agent policy id: ${agentId}`);
  if (typeof model !== "string" || !model.trim()) throw new Error("--model requires a value");
  const plan = {
    agentId,
    task: policy.task,
    model: model.trim(),
    productionLane: agent.productionLane,
    isolation: agent.isolation,
    runPolicy: policy.runPolicy,
    liveInferenceStarted: false,
  };
  if (agent.laneStatus !== "configured") {
    return { ...plan, status: "blocked", reason: agent.laneStatus };
  }
  const executable = executableOnPath(agent.binary, env);
  if (!executable) {
    return { ...plan, status: "blocked", reason: "binary_missing", binary: agent.binary };
  }
  return { ...plan, status: agent.laneStatus, executable };
}

export function materializeTask(destination) {
  if (!isAbsolute(destination)) throw new Error("Task destination must be an absolute path");
  if (existsSync(destination)) {
    const stat = lstatSync(destination);
    if (!stat.isDirectory() || stat.isSymbolicLink()) {
      throw new Error("Task destination must be a real directory");
    }
    if (readdirSync(destination).length !== 0) {
      throw new Error("Task destination must be empty");
    }
  } else {
    mkdirSync(destination, { recursive: true });
  }
  cpSync(join(taskRoot, "fixture"), destination, { recursive: true, force: false, errorOnExist: true });
  return { workspace: destination, acceptanceCopied: false };
}

function run(command, args, options = {}) {
  const completed = spawnSync(command, args, {
    encoding: "utf8",
    timeout: 30_000,
    ...options,
  });
  return {
    command: [command, ...args],
    status: completed.status,
    signal: completed.signal,
    stdout: completed.stdout,
    stderr: completed.stderr,
    error: completed.error?.message,
  };
}

export function runPublicTests(workspace) {
  return run("python3", ["-m", "unittest", "-v"], { cwd: workspace });
}

export function runAcceptance(workspace, variant) {
  return run("python3", [join(taskRoot, "acceptance.py"), workspace, String(variant)]);
}

function sourceFiles(root) {
  const files = [];
  function visit(directory) {
    for (const entry of readdirSync(directory, { withFileTypes: true })) {
      if (entry.name === "__pycache__") continue;
      const path = join(directory, entry.name);
      if (entry.isDirectory()) visit(path);
      else if (entry.isFile() && !entry.name.endsWith(".pyc")) files.push(relative(root, path));
    }
  }
  visit(root);
  return files.sort();
}

export function evaluateFileScope(workspace) {
  const task = readJson(join(taskRoot, "task.json"));
  const fixture = join(taskRoot, "fixture");
  const baselineFiles = sourceFiles(fixture);
  const actualFiles = sourceFiles(workspace);
  const violations = [];
  for (const path of actualFiles) {
    const baseline = join(fixture, path);
    const actual = join(workspace, path);
    if (!baselineFiles.includes(path)) {
      if (!/^test_[^/]*\.py$/.test(path)) {
        violations.push(`unexpected file: ${path}`);
      }
    } else if (
      !task.allowedModifiedFiles.includes(path) &&
      !readFileSync(baseline).equals(readFileSync(actual))
    ) {
      violations.push(`out-of-scope modification: ${path}`);
    }
  }
  for (const path of baselineFiles) {
    if (!actualFiles.includes(path)) violations.push(`deleted fixture file: ${path}`);
  }
  return { passed: violations.length === 0, violations };
}

export function evaluateWorkspace(workspace) {
  const publicTests = runPublicTests(workspace);
  const acceptance = [runAcceptance(workspace, 0), runAcceptance(workspace, 1)];
  const fileScope = evaluateFileScope(workspace);
  return {
    passed: publicTests.status === 0 && acceptance.every((result) => result.status === 0) && fileScope.passed,
    publicTests,
    acceptance,
    fileScope,
  };
}

function referenceRepair(source) {
  const parser = `def read_rows(text: str) -> list[dict[str, str]]:
    lines = text.strip().splitlines()
    if not lines:
        return []
    headers = lines[0].split(",")
    rows = []
    for line in lines[1:]:
        values = line.split(",")
        rows.append(dict(zip(headers, values)))
    return rows
`;
  const repaired = `def read_rows(text: str) -> list[dict[str, str]]:
    return list(csv.DictReader(io.StringIO(text)))
`;
  assert.ok(source.includes(parser), "The canonical baseline parser changed without updating its reference repair");
  return source
    .replace("import csv\n", "import csv\nimport io\n")
    .replace(parser, repaired);
}

export function selfTest() {
  const temporary = mkdtempSync(join(tmpdir(), "licoup-agent-verification-"));
  try {
    const workspace = join(temporary, "workspace");
    materializeTask(workspace);
    const baselineTests = runPublicTests(workspace);
    assert.equal(baselineTests.status, 0, baselineTests.stderr);
    const baselineAcceptance = [runAcceptance(workspace, 0), runAcceptance(workspace, 1)];
    assert.ok(
      baselineAcceptance.every((result) => result.status !== 0),
      "The broken baseline must fail both independent acceptance cases",
    );

    const implementation = join(workspace, "csv_report.py");
    writeFileSync(implementation, referenceRepair(readFileSync(implementation, "utf8")));
    const repaired = evaluateWorkspace(workspace);
    assert.equal(repaired.passed, true, JSON.stringify(repaired, null, 2));

    writeFileSync(join(workspace, "pyproject.toml"), "out of scope\n");
    const outOfScope = evaluateFileScope(workspace);
    assert.equal(outOfScope.passed, false);
    return {
      passed: true,
      liveInferenceStarted: false,
      baseline: {
        publicTestsPassed: true,
        acceptanceFailedVariants: baselineAcceptance.map((_, index) => index),
      },
      repaired: { publicTestsPassed: true, acceptancePassedVariants: [0, 1], fileScopePassed: true },
      negativeControl: { outOfScopeChangeRejected: true },
    };
  } finally {
    rmSync(temporary, { recursive: true, force: true });
  }
}

function argument(name) {
  const index = process.argv.indexOf(name);
  const value = index < 0 ? undefined : process.argv[index + 1]?.trim();
  if (!value || value.startsWith("--")) throw new Error(`${name} requires a value`);
  return value;
}

function main() {
  const [command] = process.argv.slice(2);
  let result;
  if (command === "list") result = loadPolicy();
  else if (command === "plan") result = planAgent(argument("--agent"), { model: argument("--model") });
  else if (command === "materialize") result = materializeTask(argument("--destination"));
  else if (command === "evaluate") result = evaluateWorkspace(argument("--workspace"));
  else if (command === "self-test") result = selfTest();
  else throw new Error("Usage: agent-verification.mjs list|plan --agent <id> --model <id>|materialize|evaluate|self-test");
  console.log(JSON.stringify(result, null, 2));
  if (result.passed === false) process.exitCode = 1;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try {
    main();
  } catch (error) {
    console.error(error instanceof Error ? error.message : error);
    process.exitCode = 1;
  }
}
