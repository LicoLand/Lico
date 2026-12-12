import assert from "node:assert/strict";
import { createHash, generateKeyPairSync, sign } from "node:crypto";
import { mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync } from "node:fs";
import os from "node:os";
import path from "node:path";
import process from "node:process";
import test from "node:test";
import { gzipSync } from "node:zlib";

import { syncCliReleasePin } from "./cli-release/pin-sync.mjs";
import { loadCliReleasePin } from "./cli-release/release-pin.mjs";

const repo = "example/cli";
const version = "1.2.3";
const mac = "aarch64-apple-darwin";
const windows = "x86_64-pc-windows-msvc";
const now = Date.parse("2030-01-01T00:00:00Z");
const manifestName = "licoup-update-manifest.json";
const nameFor = (target) => `licoup-${version}-${target}.tar.gz`;
const downloadBase = `https://github.com/${repo}/releases/download/v${version}/`;
const digest = (bytes) => createHash("sha256").update(bytes).digest("hex");
const keys = ["offline-root-2026-08-r2", "online-channel-stable-2026-08-r2"]
  .map((keyId) => ({ keyId, ...generateKeyPairSync("ed25519") }));

function tarMember(name, value) {
  const bytes = Buffer.from(value);
  const record = Buffer.alloc(512 + Math.ceil(bytes.length / 512) * 512);
  record.write(name);
  record.write(bytes.length.toString(8).padStart(11, "0"), 124);
  record[156] = 48;
  bytes.copy(record, 512);
  return record;
}

function fixture(t, { shipped = [mac], pinnedWindows = null, badContract = false } = {}) {
  const repositoryRoot = mkdtempSync(path.join(os.tmpdir(), "cli-pin-test-"));
  t.after(() => rmSync(repositoryRoot, { force: true, recursive: true }));
  const tools = path.join(repositoryRoot, "tools");
  const pinPath = path.join(tools, "licoup-cli-release.json");
  mkdirSync(tools);
  const original = JSON.stringify({
    repo, version: "1.0.0", sha256: { [mac]: "1".repeat(64), [windows]: pinnedWindows },
  }) + "\n";
  writeFileSync(pinPath, original);
  const before = statSync(pinPath);
  writeFileSync(path.join(tools, "client-update-public-keys.json"), JSON.stringify({
    keys: Object.fromEntries(keys.map(({ keyId, publicKey }) => [
      keyId, { publicKey: Buffer.from(publicKey.export({ format: "jwk" }).x, "base64url").toString("base64") },
    ])),
  }));

  const assets = new Map();
  const artifacts = shipped.map((targetId) => {
    const fileName = nameFor(targetId);
    const archive = gzipSync(Buffer.concat([
      tarMember(targetId === windows ? "licoup.exe" : "licoup", "synthetic CLI"),
      tarMember("contract.json", JSON.stringify({ cliVersion: badContract ? "1.0.0" : version, target: targetId })),
      Buffer.alloc(1024),
    ]));
    const sha256 = digest(archive);
    assets.set(fileName, archive);
    assets.set(`${fileName}.sha256`, `${sha256}  ${fileName}\n`);
    return { fileName, sha256, size: archive.length, targetId };
  });
  const manifest = {
    artifacts, expiresAt: "2030-01-02T00:00:00Z",
    schemaVersion: "licoup-cli-update-1", sequence: 8, version,
  };
  function publish(signatures = (entries) => entries) {
    // The fixture declares keys in lexical order independently of the verifier.
    const payload = Buffer.from(JSON.stringify(manifest));
    const entries = keys.map(({ keyId, privateKey }) => ({
      keyId, algorithm: "Ed25519", signature: sign(null, payload, privateKey).toString("base64"),
    }));
    assets.set(manifestName, JSON.stringify({ ...manifest, signatures: signatures(entries) }));
  }
  publish();
  const release = { tag_name: `v${version}`, draft: false, prerelease: false };
  const requests = [];
  const options = {
    repositoryRoot, now, apiBaseUrl: "https://example.test/api/",
    fetchImpl: async (url, fetchOptions) => {
      requests.push(url.href);
      assert.equal(fetchOptions.credentials, "omit");
      if (url.origin === "https://example.test") {
        assert.equal(fetchOptions.headers.Accept, "application/vnd.github+json");
        return Response.json({
          ...release,
          assets: [...assets.keys()].map((name) => ({ name, browser_download_url: downloadBase + name })),
        });
      }
      assert.ok(url.href.startsWith(downloadBase));
      const name = url.href.slice(downloadBase.length);
      assert.ok(assets.has(name));
      return new Response(assets.get(name));
    },
  };
  function assertUnchanged() {
    assert.equal(readFileSync(pinPath, "utf8"), original);
    assert.equal(statSync(pinPath).ino, before.ino);
    assert.deepEqual(readdirSync(tools).sort(), ["client-update-public-keys.json", "licoup-cli-release.json"]);
  }
  return { assets, manifest, publish, release, requests, options, pinPath, before, assertUnchanged };
}

test("pins all verified targets from the latest release using an atomic replacement", async (t) => {
  const f = fixture(t, { shipped: [mac, windows] });
  f.manifest.artifacts[0].sha256 = f.manifest.artifacts[0].sha256.toUpperCase();
  f.publish();
  const result = await syncCliReleasePin(f.options);
  const pin = {
    repo, version,
    sha256: Object.fromEntries(f.manifest.artifacts.map((a) => [a.targetId, a.sha256.toLowerCase()])),
  };
  assert.deepEqual(result, { ...pin, staged: false });
  assert.deepEqual(loadCliReleasePin(f.pinPath), pin);
  assert.equal(readFileSync(f.pinPath, "utf8"), JSON.stringify(pin, null, 2) + "\n");
  assert.notEqual(statSync(f.pinPath).ino, f.before.ino);
  assert.equal(f.requests[0], `https://example.test/api/repos/${repo}/releases/latest`);
  assert.equal(f.requests.length, 6);
});

test("pins a specified tag and stages via the digest-verified path without downloading twice", {
  skip: process.platform !== "darwin" || process.arch !== "arm64",
}, async (t) => {
  const f = fixture(t);
  const result = await syncCliReleasePin({ ...f.options, version, stage: true });
  assert.equal(result.staged.source, "pinned-release");
  assert.equal(result.staged.digestPinVerified, true);
  assert.equal(readFileSync(path.join(f.options.repositoryRoot, "build", "native-artifacts", "macos-arm64", "licoup"), "utf8"), "synthetic CLI");
  assert.equal(f.requests[0], `https://example.test/api/repos/${repo}/releases/tags/v${version}`);
  assert.equal(f.requests.filter((url) => url === downloadBase + nameFor(mac)).length, 1);
});

test("rejects unpublished or mismatched releases before fetching assets", async (t) => {
  for (const change of [{ draft: true }, { prerelease: true }, { tag_name: "v1.2.4" }]) {
    const f = fixture(t);
    Object.assign(f.release, change);
    await assert.rejects(syncCliReleasePin({ ...f.options, version }), /cli_release_pin_release_invalid/u);
    assert.equal(f.requests.length, 1);
    f.assertUnchanged();
  }
});

test("rejects missing, duplicated and invalid role signatures or an expired manifest", async (t) => {
  for (const mutate of [
    ([offline]) => [offline],
    ([offline]) => [offline, offline],
    ([offline, online]) => [offline, { ...online, signature: offline.signature }],
  ]) {
    const f = fixture(t);
    f.publish(mutate);
    await assert.rejects(syncCliReleasePin(f.options), /cli_release_pin_signature_invalid/u);
    assert.equal(f.requests.length, 2);
    f.assertUnchanged();
  }
  const f = fixture(t);
  f.manifest.expiresAt = new Date(now).toISOString();
  f.publish();
  await assert.rejects(syncCliReleasePin(f.options), /cli_release_pin_manifest_invalid/u);
  f.assertUnchanged();
});

test("rejects mismatched sidecar, archive hash, archive size and archive contract without pin writes", async (t) => {
  const name = nameFor(mac);
  for (const [mutate, error] of [
    [(f) => f.assets.set(`${name}.sha256`, "0".repeat(64)), /cli_release_pin_sidecar_digest_mismatch/u],
    [(f) => f.assets.get(name).fill(0), /cli_release_pin_archive_digest_mismatch/u],
    [(f) => { f.manifest.artifacts[0].size++; f.publish(); }, /cli_release_pin_asset_size_mismatch/u],
    [() => {}, /cli_release_version_mismatch/u],
  ]) {
    const f = fixture(t, { badContract: true });
    mutate(f);
    await assert.rejects(syncCliReleasePin(f.options), error);
    f.assertUnchanged();
  }
});

test("requires macOS arm64 and an explicit opt-in to drop another pinned target", async (t) => {
  const onlyWindows = fixture(t, { shipped: [windows] });
  await assert.rejects(syncCliReleasePin(onlyWindows.options), /cli_release_pin_macos_arm64_required/u);
  onlyWindows.assertUnchanged();

  const f = fixture(t, { pinnedWindows: "2".repeat(64) });
  await assert.rejects(syncCliReleasePin(f.options), /cli_release_pin_target_drop_refused/u);
  f.assertUnchanged();
  const result = await syncCliReleasePin({ ...f.options, allowTargetDrop: true });
  assert.equal(result.sha256[windows], null);
});
