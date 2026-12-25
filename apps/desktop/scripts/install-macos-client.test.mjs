import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { resolveCliBinary } from "./install-macos-client.mjs";

function fixture(t) {
  const root = realpathSync(mkdtempSync(path.join(os.tmpdir(), "licoup-install-")));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  const write = (name, content) => {
    const file = path.join(root, name);
    mkdirSync(path.dirname(file), { recursive: true });
    writeFileSync(file, content, { mode: 0o700 });
    return file;
  };
  write("Cargo.toml", '[package]\nname="lico"\nversion="0.1.0"\nedition="2021"\n\n[[bin]]\nname="lico"\npath="src/main.rs"\n');
  write("src/main.rs", 'fn main() { print!("built"); }\n');
  write(".cargo/config.toml", '[build]\ntarget-dir="configured target"\n');
  write("build/crates/lico/target/release/lico", "#!/bin/sh\necho stale\n");
  write("build/crates/licoup/target/release/lico", "#!/bin/sh\necho stale\n");
  write("target/release/lico", "#!/bin/sh\necho stale\n");
  const env = { ...process.env, LICO_CLI_BIN: "", LICOUP_CLI_BIN: "", LICO_CLI_REPO: root, LICOUP_CLI_REPO: root };
  delete env.CARGO_TARGET_DIR;
  return { root, env, write };
}

test("install uses the Cargo build artifact and resolves skipped builds via metadata", (t) => {
  const { root, env } = fixture(t);
  for (const dir of ["configured target", "custom target"]) {
    if (dir === "custom target") env.CARGO_TARGET_DIR = dir;
    const file = resolveCliBinary({ skipCliBuild: false }, env);
    assert.equal(file, path.join(root, dir, "release/lico"));
    assert.equal(execFileSync(file, { encoding: "utf8" }), "built");
    assert.equal(resolveCliBinary({ skipCliBuild: true }, env), file);
  }
  env.CARGO_TARGET_DIR = "missing";
  assert.throws(() => resolveCliBinary({ skipCliBuild: true }, env), /missing/);
});

test("a build with no matching artifact never falls back to a stale file", (t) => {
  const { root, env, write } = fixture(t);
  write("cargo", `#!/bin/sh
echo '{"reason":"compiler-artifact","target":{"name":"lico","kind":["lib"]},"executable":"${root}/target/release/lico"}'
`);
  env.PATH = root;
  assert.throws(() => resolveCliBinary({}, env), /artifact/);
  env.LICO_CLI_BIN = write("explicit-lico", "#!/bin/sh\nexit 0\n");
  assert.equal(resolveCliBinary({}, env), env.LICO_CLI_BIN);
  env.LICO_CLI_BIN = "";
  env.LICOUP_CLI_BIN = write("explicit", "#!/bin/sh\nexit 0\n");
  assert.equal(resolveCliBinary({}, env), env.LICOUP_CLI_BIN);
});
