import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { randomUUID } from "node:crypto";
import { once } from "node:events";
import { cpSync, existsSync, symlinkSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { createServer } from "node:http";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";

import { affectedTests, buildPlan, classify } from "./verify-capability-scope.mjs";
import { assertLocalModelReady, cachedSmoke, modelMatches, resolveLocalModelId, resolveLocalModelOrigin, smokeAdapter } from "./lib/capability-live.mjs";
import { manifestDir, shippedAdapters } from "./lib/adapter-owners.mjs";
import { transcriptDigest } from "./lib/transcript-digest.mjs";
import { createDesktopTestHomes } from "../../apps/desktop/scripts/desktop-test-environment.mjs";

const root = fileURLToPath(new URL("../../", import.meta.url));
const manifest = JSON.parse(readFileSync(path.join(root, "schemas/client_bridge/manifest.json")));
function temp(t) {
  const dir = mkdtempSync(path.join(os.tmpdir(), "capability-test-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  return dir;
}
function put(root, file, content) {
  mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
  writeFileSync(path.join(root, file), content);
}

const replay = "apps/desktop/test/fixtures/adapter-replay";
function rejectReplay(t, mutate, diagnostic, only = "") {
  const corpus = path.join(temp(t), "corpus");
  cpSync(path.join(root, replay, only), path.join(corpus, only), { recursive: true });
  mutate(corpus);
  const { env } = createDesktopTestHomes(temp(t));
  env.PATH = process.env.PATH;
  if (only) env.LICOUP_VERIFY_ADAPTER = only;
  // Invalid fixtures must be rejected before any Cargo invocation or native replay.
  const harness = path.join(temp(t), "unexpected-replay");
  writeFileSync(harness, "#!/bin/sh\nexit 99\n", { mode: 0o700 });
  const result = spawnSync(process.execPath, ["--test-reporter=spec", "tools/scripts/adapter-transcript.test.mjs"], {
    cwd: root, encoding: "utf8", env: { ...env, LICOUP_REPLAY_HARNESS: harness, LICOUP_REPLAY_CORPUS_ROOT: corpus },
  });
  assert.ifError(result.error);
  assert.equal(result.status, 1);
  assert.match(result.stdout + result.stderr, diagnostic);
}

function writeRedacted(file, doc) {
  doc.redaction.contentSha256 = transcriptDigest(doc);
  writeFileSync(file, JSON.stringify(doc));
}

test("full replay rejects a missing shipped adapter", t => {
  rejectReplay(t, corpus => rmSync(path.join(corpus, "codex"), { recursive: true }), /Transcript directories must match shipped adapters/);
});

test("full replay rejects cancellation without its settlement frame", t => {
  rejectReplay(t, corpus => {
    const file = path.join(corpus, "codex/user-cancel.json");
    const doc = JSON.parse(readFileSync(file));
    doc.frames.pop();
    writeRedacted(file, doc);
  }, /Missing terminal outcome for codex\/user-cancel/);
});

for (const agent of shippedAdapters(root)) {
  test(`${agent} rejects a fresh turn relabeled as native-resume`, t => {
    rejectReplay(t, corpus => {
      const dir = path.join(corpus, agent);
      const doc = JSON.parse(readFileSync(path.join(dir, "normal-turn.json")));
      writeRedacted(path.join(dir, "native-resume.json"), { ...doc, scenario: "native-resume" });
    }, new RegExp(`Missing native-resume evidence for ${agent}`), agent === "codex" ? "" : agent);
  });
}

for (const [agent, freshSession] of Object.entries({
  "lico-agent": "11111111-2222-3333-4444-555555555555", "deepseek-harness": "session-1",
  "claude-code": "fresh-synthetic-session", "kilo-code": "kilo-1", opencode: "open-1",
})) {
  test(`${agent} rejects an unrelated session even with a valid new redaction digest`, t => {
    rejectReplay(t, corpus => {
      const dir = path.join(corpus, agent);
      const content = readFileSync(path.join(dir, "normal-turn.json"), "utf8").replaceAll(freshSession, randomUUID())
        .replaceAll("message-1", "message-7");
      const doc = JSON.parse(content);
      for (const frame of doc.frames) {
        for (const effect of frame.projection) if (effect.effect === "frame") effect.wireBytes = Buffer.byteLength(frame.payload);
      }
      writeRedacted(path.join(dir, "native-resume.json"), { ...doc, scenario: "native-resume" });
    }, new RegExp(`Missing native-resume evidence for ${agent}`), agent);
  });
}

test("DeepSeek cannot claim the initial message as a resumed turn on the requested session", t => {
  rejectReplay(t, corpus => {
    const file = path.join(corpus, "deepseek-harness/native-resume.json");
    writeRedacted(file, JSON.parse(readFileSync(file, "utf8").replaceAll("message-2", "message-1")));
  }, /Missing native-resume evidence for deepseek-harness/, "deepseek-harness");
});

for (const [field, diagnostic] of [["algorithm", /Unknown redaction algorithm/], ["contentSha256", /Invalid redaction digest/]]) {
  test(`replay rejects an invalid redaction ${field}`, t => {
    rejectReplay(t, corpus => {
      const file = path.join(corpus, "codex/native-resume.json");
      const doc = JSON.parse(readFileSync(file));
      doc.redaction[field] += "-stale";
      writeFileSync(file, JSON.stringify(doc));
    }, diagnostic, "codex");
  });
}

test("bridge classification follows manifest ids, including planned families", () => {
  for (const f of manifest.families) {
    assert.deepEqual(classify([f.schema, f.dartOutput], manifest), [f.id]);
  }
  assert.deepEqual(classify(["schemas/client_bridge/manifest.json"], manifest), manifest.families.map(f => f.id).sort());
  assert.deepEqual(classify(["moved/contract.json"], { families: [{ id: "moved", schema: "moved/contract.json" }] }), ["moved"]);
});

test("adapter-specific files, UI, packaging and documentation stay separate", () => {
  for (const file of ["apps/desktop/assets/agent-render-adapters/codex.json", "packages/contracts/client/fixtures/agent-conversation-adapter/manifests/codex.json",
    "apps/desktop/test/fixtures/adapter-replay/codex/normal-turn.json"]) {
    assert.deepEqual(classify([file], manifest), ["adapter:codex"]);
  }
  assert.deepEqual(classify(["apps/desktop/lib/src/frontend/foo.dart", "README.md"], manifest), ["desktop-ui"]);
  assert.deepEqual(classify(["apps/desktop/lib/src/contracts/conversation_attachment_release.dart"], manifest), ["conversation"]);
  assert.deepEqual(classify(["apps/desktop/scripts/unrelated.mjs"], manifest), ["desktop-ui"]);
  assert.deepEqual(classify(["apps/desktop/scripts/stage-cli-release.mjs"], manifest), ["packaging"]);
  assert.deepEqual(classify(["tools/client-release-targets.json"], manifest), ["packaging"]);
  assert.deepEqual(classify(["README.md", "docs/example.md"], manifest), ["docs-only"]);
  const plan = buildPlan({ files: ["apps/desktop/assets/agent-render-adapters/codex.json"], smoke: true, live: true });
  assert.deepEqual(plan.commands.filter(c => c.agent).map(c => c.agent), ["codex", "codex"]);
});

test("reverse graph selects exactly transitive tests across relative imports, exports and parts", t => {
  const repo = temp(t);
  const files = {
    "lib/context.dart": "part 'state.dart';",
    "lib/state.dart": "part of 'context.dart';",
    "lib/barrel.dart": "export\n 'context.dart';",
    "test/support/helper.dart": "import 'package:licoup/barrel.dart';",
    "test/nested/a_test.dart": "import '../support/helper.dart';",
    "test/b_test.dart": "import 'package:licoup/context.dart';",
    "test/unrelated_test.dart": "import 'package:flutter_test/flutter_test.dart';",
  };
  for (const [file, source] of Object.entries(files)) put(repo, `apps/desktop/${file}`, source);
  assert.deepEqual(affectedTests(repo, ["apps/desktop/lib/state.dart"]), ["apps/desktop/test/b_test.dart", "apps/desktop/test/nested/a_test.dart"]);
});

test("a shared package compatibility helper selects its release tests", () => {
  const file = "tools/scripts/lib/client-package-compatibility.mjs";
  const plan = buildPlan({ files: [file] });
  assert.deepEqual(plan.capabilities, ["packaging"]);
  assert.ok(plan.commands.some(c => c.argv?.includes("tools/scripts/macos-release/release.test.mjs")));
});

test("changed JS and MJS dependencies schedule all transitive Node tests", t => {
  const repo = temp(t);
  mkdirSync(path.join(repo, manifestDir), { recursive: true });
  put(repo, "schemas/client_bridge/manifest.json", JSON.stringify(manifest));
  put(repo, "tools/helper.js", "export const value = 1;");
  put(repo, "tools/barrel.mjs", "export { value }\nfrom './helper.js';");
  put(repo, "apps/desktop/scripts/one.test.mjs", "import { value } from '../../../tools/barrel.mjs';");
  put(repo, "tools/two.test.mjs", "await import('./barrel.mjs');");
  put(repo, "tools/unrelated.test.mjs", "");
  const plan = buildPlan({ repo, files: ["tools/helper.js"] });
  assert.deepEqual(plan.capabilities, ["verification"]);
  assert.deepEqual(plan.commands, [{ cwd: ".", argv: ["node", "--test", "apps/desktop/scripts/one.test.mjs", "tools/two.test.mjs"] }]);
});

test("Rust package selection uses manifest package name, not directory name", t => {
  const cliRepo = temp(t);
  put(cliRepo, "Cargo.toml", '[workspace]\nmembers = ["crates/*"]\nresolver = "2"\n');
  put(cliRepo, "crates/storage/src/lib.rs", "");
  put(cliRepo, "crates/ui/src/lib.rs", "");
  put(cliRepo, "crates/ui/Cargo.toml", '[package]\nname = "consumer"\nversion = "0.1.0"\n[dependencies]\nclient-store = { path = "../storage" }');
  put(cliRepo, "crates/storage/Cargo.toml", '[package]\nversion = "0.1.0"\nname = "client-store"\n[dependencies]\n');
  const plan = buildPlan({ files: ["crates/storage/src/lib.rs"], cliRepo });
  assert.ok(plan.commands.some(c => c.cwd === "cli" && c.argv.join(" ") === "cargo test -p client-store -p consumer"));
});

test("only successful probes are cached by agent, version and adapter digest", async t => {
  const home = temp(t);
  let calls = 0;
  const check = (a, v, h) => cachedSmoke(home, a, v, h, () => { calls++; });
  assert.equal(await check("codex", "v1", "a"), "verified");
  assert.equal(await check("codex", "v1", "a"), "cached");
  assert.equal(await check("pi", "v1", "a"), "verified");
  assert.equal(await check("codex", "v2", "a"), "verified");
  await assert.rejects(() => cachedSmoke(home, "codex", "v2", "b", () => { throw Error("not ready"); }));
  assert.equal(await check("codex", "v2", "b"), "verified");
  assert.equal(calls, 4);
});

test("Kimi converter ownership selects the same crate, transcripts and smoke from either repository", t => {
  const cliRepo = temp(t);
  const dir = "crates/licoup-agent-kimi";
  put(cliRepo, "Cargo.toml", '[workspace]\nmembers = ["crates/*"]\nresolver = "2"');
  put(cliRepo, `${dir}/Cargo.toml`, '[package]\nname="licoup-agent-kimi"\nversion="0.1.0"');
  put(cliRepo, `${dir}/src/lib.rs`, "");
  put(cliRepo, `${dir}/package/package-release.json`, '{"converter":{"sourceFormat":"kimi-code.acp.v1"}}');
  for (const file of [`${dir}/src/lib.rs`, "apps/desktop/test/fixtures/adapter-replay/kimi-code/normal-turn.json"]) {
    const plan = buildPlan({ cliRepo, files: [file], smoke: true });
    assert.deepEqual(plan.capabilities, ["adapter:kimi-code"]);
    assert.deepEqual(plan.commands, [
      { cwd: ".", argv: ["node", "--test", "tools/scripts/adapter-transcript.test.mjs"], agent: "kimi-code" },
      { check: "adapter-smoke", agent: "kimi-code" },
      { cwd: "cli", argv: ["cargo", "test", "-p", "licoup-agent-kimi"] },
    ]);
  }
});

test("independent and nested CLI components schedule the nearest Cargo manifest", t => {
  const cliRepo = temp(t);
  const dirs = ["components/analytics", "components/endpoint-collaboration", "components/endpoint-collaboration/cleanup"];
  for (const dir of dirs) put(cliRepo, `${dir}/Cargo.toml`, "[workspace]");
  const files = dirs.map(dir => dir + "/src/lib.rs");
  const plan = buildPlan({ cliRepo, files });
  assert.deepEqual(plan.capabilities, ["cli-component"]);
  assert.deepEqual(plan.commands, dirs.map(dir => ({ cwd: "cli", argv: ["cargo", "test", "--manifest-path", `${dir}/Cargo.toml`] })));
});

test("package source and directly changed package tests run in the owning Flutter package", () => {
  const cwd = "packages/presentation_flutter";
  const file = "test/input_field_test.dart";
  const direct = buildPlan({ files: [`${cwd}/${file}`] });
  assert.deepEqual(direct.commands, [{ cwd, argv: ["flutter", "test", file] }]);
  const source = buildPlan({ files: [`${cwd}/lib/presentation_flutter.dart`] });
  assert.ok(source.commands.find(c => c.cwd === cwd)?.argv.includes(file));
});

test("local model URLs resolve to literal loopback origins only", async () => {
  assert.equal(resolveLocalModelOrigin({
    LICOUP_LOCAL_LLM_URL: "http://localhost:1234/",
    LICOUP_LOCAL_LLM_ORIGIN: "http://127.0.0.1:5678",
  }), "http://127.0.0.1:1234");
  assert.equal(resolveLocalModelOrigin({ LICOUP_LOCAL_LLM_ORIGIN: "https://[::1]:1234" }), "https://[::1]:1234");
  for (const origin of [
    "https://example.invalid:11434", "http://127.0.0.1.example.invalid", "http://127.1",
    "http://127.0.0.1:99999", "http://@localhost", "ftp://localhost",
    ...["/subpath", "/path/..", "?probe=1", "?", "#fragment", "#"].map(s => `http://127.0.0.1:11434${s}`),
  ]) {
    await assert.rejects(assertLocalModelReady({ origin }), /loopback only/);
  }
});

test("local model errors omit userinfo even for malformed URLs", async () => {
  for (const host of ["127.0.0.1:11434", "[invalid"]) {
    const origin = `http://fixture-user:fixture-pass@${host}`;
    await assert.rejects(assertLocalModelReady({ origin }), error => {
      assert.match(error.message, /loopback only/);
      assert.doesNotMatch(error.message, /fixture-user|fixture-pass/);
      return true;
    });
  }
});

test("local model matching accepts latest for untagged models and requires exact explicit tags", () => {
  assert.equal(resolveLocalModelId({ LICOUP_LOCAL_LLM_MODEL: "  qwen3:8b  " }), "qwen3:8b");
  assert.equal(resolveLocalModelId({ LICOUP_LOCAL_LLM_MODEL: "" }), "gemma4:e4b");
  assert.ok(modelMatches("gemma4:latest", "gemma4"));
  assert.ok(modelMatches("gemma4:latest", "gemma4:latest"));
  assert.ok(modelMatches("gemma4:e4b", "gemma4:e4b"));
  assert.ok(!modelMatches("gemma4:e4b", "gemma4"));
  assert.ok(!modelMatches("gemma4:latest", "gemma4:e4b"));
});

test("local model readiness checks the installed model and rejects missing or redirected surfaces", async t => {
  let mode = "ok";
  const server = createServer((req, res) => {
    if (mode === "redirect") {
      res.writeHead(302, { location: "https://example.com" }).end();
      return;
    }
    if (req.url === "/api/version") {
      res.writeHead(200, { "content-type": "application/json" }).end(
        JSON.stringify(mode === "bad-version" ? {} : { version: "0.6.2" }),
      );
      return;
    }
    if (req.url === "/api/tags") {
      const models = mode === "missing-model" ? [{ name: "other:1b" }] : [{ name: "gemma4:e4b" }];
      res.writeHead(200, { "content-type": "application/json" }).end(JSON.stringify({ models }));
      return;
    }
    res.writeHead(404).end();
  });
  server.listen(0, "127.0.0.1");
  await once(server, "listening");
  const origin = `http://127.0.0.1:${server.address().port}`;
  t.after(() => new Promise(resolve => server.close(resolve)));

  const ready = await assertLocalModelReady({ origin, model: "gemma4:e4b" });
  assert.deepEqual(ready, { origin, model: "gemma4:e4b", version: "0.6.2" });

  mode = "missing-model";
  await assert.rejects(() => assertLocalModelReady({ origin, model: "gemma4:e4b" }), /does not have model gemma4:e4b/);

  mode = "bad-version";
  await assert.rejects(() => assertLocalModelReady({ origin, model: "gemma4:e4b" }), /Invalid loopback Ollama/);

  mode = "redirect";
  await assert.rejects(() => assertLocalModelReady({ origin, model: "gemma4:e4b" }), /not reachable/);

  await new Promise(resolve => server.close(resolve));
  await assert.rejects(() => assertLocalModelReady({ origin, model: "gemma4:e4b" }), /not reachable/);
});

test("wrong executable cannot populate the native probe cache", async t => {
  const cache = temp(t);
  await assert.rejects(() => smokeAdapter(null, temp(t), root, "codex", cache, null, {
    CODEX_PATH: process.env.LICOUP_CLI_BIN || process.execPath,
  }), /native handshake failed|native response|identity\/version/);
  assert.ok(!existsSync(path.join(cache, "verify-cache.json")));
});

test("a real Codex handshake is cached only for that executable and converter source", async t => {
  const codex = process.env.PATH.split(path.delimiter).map(dir => path.join(dir, "codex")).find(existsSync);
  if (!codex) return t.skip("Codex not installed");
  const cliRepo = temp(t), cache = temp(t);
  put(cliRepo, "crates/vendor/package/package-release.json", '{"converter":{"sourceFormat":"codex.app-server.v1"}}');
  const probe = executable => smokeAdapter(null, temp(t), root, "codex", cache, cliRepo, { CODEX_PATH: executable });
  assert.equal(await probe(codex), "verified");
  assert.equal(await probe(codex), "cached");
  put(cliRepo, "crates/vendor/src/lib.rs", "changed");
  assert.equal(await probe(codex), "verified");
  const alternate = path.join(temp(t), "codex");
  symlinkSync(codex, alternate);
  assert.equal(await probe(alternate), "verified");
  assert.equal(await probe(alternate), "cached");
  const file = path.join(cache, "verify-cache.json");
  const old = JSON.parse(readFileSync(file));
  old.codex.binaryVersion = "previous installed version";
  writeFileSync(file, JSON.stringify(old));
  assert.equal(await probe(alternate), "verified");
});

function codexSmoke(t) {
  const dir = temp(t), repo = path.join(dir, "desktop"), home = temp(t), cache = temp(t);
  for (const file of [`${manifestDir}/codex.json`, "apps/desktop/assets/agent-render-adapters/codex.json", `${replay}/codex`]) {
    cpSync(path.join(root, file), path.join(repo, file), { recursive: true });
  }
  const executable = path.join(dir, "codex");
  writeFileSync(executable, `#!${process.execPath}
if (process.argv[2] === "--version") console.log("codex-cli 1.0.0");
else process.stdin.once("data", data => {
  const { id, params: { clientInfo } } = JSON.parse(data);
  require("node:fs").appendFileSync("handshakes", "1");
  console.log(JSON.stringify({ id, result: { codexHome: process.env.CODEX_HOME, userAgent: clientInfo.name + "/1.0.0 fixture" } }));
});`, { mode: 0o755 });
  return { dir, cache, calls: () => readFileSync(path.join(home, "handshakes"), "utf8"),
    probe: (env = {}) => smokeAdapter(null, home, repo, "codex", cache, undefined, { CODEX_PATH: executable, ...env }) };
}

test("conventional sibling converter changes invalidate smoke without explicit cliRepo", async t => {
  const f = codexSmoke(t);
  const sibling = path.join(f.dir, "LicoUp-CLI");
  const crate = "crates/licoup-agent-codex";
  put(sibling, "Cargo.toml", "[workspace]");
  put(sibling, `${crate}/package/package-release.json`, '{"converter":{"sourceFormat":"codex.app-server.v1"}}');
  assert.equal(await f.probe(), "verified");
  assert.equal(await f.probe(), "cached");
  put(sibling, `${crate}/src/lib.rs`, "changed");
  assert.equal(await f.probe(), "verified");
  assert.equal(f.calls(), "11");
});

test("missing converter checkout always probes live without touching the cache", async t => {
  const f = codexSmoke(t);
  assert.equal(await f.probe(), "verified");
  assert.ok(!existsSync(path.join(f.cache, "verify-cache.json")));
  put(f.cache, "verify-cache.json", "unreadable as JSON");
  assert.equal(await f.probe(), "verified");
  assert.equal(readFileSync(path.join(f.cache, "verify-cache.json"), "utf8"), "unreadable as JSON");
  assert.equal(f.calls(), "11");
});
